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

    public var distinctAssignees: [String] {
        let names = Set(
            tasks
                .map { $0.assignee.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public var filteredTasks: [TaskItem] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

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

            if let selectedAssignee, !selectedAssignee.isEmpty {
                guard task.assignee.localizedCaseInsensitiveCompare(selectedAssignee) == .orderedSame else {
                    return false
                }
            }

            if !query.isEmpty {
                let inTitle = task.title.localizedCaseInsensitiveContains(query)
                let inAssignee = task.assignee.localizedCaseInsensitiveContains(query)
                let inProject = task.project.localizedCaseInsensitiveContains(query)
                guard inTitle || inAssignee || inProject else { return false }
            }

            return true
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
        status: TaskStatus = .new
    ) async -> TaskItem? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }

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
            updates: [entry]
        )

        tasks.append(item)
        selectedTaskID = item.id
        persistSafely()
        await scheduler.syncPendingSchedules(tasks: tasks, invalidatedTaskIDs: [item.id], now: timestamp)
        return item
    }

    public func updateStatus(taskID: UUID, status: TaskStatus, note: String? = nil) async {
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

        let updatedID = tasks[idx].id
        persistSafely()
        await scheduler.syncPendingSchedules(tasks: tasks, invalidatedTaskIDs: [updatedID], now: timestamp)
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
                try? await Task.sleep(for: .seconds(60))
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
