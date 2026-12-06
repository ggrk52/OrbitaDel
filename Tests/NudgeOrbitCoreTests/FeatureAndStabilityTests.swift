import Foundation
import Testing
@testable import NudgeOrbitCore

@MainActor
private func makeFeatureStore(
    stored: [TaskItem] = [],
    start: Date = Date(timeIntervalSince1970: 1_700_000_000),
    quietHoursProvider: @escaping @Sendable () -> QuietHoursConfig = { QuietHoursConfig(isEnabled: false) }
) -> (TaskStore, InMemoryPersistence, MockNotificationCenterClient, MutableClock) {
    let persistence = InMemoryPersistence(stored: stored)
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client, quietHoursProvider: quietHoursProvider)
    let clock = MutableClock(start)
    let store = TaskStore(
        persistence: persistence,
        scheduler: scheduler,
        clock: { clock.current }
    )
    return (store, persistence, client, clock)
}

@Test @MainActor func customNagIntervalAffectsOverdueAndScheduling() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, client, clock) = makeFeatureStore(start: base)
    await store.loadAndReconcile()

    let task = await store.addTask(
        title: "Срочный созвон",
        assignee: "ЮНУ",
        status: .inProgress,
        nagIntervalSecondsOverride: NagIntervalPreset.oneHour.rawValue
    )!

    let nagID = NotificationScheduler.nagIdentifier(for: task.id)
    let scheduled = await client.request(for: nagID)
    #expect(scheduled?.timeInterval == 3_600)
    #expect(scheduled?.repeats == true)

    clock.current = base.addingTimeInterval(3_600)
    await store.reconcileNow()
    #expect(store.tasks[0].isOverdue(at: clock.current) == true)

    await store.updateNagInterval(taskID: task.id, interval: NagIntervalPreset.oneDay.rawValue)
    let updatedReq = await client.request(for: nagID)
    #expect(store.tasks[0].effectiveNagInterval == 86_400)
    #expect(store.tasks[0].isOverdue(at: clock.current) == false)
    #expect(updatedReq?.timeInterval == 86_400)
}

@Test @MainActor func snoozeSuppressesOverdueAndWakesOnSchedule() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, client, clock) = makeFeatureStore(start: base)
    await store.loadAndReconcile()

    let task = await store.addTask(title: "Согласовать релиз", assignee: "Иван", status: .waiting)!

    // Advance 5h -> overdue, then snooze 2h.
    clock.current = base.addingTimeInterval(5 * 3_600)
    #expect(store.tasks[0].isOverdue(at: clock.current) == true)

    await store.snoozeTask(taskID: task.id, by: 7_200, reason: "До созвона")
    #expect(store.tasks[0].isSnoozed(at: clock.current) == true)
    #expect(store.tasks[0].isOverdue(at: clock.current) == false)
    #expect(store.overdueCount == 0)

    let scheduledDuringSnooze = await client.request(for: NotificationScheduler.nagIdentifier(for: task.id))
    #expect(scheduledDuringSnooze?.timeInterval == 7_200)

    // Still snoozed after 1h
    clock.current = clock.current.addingTimeInterval(3_600)
    let midReconcile = await store.reconcileNowWithProbe(client: client)
    #expect(midReconcile == false)

    // Past snooze wake time -> overdue & fires wake catch-up, clearing snoozedUntil
    clock.current = base.addingTimeInterval(7 * 3_600 + 10)
    await store.reconcileNow()
    let nowReq = await client.request(for: NotificationScheduler.immediateNagIdentifier(for: task.id))
    #expect(nowReq?.timeInterval == 1)
    #expect(store.tasks[0].snoozedUntil == nil)

    // Manual ping while snoozed cancels snooze immediately
    await store.snoozeTask(taskID: task.id, by: 3_600)
    #expect(store.tasks[0].isSnoozed(at: clock.current) == true)
    await store.recordPing(taskID: task.id)
    #expect(store.tasks[0].snoozedUntil == nil)
    #expect(store.tasks[0].isSnoozed(at: clock.current) == false)
}

private extension TaskStore {
    func reconcileNowWithProbe(client: MockNotificationCenterClient) async -> Bool {
        let before = await client.addCalls.count
        await reconcileNow()
        let after = await client.addCalls.count
        return after > before
    }
}

@Test func quietHoursDefersCatchUpAndShiftsFutureTriggers() async {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 3 * 3_600)! // UTC+3

    let config = QuietHoursConfig(isEnabled: true, startHour: 22, startMinute: 0, endHour: 9, endMinute: 0)
    let nightTime = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 23, minute: 30))!
    let expectedMorning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9, minute: 0))!
    let daytime = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 14, minute: 0))!

    #expect(config.isQuiet(at: nightTime, calendar: calendar) == true)
    #expect(config.isQuiet(at: daytime, calendar: calendar) == false)
    #expect(config.nextActiveTime(after: nightTime, calendar: calendar) == expectedMorning)

    let earlyMorning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 3, minute: 15))!
    #expect(config.isQuiet(at: earlyMorning, calendar: calendar) == true)
    #expect(config.nextActiveTime(after: earlyMorning, calendar: calendar) == expectedMorning)

    // When reconciling during quiet hours with an overdue task, scheduler must NOT send immediate notification
    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client) { config }
    let overdueTask = TaskItem(
        title: "Ночной блокер",
        status: .blocked,
        createdAt: nightTime.addingTimeInterval(-6 * 3_600),
        lastUpdatedAt: nightTime.addingTimeInterval(-6 * 3_600)
    )

    // Override Calendar.current effect by testing scheduler with actual current-calendar night timestamp
    let curCal = Calendar.current
    let localNight = curCal.date(bySettingHour: 23, minute: 30, second: 0, of: Date())!
    let localTask = TaskItem(
        title: overdueTask.title,
        status: .blocked,
        createdAt: localNight.addingTimeInterval(-6 * 3_600),
        lastUpdatedAt: localNight.addingTimeInterval(-6 * 3_600)
    )

    let result = await scheduler.reconcile(tasks: [localTask], now: localNight)
    let immediateReq = await client.request(for: NotificationScheduler.immediateNagIdentifier(for: localTask.id))
    let deferredReq = await client.request(for: NotificationScheduler.nagIdentifier(for: localTask.id))

    #expect(result.notifiedTaskIDs.isEmpty)
    #expect(immediateReq == nil)
    #expect(deferredReq != nil)
    #expect((deferredReq?.timeInterval ?? 0) >= 8 * 3_600)
}

@Test @MainActor func undoDeleteRestoresTaskHierarchyAndSchedules() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, client, _) = makeFeatureStore(start: base)
    await store.loadAndReconcile()

    let root = await store.addTask(title: "Эпик", assignee: "Аня", project: "Backend", status: .inProgress)!
    let mid = await store.createSubtask(parentID: root.id, title: "Сервис авторизации", assignee: "Борис", status: .waiting)!
    let leaf = await store.createSubtask(parentID: mid.id, title: "Обновить токены", assignee: "Витя", status: .waiting)!
    let afterMid = await store.createContinuation(from: mid.id, title: "Интеграционные тесты", assignee: "Борис", status: .new)!

    await store.deleteTask(taskID: mid.id)
    #expect(store.tasks.count == 3)
    #expect(store.lastDeletedSnapshot?.task.id == mid.id)
    #expect(store.tasks.first(where: { $0.id == leaf.id })?.parentTaskID == root.id)

    let restored = await store.undoLastDelete()
    #expect(restored?.id == mid.id)
    #expect(store.lastDeletedSnapshot == nil)
    #expect(store.tasks.count == 4)
    #expect(store.tasks.first(where: { $0.id == leaf.id })?.parentTaskID == mid.id)
    #expect(store.tasks.first(where: { $0.id == afterMid.id })?.previousTaskID == mid.id)
    #expect(await client.request(for: NotificationScheduler.nagIdentifier(for: mid.id)) != nil)
}

@Test @MainActor func projectFilteringDueDateURLsAndSummaryBuilder() async {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, _, clock) = makeFeatureStore(start: base)
    await store.loadAndReconcile()

    let due = base.addingTimeInterval(3_600)
    let t1 = await store.addTask(
        title: "Проверить PR https://github.com/org/repo/pull/42 и тикет https://jira.example.com/browse/OPS-12",
        assignee: "ЮНУ",
        project: "Billing",
        status: .waiting,
        dueDate: due
    )!
    _ = await store.addTask(
        title: "Обновить дизайн https://github.com/org/repo/pull/42",
        assignee: "Лена",
        project: "Mobile",
        status: .inProgress
    )!

    #expect(store.distinctProjects == ["Billing", "Mobile"])
    store.selectedProject = "Billing"
    #expect(store.filteredTasks.map(\.id) == [t1.id])

    clock.current = due.addingTimeInterval(60)
    #expect(store.tasks[0].isDueOverdue(at: clock.current) == true)

    let urls = TaskSummaryBuilder.extractURLs(from: t1.title)
    #expect(urls.map(\.absoluteString) == [
        "https://github.com/org/repo/pull/42",
        "https://jira.example.com/browse/OPS-12"
    ])

    let summary = TaskSummaryBuilder.buildPingSummary(tasks: store.filteredTasks, assignee: "ЮНУ", now: clock.current)
    #expect(summary.contains("Привет, ЮНУ!"))
    #expect(summary.contains("Billing"))
    #expect(summary.contains("Ждём ответа"))

    await store.updateDueDate(taskID: t1.id, dueDate: nil)
    #expect(store.tasks[0].dueDate == nil)
}

@Test @MainActor func stabilityStress500TasksConcurrentMutationsAndScaling() async {
    let startWall = Date()
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let (store, _, client, clock) = makeFeatureStore(start: base)
    await store.loadAndReconcile()

    var createdIDs: [UUID] = []
    for i in 0..<500 {
        let parentID = (i > 0 && i % 5 != 0) ? createdIDs[i - 1] : nil
        let previousID = (i > 1 && i % 7 == 0) ? createdIDs[i - 2] : nil
        let item = await store.addTask(
            title: "Задача #\(i) с проверкой производительности",
            assignee: "User\(i % 10)",
            project: "Project\(i % 5)",
            status: (i % 4 == 0) ? .blocked : .waiting,
            parentTaskID: parentID,
            previousTaskID: previousID,
            nagIntervalSecondsOverride: (i % 3 == 0) ? 3_600 : nil
        )!
        createdIDs.append(item.id)
    }

    // Verify 64 notification slot cap is strictly respected even under 500 active tasks
    let pendingCount = await client.pendingRequestIdentifiers().count
    #expect(pendingCount <= 64)

    // Interleave concurrent reconcile calls + pings + tree layout
    var pendingJobs: [Task<Void, Never>] = []
    for step in 0..<40 {
        let targetID = createdIDs[step * 10]
        pendingJobs.append(Task { @MainActor in
            await store.recordPing(taskID: targetID, note: "Ping \(step)")
        })
        pendingJobs.append(Task { @MainActor in
            clock.current = clock.current.addingTimeInterval(15)
            await store.reconcileNow()
        })
        pendingJobs.append(Task { @MainActor in
            _ = store.visibleTreeRows(collapsedParentIDs: [])
        })
    }
    for job in pendingJobs {
        await job.value
    }

    let snoozeTarget = createdIDs[12]
    await store.snoozeTask(taskID: snoozeTarget, by: 3_600)
    await store.deleteTask(taskID: snoozeTarget)
    await store.undoLastDelete()

    let rows = store.visibleTreeRows(collapsedParentIDs: [])
    #expect(rows.count == 500)
    #expect(Set(rows.map(\.id)).count == 500)
    #expect(await client.pendingRequestIdentifiers().count <= 64)

    let elapsed = Date().timeIntervalSince(startWall)
    #expect(elapsed < 5.0)
}

@Test func energyRegressionZeroRepeatForeverAnimationsAndCachedMenuBarIcon() throws {
    let testsFile = URL(fileURLWithPath: #filePath)
    let repoRoot = testsFile
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let sourcesDir = repoRoot.appendingPathComponent("Sources")

    let enumerator = FileManager.default.enumerator(
        at: sourcesDir,
        includingPropertiesForKeys: [.isRegularFileKey]
    )

    var swiftFiles: [URL] = []
    while let url = enumerator?.nextObject() as? URL {
        if url.pathExtension == "swift" {
            swiftFiles.append(url)
        }
    }
    #expect(!swiftFiles.isEmpty)

    for fileURL in swiftFiles {
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(
            content.contains("repeatForever") == false,
            "Found forbidden repeatForever animation in \(fileURL.lastPathComponent) — causes continuous idle energy drain"
        )
    }

    let appFile = sourcesDir.appendingPathComponent("NudgeOrbit/NudgeOrbitApp.swift")
    let appSource = try String(contentsOf: appFile, encoding: .utf8)
    #expect(appSource.contains("NudgeOrbitMenuBarIcon.templateImage"))
    #expect(appSource.contains("makeTemplateImage()") == false)
}

@Test func migratesLegacyTaskRadarStoreLosslessly() throws {
    let fm = FileManager.default
    let tempDir = fm.temporaryDirectory.appendingPathComponent("NudgeOrbitMigrationTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: tempDir) }

    let legacyFile = tempDir.appendingPathComponent("TaskRadar/tasks.json")
    let targetFile = tempDir.appendingPathComponent("NudgeOrbit/tasks.json")

    let legacyStore = TaskFileStore(fileURL: legacyFile)
    let seed = [TaskItem(title: "Мигрированная задача", assignee: "ЮНУ", project: "Core", status: .waiting)]
    try legacyStore.save(seed)

    let migratedStore = TaskFileStore(fileURL: targetFile, legacySourceURL: legacyFile)
    let loaded = try migratedStore.load()

    #expect(loaded.count == 1)
    #expect(loaded.first?.title == "Мигрированная задача")
    #expect(fm.fileExists(atPath: targetFile.path) == true)
    #expect(fm.fileExists(atPath: legacyFile.path) == true)
}
