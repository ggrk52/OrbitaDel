import Foundation
import Testing
@testable import TaskRadarCore

final class InMemoryPersistence: TaskPersisting, @unchecked Sendable {
    var stored: [TaskItem]
    var shouldThrowOnLoad: Error?
    var saveCallCount = 0

    init(stored: [TaskItem] = [], shouldThrowOnLoad: Error? = nil) {
        self.stored = stored
        self.shouldThrowOnLoad = shouldThrowOnLoad
    }

    func load() throws -> [TaskItem] {
        if let shouldThrowOnLoad { throw shouldThrowOnLoad }
        return stored
    }

    func save(_ tasks: [TaskItem]) throws {
        saveCallCount += 1
        stored = tasks
    }
}

final class MutableClock: @unchecked Sendable {
    var current: Date
    init(_ current: Date) { self.current = current }
}

@MainActor
private func makeStore(
    stored: [TaskItem] = [],
    loadError: Error? = nil,
    start: Date = Date(timeIntervalSince1970: 1_700_000_000)
) -> (TaskStore, InMemoryPersistence, MockNotificationCenterClient, MutableClock) {
    let persistence = InMemoryPersistence(stored: stored, shouldThrowOnLoad: loadError)
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let clock = MutableClock(start)
    let store = TaskStore(
        persistence: persistence,
        scheduler: scheduler,
        clock: { clock.current }
    )
    return (store, persistence, client, clock)
}

@Test @MainActor func rejectsBlankTitleAndTrimsInputs() async {
    let (store, persistence, _, _) = makeStore()
    await store.loadAndReconcile()

    let rejected = await store.addTask(title: "   \n\t ", assignee: "ЮНУ")
    #expect(rejected == nil)
    #expect(store.tasks.isEmpty)

    let created = await store.addTask(
        title: "  Разобраться с ЮНУ по API  ",
        assignee: "  ЮНУ ",
        project: "  Заказы ",
        status: .waiting
    )
    #expect(created?.title == "Разобраться с ЮНУ по API")
    #expect(created?.assignee == "ЮНУ")
    #expect(created?.project == "Заказы")
    #expect(store.tasks.count == 1)
    #expect(persistence.stored.count == 1)
}

@Test @MainActor func recordPingWithEmptyNoteDefaultsSummaryAndResets4hTimer() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, _, clock) = makeStore(start: base)
    await store.loadAndReconcile()

    let task = await store.addTask(title: "ЮНУ зависший заказ", assignee: "ЮНУ", status: .waiting)
    let id = try! #require(task?.id)

    clock.current = base.addingTimeInterval(5 * 3600)
    await store.reconcileNow()
    #expect(store.tasks[0].isOverdue(at: clock.current) == true)
    #expect(store.overdueCount == 1)

    await store.recordPing(taskID: id, note: "   ")
    let updated = store.tasks[0]
    #expect(updated.lastUpdatedAt == clock.current)
    #expect(updated.lastNotifiedAt == nil)
    #expect(updated.isOverdue(at: clock.current) == false)
    #expect(updated.updates.last?.kind == .pinged)
    #expect(updated.updates.last?.summary == "Пнул ответственного")
    #expect(store.overdueCount == 0)
}

@Test @MainActor func reopeningDoneTaskResetsTimerAndResumesNotifications() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, client, clock) = makeStore(start: base)
    await store.loadAndReconcile()

    let task = await store.addTask(title: "Проверить отправку", assignee: "ЮНУ", status: .inProgress)
    let id = try! #require(task?.id)

    await store.updateStatus(taskID: id, status: .done)
    #expect(store.tasks[0].completedAt == base)
    let pendingAfterDone = await client.pendingRequestIdentifiers()
    #expect(pendingAfterDone.isEmpty)

    clock.current = base.addingTimeInterval(6 * 3600)
    await store.updateStatus(taskID: id, status: .waiting, note: "Снова воспроизвелось")

    let reopened = store.tasks[0]
    #expect(reopened.status == .waiting)
    #expect(reopened.completedAt == nil)
    #expect(reopened.lastUpdatedAt == clock.current)
    #expect(reopened.lastNotifiedAt == nil)
    let pendingAfterReopen = await client.pendingRequestIdentifiers()
    #expect(pendingAfterReopen.contains(NotificationScheduler.nagIdentifier(for: id)))
}

@Test @MainActor func filteringAndUrgencySorting() async {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let veryOld = TaskItem(
        title: "Очень старая",
        assignee: "ЮНУ",
        status: .waiting,
        createdAt: now.addingTimeInterval(-8 * 3600),
        lastUpdatedAt: now.addingTimeInterval(-8 * 3600)
    )
    let slightlyOverdue = TaskItem(
        title: "Чуть просрочена",
        assignee: "Бэк",
        status: .blocked,
        createdAt: now.addingTimeInterval(-5 * 3600),
        lastUpdatedAt: now.addingTimeInterval(-5 * 3600)
    )
    let fresh = TaskItem(
        title: "Свежая задача",
        assignee: "ЮНУ",
        status: .inProgress,
        createdAt: now.addingTimeInterval(-3600),
        lastUpdatedAt: now.addingTimeInterval(-3600)
    )
    let finished = TaskItem(
        title: "Закрыта",
        assignee: "ЮНУ",
        status: .done,
        createdAt: now.addingTimeInterval(-10 * 3600),
        lastUpdatedAt: now.addingTimeInterval(-10 * 3600),
        completedAt: now
    )

    let (store, _, _, _) = makeStore(stored: [fresh, finished, slightlyOverdue, veryOld], start: now)
    await store.loadAndReconcile()

    store.selectedFilter = .overdue
    #expect(store.filteredTasks.map(\.id) == [veryOld.id, slightlyOverdue.id])

    store.selectedFilter = .active
    #expect(store.filteredTasks.map(\.id) == [veryOld.id, slightlyOverdue.id, fresh.id])

    store.selectedAssignee = "ЮНУ"
    #expect(store.filteredTasks.map(\.id) == [veryOld.id, fresh.id])

    store.selectedAssignee = nil
    store.searchQuery = "просрочена"
    #expect(store.filteredTasks.map(\.id) == [slightlyOverdue.id])

    store.searchQuery = ""
    store.selectedFilter = .done
    #expect(store.filteredTasks.map(\.id) == [finished.id])
}

@Test @MainActor func corruptPersistenceSurfacesLoadErrorWithoutOverwriting() async {
    let err = TaskStoreLoadError.corruptData(
        backupURL: URL(fileURLWithPath: "/tmp/tasks.corrupt.123.json"),
        underlying: NSError(domain: "Test", code: 1)
    )
    let (store, persistence, _, _) = makeStore(loadError: err)
    await store.loadAndReconcile()

    #expect(store.loadErrorMessage != nil)
    #expect(store.tasks.isEmpty)
    #expect(persistence.saveCallCount == 0)
}

@Test @MainActor func concurrentReconcileNowCallsDoNotDuplicateOrClobberPing() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let wake = base.addingTimeInterval(5 * 3600)
    let overdue = TaskItem(
        title: "ЮНУ заказ",
        assignee: "ЮНУ",
        status: .waiting,
        createdAt: base,
        lastUpdatedAt: base
    )
    let persistence = InMemoryPersistence(stored: [overdue])
    let client2 = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client2)
    let clock = MutableClock(base)
    let concurrentStore = TaskStore(persistence: persistence, scheduler: scheduler, clock: { clock.current })

    await concurrentStore.loadAndReconcile()

    clock.current = wake
    await client2.setAddDelay(nanoseconds: 50_000_000)

    async let first: Void = concurrentStore.reconcileNow()
    async let second: Void = concurrentStore.reconcileNow()
    _ = await (first, second)

    let immediateNotifs = await client2.addCalls.filter {
        $0.identifier.hasPrefix("task-nag-now-") || $0.identifier == NotificationScheduler.summaryIdentifier
    }
    #expect(immediateNotifs.count == 1)

    // Verify recordPing during an in-flight reconcile is not clobbered
    clock.current = wake.addingTimeInterval(5 * 3600)
    async let slowReconcile: Void = concurrentStore.reconcileNow()
    try? await Task.sleep(nanoseconds: 10_000_000)
    clock.current = wake.addingTimeInterval(5 * 3600 + 5)
    await concurrentStore.recordPing(taskID: overdue.id, note: "Пнул прямо во время сверки")
    await slowReconcile

    #expect(concurrentStore.tasks[0].lastUpdatedAt == wake.addingTimeInterval(5 * 3600 + 5))
    #expect(concurrentStore.tasks[0].lastNotifiedAt == nil)
}

@Test @MainActor func mutationsMaintain64SlotCapImmediately() async {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let initial = (1...64).map { idx in
        TaskItem(
            title: "Task \(idx)",
            status: .waiting,
            createdAt: now.addingTimeInterval(-TimeInterval(idx * 60)),
            lastUpdatedAt: now.addingTimeInterval(-TimeInterval(idx * 60))
        )
    }

    let (store, _, client, _) = makeStore(stored: initial, start: now)
    await store.loadAndReconcile()
    #expect(await client.pendingRequestIdentifiers().count == 64)

    let added = await store.addTask(title: "Новая 65-я задача", status: .waiting)
    let addedID = try! #require(added?.id)
    #expect(await client.pendingRequestIdentifiers().count == 64)

    await store.deleteTask(taskID: initial[63].id)
    let pendingAfterDelete = await client.pendingRequestIdentifiers()
    #expect(pendingAfterDelete.count == 64)
    #expect(pendingAfterDelete.contains(NotificationScheduler.nagIdentifier(for: addedID)))
}
