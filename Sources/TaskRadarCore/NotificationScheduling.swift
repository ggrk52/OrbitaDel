import Foundation

public struct ScheduledNotificationRequest: Equatable, Sendable {
    public let identifier: String
    public let title: String
    public let subtitle: String
    public let body: String
    public let categoryIdentifier: String
    public let timeInterval: TimeInterval
    public let repeats: Bool
    public let taskID: UUID?

    public init(
        identifier: String,
        title: String,
        subtitle: String,
        body: String,
        categoryIdentifier: String,
        timeInterval: TimeInterval,
        repeats: Bool,
        taskID: UUID?
    ) {
        self.identifier = identifier
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.categoryIdentifier = categoryIdentifier
        self.timeInterval = timeInterval
        self.repeats = repeats
        self.taskID = taskID
    }
}

public protocol NotificationCenterClient: Sendable {
    func pendingRequestIdentifiers() async -> [String]
    func add(_ request: ScheduledNotificationRequest) async throws
    func removePending(identifiers: [String]) async
}

public struct NotificationReconcileResult: Equatable, Sendable {
    public let notifiedTaskIDs: [UUID]
    public let sentSummary: Bool
    public let scheduledIdentifiers: [String]

    public init(
        notifiedTaskIDs: [UUID],
        sentSummary: Bool,
        scheduledIdentifiers: [String]
    ) {
        self.notifiedTaskIDs = notifiedTaskIDs
        self.sentSummary = sentSummary
        self.scheduledIdentifiers = scheduledIdentifiers
    }
}

public final class NotificationScheduler: Sendable {
    public static let taskNagCategory = "TASK_NAG"
    public static let summaryCategory = "TASK_SUMMARY"
    public static let summaryIdentifier = "task-nag-summary"

    private let client: any NotificationCenterClient
    public let maxPendingSlots: Int

    public init(client: any NotificationCenterClient, maxPendingSlots: Int = 64) {
        self.client = client
        self.maxPendingSlots = maxPendingSlots
    }

    public static func nagIdentifier(for taskID: UUID) -> String {
        "task-nag-\(taskID.uuidString)"
    }

    public static func immediateNagIdentifier(for taskID: UUID) -> String {
        "task-nag-now-\(taskID.uuidString)"
    }

    public func reconcile(tasks: [TaskItem], now: Date) async -> NotificationReconcileResult {
        let existingPending = Set(await client.pendingRequestIdentifiers())
        let catchUpTasks = tasks.filter { $0.isCatchUpDue(at: now) }
        let catchUpIDs = Set(catchUpTasks.map(\.id))

        let futureSlotLimit = max(0, maxPendingSlots - (catchUpTasks.isEmpty ? 0 : 1))

        let activeSorted = tasks
            .filter { $0.status.isActive }
            .map { task -> (task: TaskItem, nextDue: Date, wasCatchUp: Bool) in
                let wasCatchUp = catchUpIDs.contains(task.id)
                let nextDue: Date
                if wasCatchUp {
                    nextDue = now.addingTimeInterval(nagIntervalSeconds)
                } else {
                    let rawNext = task.nextScheduledNagDate() ?? now.addingTimeInterval(nagIntervalSeconds)
                    nextDue = max(now.addingTimeInterval(1), rawNext)
                }
                return (task, nextDue, wasCatchUp)
            }
            .sorted { lhs, rhs in
                if lhs.nextDue != rhs.nextDue { return lhs.nextDue < rhs.nextDue }
                if lhs.task.createdAt != rhs.task.createdAt { return lhs.task.createdAt < rhs.task.createdAt }
                return lhs.task.id.uuidString < rhs.task.id.uuidString
            }

        let selectedFuture = Array(activeSorted.prefix(futureSlotLimit))
        let desiredFutureIDs = Set(selectedFuture.map { Self.nagIdentifier(for: $0.task.id) })

        let staleIDs = existingPending.filter { id in
            id.hasPrefix("task-nag-") && !id.hasPrefix("task-nag-now-") && id != Self.summaryIdentifier && !desiredFutureIDs.contains(id)
        }
        if !staleIDs.isEmpty {
            await client.removePending(identifiers: Array(staleIDs))
        }

        if catchUpTasks.count == 1, let task = catchUpTasks.first {
            let req = makeRequest(
                for: task,
                identifier: Self.immediateNagIdentifier(for: task.id),
                timeInterval: 1,
                repeats: false,
                now: now
            )
            try? await client.add(req)
        } else if catchUpTasks.count >= 2 {
            let req = makeSummaryRequest(for: catchUpTasks)
            try? await client.add(req)
        }

        var scheduledIDs: [String] = []
        for entry in selectedFuture {
            let identifier = Self.nagIdentifier(for: entry.task.id)
            scheduledIDs.append(identifier)

            if entry.wasCatchUp || !existingPending.contains(identifier) {
                let remaining = max(1, entry.nextDue.timeIntervalSince(now))
                let shouldRepeat = remaining >= nagIntervalSeconds - 1
                let interval = shouldRepeat ? nagIntervalSeconds : remaining
                let req = makeRequest(
                    for: entry.task,
                    identifier: identifier,
                    timeInterval: interval,
                    repeats: shouldRepeat,
                    now: now.addingTimeInterval(interval)
                )
                try? await client.add(req)
            }
        }

        return NotificationReconcileResult(
            notifiedTaskIDs: catchUpTasks.map(\.id),
            sentSummary: catchUpTasks.count >= 2,
            scheduledIdentifiers: scheduledIDs
        )
    }

    public func cancel(taskID: UUID) async {
        await client.removePending(identifiers: [
            Self.nagIdentifier(for: taskID),
            Self.immediateNagIdentifier(for: taskID)
        ])
    }

    public func reschedule(task: TaskItem, now: Date) async {
        await cancel(taskID: task.id)
        guard task.status.isActive else { return }

        let nextDue = max(now.addingTimeInterval(1), task.nextScheduledNagDate() ?? now.addingTimeInterval(nagIntervalSeconds))
        let remaining = max(1, nextDue.timeIntervalSince(now))
        let shouldRepeat = remaining >= nagIntervalSeconds - 1
        let interval = shouldRepeat ? nagIntervalSeconds : remaining
        let req = makeRequest(
            for: task,
            identifier: Self.nagIdentifier(for: task.id),
            timeInterval: interval,
            repeats: shouldRepeat,
            now: now.addingTimeInterval(interval)
        )
        try? await client.add(req)
    }

    private func makeRequest(
        for task: TaskItem,
        identifier: String,
        timeInterval: TimeInterval,
        repeats: Bool,
        now: Date
    ) -> ScheduledNotificationRequest {
        let subtitle: String
        if task.assignee.isEmpty {
            subtitle = "Статус: \(task.status.displayName)"
        } else {
            subtitle = "Ответственный: \(task.assignee) · \(task.status.displayName)"
        }

        let silent = formatDurationRu(task.silenceDuration(at: now))
        let body = "\(task.title)\nБез обновления: \(silent)"

        return ScheduledNotificationRequest(
            identifier: identifier,
            title: "Пора пнуть по задаче",
            subtitle: subtitle,
            body: body,
            categoryIdentifier: Self.taskNagCategory,
            timeInterval: timeInterval,
            repeats: repeats,
            taskID: task.id
        )
    }

    private func makeSummaryRequest(for tasks: [TaskItem]) -> ScheduledNotificationRequest {
        let previewTitles = tasks.prefix(3).map { task -> String in
            task.assignee.isEmpty ? "• \(task.title)" : "• \(task.assignee): \(task.title)"
        }.joined(separator: "\n")
        let suffix = tasks.count > 3 ? "\nИ ещё \(tasks.count - 3)…" : ""

        return ScheduledNotificationRequest(
            identifier: Self.summaryIdentifier,
            title: "\(tasks.count) задач без апдейта > 4ч",
            subtitle: "Пора пнуть ответственных",
            body: previewTitles + suffix,
            categoryIdentifier: Self.summaryCategory,
            timeInterval: 1,
            repeats: false,
            taskID: nil
        )
    }
}
