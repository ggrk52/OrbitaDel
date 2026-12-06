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

public struct DeliveredNotification: Equatable, Sendable {
    public let identifier: String
    public let date: Date

    public init(identifier: String, date: Date) {
        self.identifier = identifier
        self.date = date
    }
}

public protocol NotificationCenterClient: Sendable {
    func pendingRequestIdentifiers() async -> [String]
    func deliveredNotifications() async -> [DeliveredNotification]
    func add(_ request: ScheduledNotificationRequest) async throws
    func removePending(identifiers: [String]) async
    func removeDelivered(identifiers: [String]) async
}

public struct NotificationReconcileResult: Equatable, Sendable {
    public let notifiedTaskIDs: [UUID]
    public let deliveredTaskDates: [UUID: Date]
    public let sentSummary: Bool
    public let scheduledIdentifiers: [String]

    public init(
        notifiedTaskIDs: [UUID],
        deliveredTaskDates: [UUID: Date] = [:],
        sentSummary: Bool,
        scheduledIdentifiers: [String]
    ) {
        self.notifiedTaskIDs = notifiedTaskIDs
        self.deliveredTaskDates = deliveredTaskDates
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
    private let quietHoursProvider: @Sendable () -> QuietHoursConfig

    public init(
        client: any NotificationCenterClient,
        maxPendingSlots: Int = 64,
        quietHoursProvider: @escaping @Sendable () -> QuietHoursConfig = { QuietHoursConfig(isEnabled: false) }
    ) {
        self.client = client
        self.maxPendingSlots = maxPendingSlots
        self.quietHoursProvider = quietHoursProvider
    }

    public static func nagIdentifier(for taskID: UUID) -> String {
        "task-nag-\(taskID.uuidString)"
    }

    public static func immediateNagIdentifier(for taskID: UUID) -> String {
        "task-nag-now-\(taskID.uuidString)"
    }

    public func reconcile(tasks: [TaskItem], now: Date) async -> NotificationReconcileResult {
        let existingPending = Set(await client.pendingRequestIdentifiers())
        let delivered = await client.deliveredNotifications()
        let latestDeliveredByTaskID = Self.mapDeliveredDates(delivered)

        var deliveredTaskDates: [UUID: Date] = [:]
        var catchUpTasks: [TaskItem] = []

        for task in tasks where task.status.isActive {
            var effectiveTask = task
            if let deliveredDate = latestDeliveredByTaskID[task.id],
               deliveredDate >= task.effectiveNagAnchor,
               deliveredDate <= now {
                deliveredTaskDates[task.id] = deliveredDate
                effectiveTask.lastNotifiedAt = deliveredDate
            }

            if effectiveTask.isCatchUpDue(at: now) {
                catchUpTasks.append(effectiveTask)
            }
        }

        let quiet = quietHoursProvider()
        let inQuietHours = quiet.isQuiet(at: now)
        let effectiveCatchUpTasks = inQuietHours ? [] : catchUpTasks
        let catchUpIDs = Set(effectiveCatchUpTasks.map(\.id))
        let futureSlotLimit = max(0, maxPendingSlots - (effectiveCatchUpTasks.isEmpty ? 0 : 1))

        let selectedFuture = selectTopActiveTasks(
            tasks: tasks,
            now: now,
            catchUpIDs: catchUpIDs,
            deliveredDates: deliveredTaskDates,
            quiet: quiet,
            limit: futureSlotLimit
        )
        let desiredFutureIDs = Set(selectedFuture.map { Self.nagIdentifier(for: $0.task.id) })

        await removeStaleNagRequests(existingPending: existingPending, keeping: desiredFutureIDs)

        if effectiveCatchUpTasks.count == 1, let task = effectiveCatchUpTasks.first {
            let req = makeRequest(
                for: task,
                identifier: Self.immediateNagIdentifier(for: task.id),
                timeInterval: 1,
                repeats: false,
                now: now
            )
            try? await client.add(req)
        } else if effectiveCatchUpTasks.count >= 2 {
            let req = makeSummaryRequest(for: effectiveCatchUpTasks)
            try? await client.add(req)
        }

        var scheduledIDs: [String] = []
        for entry in selectedFuture {
            let identifier = Self.nagIdentifier(for: entry.task.id)
            scheduledIDs.append(identifier)

            let forceRescheduleForQuiet = inQuietHours && catchUpTasks.contains(where: { $0.id == entry.task.id })
            if entry.wasCatchUp || forceRescheduleForQuiet || !existingPending.contains(identifier) {
                let req = makeScheduledFutureRequest(
                    for: entry.task,
                    identifier: identifier,
                    nextDue: entry.nextDue,
                    quiet: quiet,
                    now: now
                )
                try? await client.add(req)
            }
        }

        return NotificationReconcileResult(
            notifiedTaskIDs: effectiveCatchUpTasks.map(\.id),
            deliveredTaskDates: deliveredTaskDates,
            sentSummary: effectiveCatchUpTasks.count >= 2,
            scheduledIdentifiers: scheduledIDs
        )
    }

    /// Synchronizes the 64-slot pending schedule after task mutations (create, update, edit, delete)
    /// without emitting immediate catch-up notifications.
    public func syncPendingSchedules(
        tasks: [TaskItem],
        invalidatedTaskIDs: Set<UUID> = [],
        now: Date
    ) async {
        let existingPending = Set(await client.pendingRequestIdentifiers())
        let quiet = quietHoursProvider()
        let activeSorted = selectTopActiveTasks(
            tasks: tasks,
            now: now,
            catchUpIDs: [],
            deliveredDates: [:],
            quiet: quiet,
            limit: maxPendingSlots
        )
        let desiredIDs = Set(activeSorted.map { Self.nagIdentifier(for: $0.task.id) })

        let staleIDs = existingPending.filter { id in
            id.hasPrefix("task-nag-") && !id.hasPrefix("task-nag-now-") && id != Self.summaryIdentifier && !desiredIDs.contains(id)
        }
        let invalidatedPendingIDs = invalidatedTaskIDs.flatMap { taskID in
            [Self.nagIdentifier(for: taskID), Self.immediateNagIdentifier(for: taskID)]
        }.filter { existingPending.contains($0) }

        let toRemove = Array(Set(staleIDs).union(invalidatedPendingIDs))
        if !toRemove.isEmpty {
            await client.removePending(identifiers: toRemove)
        }

        if !invalidatedTaskIDs.isEmpty {
            let deliveredToRemove = invalidatedTaskIDs.flatMap { taskID in
                [Self.nagIdentifier(for: taskID), Self.immediateNagIdentifier(for: taskID)]
            }
            await client.removeDelivered(identifiers: deliveredToRemove)
        }

        for entry in activeSorted {
            let identifier = Self.nagIdentifier(for: entry.task.id)
            let wasInvalidated = invalidatedTaskIDs.contains(entry.task.id)
            if wasInvalidated || !existingPending.contains(identifier) {
                // If an already-overdue task had its details edited, schedule the next cycle
                // instead of firing a spurious 1s notification.
                let intervalCycle = entry.task.effectiveNagInterval
                let rawCandidate: Date
                if let rawNext = entry.task.nextScheduledNagDate(), rawNext > now {
                    rawCandidate = rawNext
                } else {
                    rawCandidate = now.addingTimeInterval(intervalCycle)
                }
                let effectiveNextDue = quiet.isQuiet(at: rawCandidate)
                    ? quiet.nextActiveTime(after: rawCandidate)
                    : rawCandidate

                let req = makeScheduledFutureRequest(
                    for: entry.task,
                    identifier: identifier,
                    nextDue: effectiveNextDue,
                    quiet: quiet,
                    now: now
                )
                try? await client.add(req)
            }
        }
    }

    public func cancel(taskID: UUID) async {
        let ids = [
            Self.nagIdentifier(for: taskID),
            Self.immediateNagIdentifier(for: taskID)
        ]
        await client.removePending(identifiers: ids)
        await client.removeDelivered(identifiers: ids)
    }

    public func reschedule(task: TaskItem, now: Date) async {
        await cancel(taskID: task.id)
        guard task.status.isActive else { return }

        let quiet = quietHoursProvider()
        let intervalCycle = task.effectiveNagInterval
        let rawNext = task.nextScheduledNagDate() ?? now.addingTimeInterval(intervalCycle)
        let candidate = rawNext > now ? rawNext : now.addingTimeInterval(intervalCycle)
        let nextDue = quiet.isQuiet(at: candidate) ? quiet.nextActiveTime(after: candidate) : candidate
        let req = makeScheduledFutureRequest(
            for: task,
            identifier: Self.nagIdentifier(for: task.id),
            nextDue: nextDue,
            quiet: quiet,
            now: now
        )
        try? await client.add(req)
    }

    private func selectTopActiveTasks(
        tasks: [TaskItem],
        now: Date,
        catchUpIDs: Set<UUID>,
        deliveredDates: [UUID: Date],
        quiet: QuietHoursConfig,
        limit: Int
    ) -> [(task: TaskItem, nextDue: Date, wasCatchUp: Bool)] {
        let activeSorted = tasks
            .filter { $0.status.isActive }
            .map { task -> (task: TaskItem, nextDue: Date, wasCatchUp: Bool) in
                let wasCatchUp = catchUpIDs.contains(task.id)
                let cycle = task.effectiveNagInterval
                let baseNextDue: Date
                if wasCatchUp {
                    baseNextDue = now.addingTimeInterval(cycle)
                } else if let deliveredDate = deliveredDates[task.id] {
                    baseNextDue = max(now.addingTimeInterval(1), deliveredDate.addingTimeInterval(cycle))
                } else {
                    let rawNext = task.nextScheduledNagDate() ?? now.addingTimeInterval(cycle)
                    baseNextDue = max(now.addingTimeInterval(1), rawNext)
                }
                let adjustedNextDue = quiet.isQuiet(at: baseNextDue)
                    ? max(now.addingTimeInterval(1), quiet.nextActiveTime(after: baseNextDue))
                    : baseNextDue
                return (task, adjustedNextDue, wasCatchUp)
            }
            .sorted { lhs, rhs in
                if lhs.nextDue != rhs.nextDue { return lhs.nextDue < rhs.nextDue }
                if lhs.task.createdAt != rhs.task.createdAt { return lhs.task.createdAt < rhs.task.createdAt }
                return lhs.task.id.uuidString < rhs.task.id.uuidString
            }

        return Array(activeSorted.prefix(limit))
    }

    private func removeStaleNagRequests(existingPending: Set<String>, keeping desiredIDs: Set<String>) async {
        let staleIDs = existingPending.filter { id in
            id.hasPrefix("task-nag-") && !id.hasPrefix("task-nag-now-") && id != Self.summaryIdentifier && !desiredIDs.contains(id)
        }
        if !staleIDs.isEmpty {
            await client.removePending(identifiers: Array(staleIDs))
        }
    }

    private func makeScheduledFutureRequest(
        for task: TaskItem,
        identifier: String,
        nextDue: Date,
        quiet: QuietHoursConfig,
        now: Date
    ) -> ScheduledNotificationRequest {
        let remaining = max(1, nextDue.timeIntervalSince(now))
        let cycle = task.effectiveNagInterval
        let shouldRepeat = remaining >= cycle - 1 && !quiet.isEnabled
        let interval = shouldRepeat ? cycle : remaining
        return makeRequest(
            for: task,
            identifier: identifier,
            timeInterval: interval,
            repeats: shouldRepeat,
            now: now.addingTimeInterval(interval)
        )
    }

    private static func mapDeliveredDates(_ delivered: [DeliveredNotification]) -> [UUID: Date] {
        var result: [UUID: Date] = [:]
        for item in delivered {
            let rawID: String?
            if item.identifier.hasPrefix("task-nag-now-") {
                rawID = String(item.identifier.dropFirst("task-nag-now-".count))
            } else if item.identifier.hasPrefix("task-nag-") && item.identifier != summaryIdentifier {
                rawID = String(item.identifier.dropFirst("task-nag-".count))
            } else {
                rawID = nil
            }
            guard let rawID, let uuid = UUID(uuidString: rawID) else { continue }
            if let existing = result[uuid], existing >= item.date {
                continue
            }
            result[uuid] = item.date
        }
        return result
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
