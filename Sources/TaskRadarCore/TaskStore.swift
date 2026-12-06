import Foundation
import Observation

@Observable
@MainActor
public final class TaskStore {
    public private(set) var tasks: [TaskItem] = []
    public var selectedFilter: TaskFilter = .active
    public var selectedAssignee: String?
    public var searchQuery: String = ""
    public var selectedTaskID: UUID?
    public var loadErrorMessage: String?
    public private(set) var now: Date

    private let persistence: any TaskPersisting
    private let scheduler: NotificationScheduler
    private let clock: @Sendable () -> Date
    private var reconcileTimerTask: Task<Void, Never>?
    private var isReconciling = false
    private var needsAnotherReconcile = false

    public init(
        persistence: any TaskPersisting,
        scheduler: NotificationScheduler,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.persistence = persistence
        self.scheduler = scheduler
        self.clock = clock
        self.now = clock()
    }

    public var overdueCount: Int {
        tasks.count { $0.isOverdue(at: now) }
    }

    public var activeCount: Int {
        tasks.count { $0.status.isActive }
    }

    public var soonestRemainingSeconds: TimeInterval? {
        tasks
            .filter { $0.status.isActive && !$0.isOverdue(at: now) }
            .map { max(0, nagIntervalSeconds - $0.silenceDuration(at: now)) }
            .min()
    }

    public func tasks(for status: TaskStatus) -> [TaskItem] {
        tasks
            .filter { task in
                guard task.status == status else { return false }
                if selectedFilter == .overdue && !task.isOverdue(at: now) {
                    return false
                }
                return matchesAssigneeAndSearch(task)
            }
            .sorted { lhs, rhs in
                if lhs.lastUpdatedAt != rhs.lastUpdatedAt {
                    return lhs.lastUpdatedAt < rhs.lastUpdatedAt
                }
                return lhs.createdAt < rhs.createdAt
            }
    }

    private func matchesAssigneeAndSearch(_ task: TaskItem) -> Bool {
        if let selectedAssignee, !selectedAssignee.isEmpty {
            guard task.assignee.localizedCaseInsensitiveCompare(selectedAssignee) == .orderedSame else {
                return false
            }
        }

        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let inTitle = task.title.localizedCaseInsensitiveContains(query)
            let inAssignee = task.assignee.localizedCaseInsensitiveContains(query)
            let inProject = task.project.localizedCaseInsensitiveContains(query)
            guard inTitle || inAssignee || inProject else { return false }
        }

        return true
    }

    public var distinctAssignees: [String] {
        let names = Set(
            tasks
                .map { $0.assignee.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public var filteredTasks: [TaskItem] {
        let matching = tasks.filter { task in
            let matchesFilter: Bool
            switch selectedFilter {
            case .overdue:
                matchesFilter = task.isOverdue(at: now)
            case .active:
                matchesFilter = task.status.isActive
            case .waiting:
                matchesFilter = task.status == .waiting
            case .blocked:
                matchesFilter = task.status == .blocked
            case .done:
                matchesFilter = task.status == .done
            }
            guard matchesFilter else { return false }
            return matchesAssigneeAndSearch(task)
        }

        if selectedFilter == .done {
            return matching.sorted { lhs, rhs in
                (lhs.completedAt ?? lhs.lastUpdatedAt) > (rhs.completedAt ?? rhs.lastUpdatedAt)
            }
        }

        return matching.sorted { lhs, rhs in
            if lhs.lastUpdatedAt != rhs.lastUpdatedAt {
                return lhs.lastUpdatedAt < rhs.lastUpdatedAt
            }
            return lhs.createdAt < rhs.createdAt
        }
    }

    public func subtasks(of parentID: UUID) -> [TaskItem] {
        tasks
            .filter { $0.parentTaskID == parentID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    public func openSubtaskCount(of parentID: UUID) -> Int {
        var visited: Set<UUID> = [parentID]
        var stack: [UUID] = subtasks(of: parentID).map(\.id)
        var count = 0

        while let currentID = stack.popLast() {
            guard visited.insert(currentID).inserted,
                  let task = tasks.first(where: { $0.id == currentID }) else { continue }
            if task.status.isActive {
                count += 1
            }
            for child in subtasks(of: currentID) {
                stack.append(child.id)
            }
        }
        return count
    }

    public func continuations(of taskID: UUID) -> [TaskItem] {
        tasks
            .filter { $0.previousTaskID == taskID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    public func parentTask(of task: TaskItem) -> TaskItem? {
        guard let parentID = task.parentTaskID else { return nil }
        return tasks.first { $0.id == parentID }
    }

    public func previousTask(of task: TaskItem) -> TaskItem? {
        guard let previousID = task.previousTaskID else { return nil }
        return tasks.first { $0.id == previousID }
    }

    public func canSetParent(_ parentID: UUID?, for taskID: UUID) -> Bool {
        guard let parentID else { return true }
        guard parentID != taskID, tasks.contains(where: { $0.id == parentID }) else { return false }

        var cursor: UUID? = parentID
        var visited: Set<UUID> = []
        while let current = cursor {
            if current == taskID { return false }
            guard visited.insert(current).inserted else { return false }
            cursor = tasks.first(where: { $0.id == current })?.parentTaskID
        }
        return true
    }

    public func canLinkContinuation(_ continuationID: UUID, after previousID: UUID) -> Bool {
        guard continuationID != previousID,
              tasks.contains(where: { $0.id == continuationID }),
              tasks.contains(where: { $0.id == previousID }) else {
            return false
        }

        var cursor: UUID? = previousID
        var visited: Set<UUID> = []
        while let current = cursor {
            if current == continuationID { return false }
            guard visited.insert(current).inserted else { return false }
            cursor = tasks.first(where: { $0.id == current })?.previousTaskID
        }
        return true
    }

    public func visibleTreeRows(collapsedParentIDs: Set<UUID>) -> [VisibleTaskRow] {
        let filtered = filteredTasks
        let visibleIDs = Set(filtered.map(\.id))
        let allByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })

        var childrenByParent: [UUID: [TaskItem]] = [:]
        var roots: [TaskItem] = []

        for task in filtered {
            if let parentID = task.parentTaskID, visibleIDs.contains(parentID) {
                childrenByParent[parentID, default: []].append(task)
            } else {
                roots.append(task)
            }
        }

        var rows: [VisibleTaskRow] = []
        var visited: Set<UUID> = []

        func appendNode(_ task: TaskItem, depth: Int) {
            guard visited.insert(task.id).inserted else { return }
            let directChildren = childrenByParent[task.id] ?? []
            let allSubtasks = subtasks(of: task.id)
            let openCount = allSubtasks.count { $0.status.isActive }
            let parentTitle = task.parentTaskID.flatMap { allByID[$0]?.title }
            let previousTitle = task.previousTaskID.flatMap { allByID[$0]?.title }
            let contCount = continuations(of: task.id).count

            rows.append(
                VisibleTaskRow(
                    task: task,
                    depth: depth,
                    parentTitle: parentTitle,
                    subtaskCount: allSubtasks.count,
                    openSubtaskCount: openCount,
                    hasVisibleChildren: !directChildren.isEmpty,
                    previousTitle: previousTitle,
                    continuationCount: contCount
                )
            )

            if !collapsedParentIDs.contains(task.id) {
                for child in directChildren {
                    appendNode(child, depth: depth + 1)
                }
            }
        }

        for root in roots {
            appendNode(root, depth: 0)
        }
        return rows
    }

    public func loadAndReconcile() async {
        now = clock()
        do {
            tasks = try persistence.load()
            loadErrorMessage = nil
        } catch {
            tasks = []
            loadErrorMessage = error.localizedDescription
            return
        }

        if selectedTaskID == nil {
            selectedTaskID = filteredTasks.first?.id
        }
        await reconcileNow()
    }

    @discardableResult
    public func addTask(
        title: String,
        assignee: String = "",
        project: String = "",
        status: TaskStatus = .new,
        parentTaskID: UUID? = nil,
        previousTaskID: UUID? = nil
    ) async -> TaskItem? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }

        let validParentID = parentTaskID.flatMap { pid in tasks.contains { $0.id == pid } ? pid : nil }
        let validPreviousID = previousTaskID.flatMap { pid in tasks.contains { $0.id == pid } ? pid : nil }

        let cleanAssignee = assignee.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
        let timestamp = clock()
        now = timestamp

        let entry = TaskUpdateEntry(
            timestamp: timestamp,
            kind: .created,
            summary: "Создана задача (\(status.displayName))"
        )
        let item = TaskItem(
            title: cleanTitle,
            assignee: cleanAssignee,
            project: cleanProject,
            status: status,
            createdAt: timestamp,
            lastUpdatedAt: timestamp,
            completedAt: status == .done ? timestamp : nil,
            updates: [entry],
            parentTaskID: validParentID,
            previousTaskID: validPreviousID
        )

        tasks.append(item)
        selectedTaskID = item.id
        persistSafely()
        await scheduler.syncPendingSchedules(tasks: tasks, invalidatedTaskIDs: [item.id], now: timestamp)
        return item
    }

    @discardableResult
    public func createSubtask(
        parentID: UUID,
        title: String,
        assignee: String = "",
        status: TaskStatus = .waiting
    ) async -> TaskItem? {
        guard let parent = tasks.first(where: { $0.id == parentID }) else { return nil }
        return await addTask(
            title: title,
            assignee: assignee,
            project: parent.project,
            status: status,
            parentTaskID: parentID
        )
    }

    @discardableResult
    public func createContinuation(
        from previousID: UUID,
        title: String,
        assignee: String = "",
        status: TaskStatus = .waiting
    ) async -> TaskItem? {
        guard let previous = tasks.first(where: { $0.id == previousID }) else { return nil }
        return await addTask(
            title: title,
            assignee: assignee,
            project: previous.project,
            status: status,
            previousTaskID: previousID
        )
    }

    @discardableResult
    public func setParent(_ parentID: UUID?, for taskID: UUID) async -> Bool {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }),
              canSetParent(parentID, for: taskID) else {
            return false
        }
        tasks[idx].parentTaskID = parentID
        persistSafely()
        return true
    }

    @discardableResult
    public func linkContinuation(_ continuationID: UUID, after previousID: UUID?) async -> Bool {
        guard let idx = tasks.firstIndex(where: { $0.id == continuationID }) else { return false }
        if let previousID {
            guard canLinkContinuation(continuationID, after: previousID) else { return false }
        }
        tasks[idx].previousTaskID = previousID
        persistSafely()
        return true
    }

    public func updateStatus(
        taskID: UUID,
        status: TaskStatus,
        note: String? = nil,
        includeSubtasks: Bool = false
    ) async {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let timestamp = clock()
        now = timestamp

        let previous = tasks[idx].status
        tasks[idx].status = status
        tasks[idx].lastUpdatedAt = timestamp
        tasks[idx].lastNotifiedAt = nil
        tasks[idx].completedAt = (status == .done) ? timestamp : nil

        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let summary: String
        if trimmedNote.isEmpty {
            summary = "Статус: \(previous.displayName) → \(status.displayName)"
        } else {
            summary = "Статус → \(status.displayName): \(trimmedNote)"
        }
        tasks[idx].updates.append(
            TaskUpdateEntry(timestamp: timestamp, kind: .statusChanged, summary: summary)
        )

        var invalidatedIDs: Set<UUID> = [tasks[idx].id]

        if status == .done && includeSubtasks {
            var visited: Set<UUID> = [taskID]
            var stack = subtasks(of: taskID).map(\.id)
            while let childID = stack.popLast() {
                guard visited.insert(childID).inserted else { continue }
                for nested in subtasks(of: childID) {
                    stack.append(nested.id)
                }
                guard let childIdx = tasks.firstIndex(where: { $0.id == childID }),
                      tasks[childIdx].status.isActive else { continue }
                tasks[childIdx].status = .done
                tasks[childIdx].lastUpdatedAt = timestamp
                tasks[childIdx].lastNotifiedAt = nil
                tasks[childIdx].completedAt = timestamp
                tasks[childIdx].updates.append(
                    TaskUpdateEntry(
                        timestamp: timestamp,
                        kind: .statusChanged,
                        summary: "Закрыто вместе с родительской задачей"
                    )
                )
                invalidatedIDs.insert(childID)
            }
        }

        persistSafely()
        await scheduler.syncPendingSchedules(tasks: tasks, invalidatedTaskIDs: invalidatedIDs, now: timestamp)
    }

    public func recordPing(taskID: UUID, note: String = "") async {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let timestamp = clock()
        now = timestamp

        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = trimmedNote.isEmpty ? "Пнул ответственного" : trimmedNote

        tasks[idx].lastUpdatedAt = timestamp
        tasks[idx].lastNotifiedAt = nil
        tasks[idx].updates.append(
            TaskUpdateEntry(timestamp: timestamp, kind: .pinged, summary: summary)
        )

        let updatedID = tasks[idx].id
        persistSafely()
        await scheduler.syncPendingSchedules(tasks: tasks, invalidatedTaskIDs: [updatedID], now: timestamp)
    }

    public func updateDetails(taskID: UUID, title: String, assignee: String, project: String) async {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }

        tasks[idx].title = cleanTitle
        tasks[idx].assignee = assignee.trimmingCharacters(in: .whitespacesAndNewlines)
        tasks[idx].project = project.trimmingCharacters(in: .whitespacesAndNewlines)

        let updatedID = tasks[idx].id
        let timestamp = clock()
        now = timestamp
        persistSafely()
        await scheduler.syncPendingSchedules(tasks: tasks, invalidatedTaskIDs: [updatedID], now: timestamp)
    }

    public func deleteTask(taskID: UUID) async {
        guard let target = tasks.first(where: { $0.id == taskID }) else { return }
        let fallbackParentID = target.parentTaskID
        let fallbackPreviousID = target.previousTaskID

        for idx in tasks.indices {
            if tasks[idx].parentTaskID == taskID {
                tasks[idx].parentTaskID = fallbackParentID
            }
            if tasks[idx].previousTaskID == taskID {
                tasks[idx].previousTaskID = fallbackPreviousID
            }
        }

        tasks.removeAll { $0.id == taskID }
        if selectedTaskID == taskID {
            selectedTaskID = filteredTasks.first?.id
        }
        persistSafely()
        let timestamp = clock()
        now = timestamp
        await scheduler.syncPendingSchedules(tasks: tasks, invalidatedTaskIDs: [taskID], now: timestamp)
    }

    public func reconcileNow() async {
        if isReconciling {
            needsAnotherReconcile = true
            return
        }

        isReconciling = true
        defer { isReconciling = false }

        repeat {
            needsAnotherReconcile = false
            let timestamp = clock()
            now = timestamp
            let snapshot = tasks
            let result = await scheduler.reconcile(tasks: snapshot, now: timestamp)

            let notifiedSet = Set(result.notifiedTaskIDs)
            var didMutate = false

            for idx in tasks.indices where tasks[idx].status.isActive {
                let id = tasks[idx].id
                if notifiedSet.contains(id), tasks[idx].effectiveNagAnchor < timestamp {
                    tasks[idx].lastNotifiedAt = timestamp
                    didMutate = true
                } else if let deliveredDate = result.deliveredTaskDates[id],
                          tasks[idx].effectiveNagAnchor < deliveredDate {
                    tasks[idx].lastNotifiedAt = deliveredDate
                    didMutate = true
                }
            }

            if didMutate {
                persistSafely()
            }
        } while needsAnotherReconcile
    }

    public func startReconcileTimer() {
        guard reconcileTimerTask == nil else { return }
        reconcileTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(5))
                guard !Task.isCancelled, let self else { break }
                await self.reconcileNow()
            }
        }
    }

    public func stopReconcileTimer() {
        reconcileTimerTask?.cancel()
        reconcileTimerTask = nil
    }

    private func persistSafely() {
        do {
            try persistence.save(tasks)
        } catch {
            loadErrorMessage = "Не удалось сохранить задачи: \(error.localizedDescription)"
        }
    }
}
