import Foundation
import Testing
@testable import NudgeOrbitCore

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

@Test @MainActor func createSubtaskAndContinuationScheduleIndependent4HourTimers() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, client, _) = makeStore(start: base)
    await store.loadAndReconcile()

    let root = try! #require(await store.addTask(title: "ЮНУ: ошибка API заказов", assignee: "ЮНУ", project: "API", status: .waiting))
    let child = try! #require(await store.createSubtask(parentID: root.id, title: "Собрать payload-ы", assignee: "Сергей"))
    let next = try! #require(await store.createContinuation(from: root.id, title: "Проверить повторную отправку на проде", assignee: "ЮНУ"))

    #expect(child.parentTaskID == root.id)
    #expect(child.project == "API")
    #expect(next.previousTaskID == root.id)
    #expect(next.project == "API")
    #expect(store.subtasks(of: root.id).map(\.id) == [child.id])
    #expect(store.continuations(of: root.id).map(\.id) == [next.id])

    let pending = await client.pendingRequestIdentifiers()
    #expect(pending.contains(NotificationScheduler.nagIdentifier(for: root.id)))
    #expect(pending.contains(NotificationScheduler.nagIdentifier(for: child.id)))
    #expect(pending.contains(NotificationScheduler.nagIdentifier(for: next.id)))
}

@Test @MainActor func rejectsSelfAndMultiHopCyclesForParentAndContinuation() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, _, _) = makeStore(start: base)
    await store.loadAndReconcile()

    let a = try! #require(await store.addTask(title: "A"))
    let b = try! #require(await store.createSubtask(parentID: a.id, title: "B"))
    let c = try! #require(await store.createSubtask(parentID: b.id, title: "C"))

    #expect(await store.setParent(a.id, for: a.id) == false)
    #expect(await store.setParent(c.id, for: a.id) == false)
    #expect(store.parentTask(of: store.tasks.first { $0.id == a.id }!) == nil)

    #expect(await store.linkContinuation(b.id, after: a.id) == true)
    #expect(await store.linkContinuation(c.id, after: b.id) == true)
    #expect(await store.linkContinuation(a.id, after: a.id) == false)
    #expect(await store.linkContinuation(a.id, after: c.id) == false)
}

@Test @MainActor func deletingMiddleTaskRelinksSubtasksAndContinuations() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, _, _) = makeStore(start: base)
    await store.loadAndReconcile()

    let a = try! #require(await store.addTask(title: "A"))
    let b = try! #require(await store.addTask(title: "B", parentTaskID: a.id, previousTaskID: a.id))
    let c = try! #require(await store.addTask(title: "C", parentTaskID: b.id, previousTaskID: b.id))

    await store.deleteTask(taskID: b.id)

    let remainingC = try! #require(store.tasks.first { $0.id == c.id })
    #expect(remainingC.parentTaskID == a.id)
    #expect(remainingC.previousTaskID == a.id)
    #expect(store.tasks.contains { $0.id == b.id } == false)
}

@Test @MainActor func cascadeClosingParentClosesDescendantsNotContinuations() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, client, _) = makeStore(start: base)
    await store.loadAndReconcile()

    let parent = try! #require(await store.addTask(title: "Parent", status: .waiting))
    let child = try! #require(await store.createSubtask(parentID: parent.id, title: "Child"))
    let grandchild = try! #require(await store.createSubtask(parentID: child.id, title: "Grandchild"))
    let continuation = try! #require(await store.createContinuation(from: parent.id, title: "Next phase"))

    #expect(store.openSubtaskCount(of: parent.id) == 2)

    await store.updateStatus(taskID: parent.id, status: .done, includeSubtasks: true)

    #expect(store.tasks.first { $0.id == parent.id }?.status == .done)
    #expect(store.tasks.first { $0.id == child.id }?.status == .done)
    #expect(store.tasks.first { $0.id == grandchild.id }?.status == .done)
    #expect(store.tasks.first { $0.id == continuation.id }?.status == .waiting)

    let pending = await client.pendingRequestIdentifiers()
    #expect(pending == [NotificationScheduler.nagIdentifier(for: continuation.id)])
}

@Test @MainActor func visibleTreeRowsIndentsWhenParentVisibleAndShowsParentBadgeWhenParentFilteredOut() async {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let parent = TaskItem(
        title: "Разобраться с ЮНУ",
        assignee: "ЮНУ",
        status: .waiting,
        createdAt: now.addingTimeInterval(-3600),
        lastUpdatedAt: now.addingTimeInterval(-3600)
    )
    let overdueSubtask = TaskItem(
        title: "Снять логи API",
        assignee: "Бэкенд",
        status: .waiting,
        createdAt: now.addingTimeInterval(-5 * 3600),
        lastUpdatedAt: now.addingTimeInterval(-5 * 3600),
        parentTaskID: parent.id
    )

    let (store, _, _, _) = makeStore(stored: [parent, overdueSubtask], start: now)
    await store.loadAndReconcile()

    store.selectedFilter = .active
    let activeRows = store.visibleTreeRows(collapsedParentIDs: [])
    #expect(activeRows.map(\.task.id) == [parent.id, overdueSubtask.id])
    #expect(activeRows[0].depth == 0)
    #expect(activeRows[0].hasVisibleChildren == true)
    #expect(activeRows[0].openSubtaskCount == 1)
    #expect(activeRows[1].depth == 1)

    let collapsedRows = store.visibleTreeRows(collapsedParentIDs: [parent.id])
    #expect(collapsedRows.map(\.task.id) == [parent.id])

    store.selectedFilter = .overdue
    let overdueRows = store.visibleTreeRows(collapsedParentIDs: [])
    #expect(overdueRows.map(\.task.id) == [overdueSubtask.id])
    #expect(overdueRows[0].depth == 0)
    #expect(overdueRows[0].parentTitle == "Разобраться с ЮНУ")
}

@Test @MainActor func visibleTreeRowsDirectSubtaskCountsMatchNestedHierarchy() async {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, _, _) = makeStore(start: now)
    await store.loadAndReconcile()

    let parent = try! #require(await store.addTask(title: "Parent", status: .waiting))
    let child = try! #require(await store.createSubtask(parentID: parent.id, title: "Child"))
    _ = try! #require(await store.createSubtask(parentID: child.id, title: "Grandchild"))

    let rows = store.visibleTreeRows(collapsedParentIDs: [])
    let parentRow = try! #require(rows.first { $0.task.id == parent.id })
    // Direct child count is 1, so openSubtaskCount on the row badge must be <= subtaskCount (1/1, not 2/1).
    #expect(parentRow.subtaskCount == 1)
    #expect(parentRow.openSubtaskCount == 1)
    // Cascade prompt still reports all 2 open descendants.
    #expect(store.openSubtaskCount(of: parent.id) == 2)
}

@Test @MainActor func singleTaskCompletionKeepsSubtasksOpenAndScheduled() async {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, client, _) = makeStore(start: now)
    await store.loadAndReconcile()

    let parent = try! #require(await store.addTask(title: "Parent", status: .waiting))
    let child = try! #require(await store.createSubtask(parentID: parent.id, title: "Child"))

    await store.updateStatus(taskID: parent.id, status: .done, includeSubtasks: false)

    #expect(store.tasks.first { $0.id == parent.id }?.status == .done)
    #expect(store.tasks.first { $0.id == child.id }?.status == .waiting)
    let pending = await client.pendingRequestIdentifiers()
    #expect(pending == [NotificationScheduler.nagIdentifier(for: child.id)])
}

@Test @MainActor func pulseMetricsAndStatusColumnTasks() async {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let overdueWaiting = TaskItem(
        title: "ЮНУ API",
        assignee: "ЮНУ",
        status: .waiting,
        createdAt: now.addingTimeInterval(-5 * 3600),
        lastUpdatedAt: now.addingTimeInterval(-5 * 3600)
    )
    let freshInProgress = TaskItem(
        title: "Логи",
        assignee: "Бэк",
        status: .inProgress,
        createdAt: now.addingTimeInterval(-3 * 3600),
        lastUpdatedAt: now.addingTimeInterval(-3 * 3600)
    )
    let newerWaiting = TaskItem(
        title: "Тест",
        assignee: "ЮНУ",
        status: .waiting,
        createdAt: now.addingTimeInterval(-1800),
        lastUpdatedAt: now.addingTimeInterval(-1800)
    )
    let doneTask = TaskItem(
        title: "Готово",
        assignee: "ЮНУ",
        status: .done,
        createdAt: now.addingTimeInterval(-10 * 3600),
        lastUpdatedAt: now,
        completedAt: now
    )

    let (store, _, _, _) = makeStore(
        stored: [newerWaiting, doneTask, freshInProgress, overdueWaiting],
        start: now
    )
    await store.loadAndReconcile()

    #expect(store.activeCount == 3)
    #expect(store.soonestRemainingSeconds == 3600)
    #expect(store.tasks(for: .waiting).map(\.id) == [overdueWaiting.id, newerWaiting.id])

    store.selectedFilter = .overdue
    #expect(store.tasks(for: .waiting).map(\.id) == [overdueWaiting.id])
    #expect(store.tasks(for: .inProgress).isEmpty)

    store.selectedFilter = .active
    store.selectedAssignee = "ЮНУ"
    #expect(store.tasks(for: .inProgress).isEmpty)
    #expect(store.tasks(for: .waiting).map(\.id) == [overdueWaiting.id, newerWaiting.id])

    store.selectedAssignee = nil
    store.searchQuery = "ЮНУ"
    #expect(store.tasks(for: .waiting).map(\.id) == [overdueWaiting.id, newerWaiting.id])
    #expect(store.tasks(for: .inProgress).isEmpty)

    // When all remaining active tasks are overdue, soonestRemainingSeconds is nil.
    await store.updateStatus(taskID: freshInProgress.id, status: .done)
    await store.updateStatus(taskID: newerWaiting.id, status: .done)
    #expect(store.soonestRemainingSeconds == nil)
}
