import Foundation
import Testing
@testable import NudgeOrbitCore

actor MockNotificationCenterClient: NotificationCenterClient {
    var requestsByID: [String: ScheduledNotificationRequest] = [:]
    var addCalls: [ScheduledNotificationRequest] = []
    var removedIdentifiersHistory: [[String]] = []
    var delivered: [DeliveredNotification] = []
    var addDelayNanoseconds: UInt64 = 0

    func pendingRequestIdentifiers() async -> [String] {
        Array(requestsByID.keys)
    }

    func deliveredNotifications() async -> [DeliveredNotification] {
        delivered
    }

    func add(_ request: ScheduledNotificationRequest) async throws {
        if addDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: addDelayNanoseconds)
        }
        requestsByID[request.identifier] = request
        addCalls.append(request)
    }

    func removePending(identifiers: [String]) async {
        removedIdentifiersHistory.append(identifiers)
        for id in identifiers {
            requestsByID.removeValue(forKey: id)
        }
    }

    func removeDelivered(identifiers: [String]) async {
        let set = Set(identifiers)
        delivered.removeAll { set.contains($0.identifier) }
    }

    func seedDelivered(identifier: String, date: Date) {
        delivered.append(DeliveredNotification(identifier: identifier, date: date))
    }

    func setAddDelay(nanoseconds: UInt64) {
        addDelayNanoseconds = nanoseconds
    }

    func request(for identifier: String) -> ScheduledNotificationRequest? {
        requestsByID[identifier]
    }

    func seedPending(identifier: String, taskID: UUID? = nil) {
        requestsByID[identifier] = ScheduledNotificationRequest(
            identifier: identifier,
            title: "Seeded",
            subtitle: "",
            body: "",
            categoryIdentifier: "TASK_NAG",
            timeInterval: 14_400,
            repeats: true,
            taskID: taskID
        )
    }
}

@Test func schedulesRepeating4HourTriggerForActiveTask() async {
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let task = TaskItem(
        title: "Разобраться с ЮНУ по API",
        assignee: "ЮНУ",
        status: .waiting,
        createdAt: now,
        lastUpdatedAt: now
    )

    let result = await scheduler.reconcile(tasks: [task], now: now)
    let expectedID = "task-nag-\(task.id.uuidString)"
    let req = await client.request(for: expectedID)

    #expect(result.notifiedTaskIDs.isEmpty)
    #expect(result.sentSummary == false)
    #expect(result.scheduledIdentifiers == [expectedID])
    #expect(req?.timeInterval == 14_400)
    #expect(req?.repeats == true)
    #expect(req?.categoryIdentifier == "TASK_NAG")
}

@Test func cancelsTriggerForDoneTask() async {
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let task = TaskItem(
        title: "Готовая задача",
        status: .done,
        createdAt: now,
        lastUpdatedAt: now,
        completedAt: now
    )
    let staleID = "task-nag-\(task.id.uuidString)"
    await client.seedPending(identifier: staleID, taskID: task.id)

    let result = await scheduler.reconcile(tasks: [task], now: now)
    let pending = await client.pendingRequestIdentifiers()

    #expect(result.scheduledIdentifiers.isEmpty)
    #expect(pending.isEmpty)
}

@Test func singleOverdueTaskOnWakeSendsIndividualNotificationAndShiftsCycle() async {
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let wake = base.addingTimeInterval(5 * 3600)
    let task = TaskItem(
        title: "Разобраться с ЮНУ по API",
        assignee: "ЮНУ",
        status: .waiting,
        createdAt: base,
        lastUpdatedAt: base
    )

    let result = await scheduler.reconcile(tasks: [task], now: wake)
    let immediateReq = await client.request(for: "task-nag-now-\(task.id.uuidString)")
    let nextReq = await client.request(for: "task-nag-\(task.id.uuidString)")

    #expect(result.notifiedTaskIDs == [task.id])
    #expect(result.sentSummary == false)
    #expect(immediateReq?.timeInterval == 1)
    #expect(immediateReq?.repeats == false)
    #expect(immediateReq?.categoryIdentifier == "TASK_NAG")
    #expect(nextReq?.timeInterval == 14_400)
    #expect(nextReq?.repeats == true)
}

@Test func multipleOverdueTasksOnWakeSendOneGroupedSummary() async {
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let wake = base.addingTimeInterval(6 * 3600)

    let tasks = (1...3).map { idx in
        TaskItem(
            title: "Задача \(idx)",
            assignee: "Команда \(idx)",
            status: .inProgress,
            createdAt: base,
            lastUpdatedAt: base
        )
    }

    let result = await scheduler.reconcile(tasks: tasks, now: wake)
    let summaryReq = await client.request(for: "task-nag-summary")

    #expect(result.sentSummary == true)
    #expect(Set(result.notifiedTaskIDs) == Set(tasks.map(\.id)))
    #expect(summaryReq?.identifier == "task-nag-summary")
    #expect(summaryReq?.categoryIdentifier == "TASK_SUMMARY")

    for task in tasks {
        let nextReq = await client.request(for: "task-nag-\(task.id.uuidString)")
        #expect(nextReq?.timeInterval == 14_400)
        #expect(nextReq?.repeats == true)
    }
}

@Test func rapidConsecutiveReconcilesDoNotDuplicate() async {
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let wake = base.addingTimeInterval(5 * 3600)
    var task = TaskItem(
        title: "Проверить логи",
        status: .waiting,
        createdAt: base,
        lastUpdatedAt: base
    )

    let first = await scheduler.reconcile(tasks: [task], now: wake)
    #expect(first.notifiedTaskIDs == [task.id])

    task.lastNotifiedAt = wake
    let second = await scheduler.reconcile(tasks: [task], now: wake.addingTimeInterval(60))
    #expect(second.notifiedTaskIDs.isEmpty)
    #expect(second.sentSummary == false)
}

@Test func capsPendingRequestsAt64PrioritizingEarliestNextDue() async {
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client, maxPendingSlots: 64)
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    // 70 active tasks, none overdue yet, updated 1..70 minutes ago.
    // Tasks updated 70..7 minutes ago are earliest due (indices 70 down to 7).
    let tasks = (1...70).map { minutesAgo in
        TaskItem(
            title: "Task \(minutesAgo)",
            status: .inProgress,
            createdAt: now.addingTimeInterval(-TimeInterval(minutesAgo * 60)),
            lastUpdatedAt: now.addingTimeInterval(-TimeInterval(minutesAgo * 60))
        )
    }

    let staleTask = tasks[0] // updated 1 min ago -> should NOT be in top 64
    await client.seedPending(identifier: "task-nag-\(staleTask.id.uuidString)", taskID: staleTask.id)

    let result = await scheduler.reconcile(tasks: tasks, now: now)
    let pending = await client.pendingRequestIdentifiers()

    #expect(result.scheduledIdentifiers.count == 64)
    #expect(pending.count == 64)
    #expect(pending.contains("task-nag-\(staleTask.id.uuidString)") == false)
    #expect(pending.contains("task-nag-\(tasks[69].id.uuidString)") == true)
}

@Test func deliveredTriggerNotificationAdvancesLastNotifiedAtWithoutDuplicateCatchUp() async {
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let deliveredAt = base.addingTimeInterval(14_400)
    let tickAt = base.addingTimeInterval(14_430)

    let task = TaskItem(
        title: "ЮНУ API",
        assignee: "ЮНУ",
        status: .waiting,
        createdAt: base,
        lastUpdatedAt: base
    )
    let nagID = NotificationScheduler.nagIdentifier(for: task.id)
    await client.seedPending(identifier: nagID, taskID: task.id)
    await client.seedDelivered(identifier: nagID, date: deliveredAt)

    let result = await scheduler.reconcile(tasks: [task], now: tickAt)
    #expect(result.notifiedTaskIDs.isEmpty)
    #expect(result.sentSummary == false)
    #expect(result.deliveredTaskDates[task.id] == deliveredAt)
}

@Test func syncPendingSchedulesDoesNotFire1sAlertOnOverdueDetailEdit() async {
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let editTime = base.addingTimeInterval(5 * 3600)

    let task = TaskItem(
        title: "Обновлённый заголовок",
        status: .waiting,
        createdAt: base,
        lastUpdatedAt: base
    )

    await scheduler.syncPendingSchedules(
        tasks: [task],
        invalidatedTaskIDs: [task.id],
        now: editTime
    )

    let addCalls = await client.addCalls
    #expect(addCalls.count == 1)
    #expect(addCalls[0].identifier == NotificationScheduler.nagIdentifier(for: task.id))
    #expect(addCalls[0].timeInterval == 14_400)
    #expect(addCalls[0].repeats == true)
}
