# TaskRadar Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and package **TaskRadar**, a native macOS work-task tracker for a project manager with Menu Bar counter, global `⌥Space` quick capture, full split workspace, and strict 24/7 4-hour recurring follow-up notifications.

**Architecture:** Split the project into a pure Swift domain/scheduling library (`TaskRadarCore`) tested with Swift Testing (`import Testing`), and a macOS SwiftUI + AppKit + Carbon executable target (`TaskRadar`) packaged as a signed `.app` bundle via `swift build` without `Xcode.app`. `TaskStore` coordinates atomic JSON persistence (`TaskFileStore`) and the 4-hour notification engine (`NotificationScheduler`), while `SystemNotificationClient` and `GlobalHotKeyManager` bridge `UNUserNotificationCenter` and `Carbon.HIToolbox`.

**Tech Stack:** Swift 6.4 (SwiftPM, `swift-tools-version: 6.0`), macOS 14+ SDK (`MacOSX26.5`/`MacOSX27.2`), SwiftUI, AppKit, UserNotifications, Carbon.HIToolbox, Swift Testing (`Testing.framework`), `codesign` (ad-hoc).

**Spec:** `docs/superpowers/specs/2026-12-04-task-radar-design.md`

## Global Constraints

- Target platform: macOS Apple Silicon (`arm64`), buildable strictly via `swift build` / `swift test` in Command Line Tools without `Xcode.app` or `xcodebuild`.
- Notification interval: strictly `14_400` seconds (4 hours), 24/7 with no quiet-hours pause; stops immediately when status is `Выполнено` (`.done`) or task is deleted.
- Wake/launch catch-up rule: 1 overdue task triggers an individual notification with `Пнул (сбросить 4ч)` and `Выполнено` actions; 2+ overdue tasks trigger 1 grouped summary notification (`task-nag-summary`); affected tasks shift `lastNotifiedAt = now` and reschedule `now + 4h`.
- Bundle & storage paths: signed `.app` with `CFBundleIdentifier = com.local.TaskRadar` installed at `~/Applications/TaskRadar.app`; data stored atomically at `~/Library/Application Support/TaskRadar/tasks.json`.
- Window lifecycle: closing the main window must NOT terminate the app; Menu Bar item and 4-hour reconciler remain active.

## Review Focus

- **Rapid consecutive reconciles (wake + 60s timer firing back-to-back):** `NotificationScheduler.reconcile(now:)` must not emit duplicate notifications within `< 4h` of `lastNotifiedAt` (pinned in Task 3).
- **Corrupted `tasks.json` on startup:** `TaskFileStore.load()` must back up invalid JSON to `tasks.corrupt.<timestamp>.json` and throw an explicit error instead of crashing or silently overwriting user tasks with `[]` (pinned in Task 2).
- **Exceeding macOS 64-pending-notification cap:** With >64 active tasks, `NotificationScheduler` must schedule the 64 tasks with earliest `nextDueDate` and cancel stale triggers outside the top 64 (pinned in Task 3).
- **Reopening a completed (`.done`) task:** Changing status from `.done` back to an active status must clear `completedAt`, set `lastUpdatedAt = now`, clear `lastNotifiedAt`, and resume 4h scheduling (pinned in Task 4).
- **Whitespace-only title vs empty ping note:** Creating a task with blank/whitespace title must return `nil`/throw without inserting an empty row, whereas `recordPing` with an empty note must default to `"Пнул ответственного"` and reset the 4h timer (pinned in Task 4).

---

## File Map

- `Package.swift` — SwiftPM targets (`TaskRadarCore`, `TaskRadar`, `TaskRadarCoreTests`)
- `Sources/TaskRadarCore/Models.swift` — Core structs, enums, timing helpers (`nagIntervalSeconds = 14_400`)
- `Sources/TaskRadarCore/TaskFileStore.swift` — `TaskPersisting` + atomic JSON store with corrupt backup
- `Sources/TaskRadarCore/NotificationScheduling.swift` — `NotificationCenterClient` protocol + `NotificationScheduler`
- `Sources/TaskRadarCore/TaskStore.swift` — `@Observable @MainActor TaskStore` state & reconciler loop
- `Sources/TaskRadar/SystemNotificationClient.swift` — `UNUserNotificationCenter` adapter + action delegate
- `Sources/TaskRadar/GlobalHotKeyManager.swift` — Carbon `⌥Space` hotkey + wake observer
- `Sources/TaskRadar/AppDelegate.swift` — Window lifecycle preservation + floating Quick Capture `NSPanel`
- `Sources/TaskRadar/Views/MainWindowView.swift` — Split PM workspace (sidebar, list, inspector)
- `Sources/TaskRadar/Views/TaskRowView.swift` — Task row with silence timer, inline status, ping/done actions
- `Sources/TaskRadar/Views/MenuBarPopoverView.swift` — Menu Bar quick-add + overdue list
- `Sources/TaskRadar/Views/QuickCapturePanelView.swift` — Floating HUD form (`Enter` save, `Esc` close)
- `Sources/TaskRadar/Views/SettingsView.swift` — Hotkey toggle, notification status, test alert button
- `Sources/TaskRadar/TaskRadarApp.swift` — `@main` app entry wiring windows and `MenuBarExtra`
- `scripts/build_app.sh` — Release build, `.icns` generation, `Info.plist`, ad-hoc `codesign`, install to `~/Applications/TaskRadar.app`
- `Tests/TaskRadarCoreTests/ModelsTests.swift`
- `Tests/TaskRadarCoreTests/TaskFileStoreTests.swift`
- `Tests/TaskRadarCoreTests/NotificationSchedulerTests.swift`
- `Tests/TaskRadarCoreTests/TaskStoreTests.swift`

---

### Task 1: SwiftPM Scaffold & Core Domain Models

**Files:**
- Create: `Package.swift`
- Create: `Sources/TaskRadarCore/Models.swift`
- Test: `Tests/TaskRadarCoreTests/ModelsTests.swift`

**Interfaces:**
- Produces in `TaskRadarCore`:
  - `public let nagIntervalSeconds: TimeInterval = 14_400`
  - `public enum TaskStatus: String, Codable, CaseIterable, Sendable` (`.new`, `.inProgress`, `.waiting`, `.blocked`, `.done`; `displayName: String`; `isActive: Bool`)
  - `public enum TaskUpdateKind: String, Codable, Sendable` (`.created`, `.statusChanged`, `.pinged`, `.note`)
  - `public struct TaskUpdateEntry: Identifiable, Codable, Equatable, Sendable` (`id`, `timestamp`, `kind`, `summary`)
  - `public struct TaskItem: Identifiable, Codable, Equatable, Sendable` (`id`, `title`, `assignee`, `project`, `status`, `createdAt`, `lastUpdatedAt`, `lastNotifiedAt`, `completedAt`, `updates`)
  - `TaskItem` helpers: `silenceDuration(at: Date) -> TimeInterval`, `isOverdue(at: Date) -> Bool`, `nextScheduledNagDate() -> Date?`, `isCatchUpDue(at: Date) -> Bool`
  - `public enum TaskFilter: String, CaseIterable, Identifiable, Sendable` (`.overdue`, `.active`, `.waiting`, `.blocked`, `.done`)

- [ ] **Step 1: Initialize git repository and `Package.swift`**

Create `/Users/serg_goat/Documents/TaskRadar/Package.swift` with `swift-tools-version: 6.0`, platform `.macOS(.v14)`, library target `TaskRadarCore`, executable target `TaskRadar` (depending on `TaskRadarCore`), and test target `TaskRadarCoreTests` (depending on `TaskRadarCore`).

- [ ] **Step 2: Write the failing test in `Tests/TaskRadarCoreTests/ModelsTests.swift`**

```swift
import Foundation
import Testing
@testable import TaskRadarCore

@Test func overdueAndNextNagCalculations() {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    var task = TaskItem(
        title: "Разобраться с ЮНУ по API",
        assignee: "ЮНУ",
        project: "Заказы",
        status: .waiting,
        createdAt: base,
        lastUpdatedAt: base
    )

    #expect(task.isOverdue(at: base.addingTimeInterval(14_399)) == false)
    #expect(task.isOverdue(at: base.addingTimeInterval(14_400)) == true)
    #expect(task.nextScheduledNagDate() == base.addingTimeInterval(14_400))
    #expect(task.isCatchUpDue(at: base.addingTimeInterval(14_400)) == true)

    task.lastNotifiedAt = base.addingTimeInterval(14_500)
    #expect(task.nextScheduledNagDate() == base.addingTimeInterval(14_500 + 14_400))
    #expect(task.isCatchUpDue(at: base.addingTimeInterval(14_500 + 60)) == false)

    task.status = .done
    task.completedAt = base.addingTimeInterval(15_000)
    #expect(task.isOverdue(at: base.addingTimeInterval(50_000)) == false)
    #expect(task.nextScheduledNagDate() == nil)
    #expect(task.isCatchUpDue(at: base.addingTimeInterval(50_000)) == false)
}
```

- [ ] **Step 3: Run test to verify it fails**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift test --filter ModelsTests`
Expected: FAIL (missing `Models.swift` symbols).

- [ ] **Step 4: Implement `Sources/TaskRadarCore/Models.swift`**

Implement `nagIntervalSeconds`, `TaskStatus` (with Russian display names `Новая`, `В работе`, `Ждём ответа`, `Зависла`, `Выполнено`), `TaskUpdateKind`, `TaskUpdateEntry`, `TaskItem`, `TaskFilter`, and duration formatting helper `formatDurationRu(_ interval: TimeInterval) -> String` (e.g. `"4ч 15м"`). Note: `nextScheduledNagDate()` anchors from `max(lastUpdatedAt, lastNotifiedAt ?? .distantPast) + nagIntervalSeconds` when `status.isActive`, returning `nil` when `.done`.

- [ ] **Step 5: Run test to verify it passes**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift test --filter ModelsTests`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git init && git add Package.swift Sources/TaskRadarCore/Models.swift Tests/TaskRadarCoreTests/ModelsTests.swift docs/ && git commit -m "feat: scaffold SwiftPM package and core task models"
```

---

### Task 2: Atomic JSON Persistence (`TaskFileStore`)

**Files:**
- Create: `Sources/TaskRadarCore/TaskFileStore.swift`
- Test: `Tests/TaskRadarCoreTests/TaskFileStoreTests.swift`

**Interfaces:**
- Consumes: `TaskItem` from `Models.swift`
- Produces:
  - `public protocol TaskPersisting: Sendable { func load() throws -> [TaskItem]; func save(_ tasks: [TaskItem]) throws }`
  - `public enum TaskStoreLoadError: Error, LocalizedError` (`.corruptData(backupURL: URL, underlying: Error)`)
  - `public final class TaskFileStore: TaskPersisting, Sendable` with `init(fileURL: URL = TaskFileStore.defaultFileURL())` and `static func defaultFileURL() -> URL` (`~/Library/Application Support/TaskRadar/tasks.json`)

- [ ] **Step 1: Write failing tests in `Tests/TaskRadarCoreTests/TaskFileStoreTests.swift`**

Include tests covering:
1. `loadWhenFileDoesNotExistReturnsEmpty`: fresh temp dir returns `[]` without error.
2. `roundTripSaveAndLoadPreservesTasksAndDates`: saves a `TaskItem` with ISO8601 dates and updates, loads back equal `[TaskItem]`.
3. `corruptJSONCreatesBackupAndThrows` *(Review Focus #2)*: writes `"{not-valid-json"` to `fileURL`, calls `load()`, expects `TaskStoreLoadError.corruptData`, verifies backup file exists in same directory and original corrupt file is moved/preserved.

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift test --filter TaskFileStoreTests`
Expected: FAIL.

- [ ] **Step 3: Implement `Sources/TaskRadarCore/TaskFileStore.swift`**

Implement `TaskFileStore` using `JSONEncoder` / `JSONDecoder` with `.iso8601` date strategies and `.prettyPrinted`. On `save`, create parent directories and write atomically (`data.write(to: fileURL, options: .atomic)`). On `load`, if file doesn't exist return `[]`; on decode error, copy/move the bad file to `tasks.corrupt.<unixTimestamp>.json` in the same folder and throw `TaskStoreLoadError.corruptData`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift test --filter TaskFileStoreTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git add Sources/TaskRadarCore/TaskFileStore.swift Tests/TaskRadarCoreTests/TaskFileStoreTests.swift && git commit -m "feat: add atomic JSON TaskFileStore with corrupt backup"
```

---

### Task 3: 4-Hour Recurring Notification Engine (`NotificationScheduler`)

**Files:**
- Create: `Sources/TaskRadarCore/NotificationScheduling.swift`
- Test: `Tests/TaskRadarCoreTests/NotificationSchedulerTests.swift`

**Interfaces:**
- Consumes: `TaskItem`, `nagIntervalSeconds` from `Models.swift`
- Produces:
  - `public struct ScheduledNotificationRequest: Equatable, Sendable` (`identifier: String`, `title: String`, `subtitle: String`, `body: String`, `categoryIdentifier: String`, `timeInterval: TimeInterval`, `repeats: Bool`, `taskID: UUID?`)
  - `public protocol NotificationCenterClient: Sendable` with:
    - `func pendingRequestIdentifiers() async -> [String]`
    - `func add(_ request: ScheduledNotificationRequest) async throws`
    - `func removePending(identifiers: [String]) async`
  - `public struct NotificationReconcileResult: Equatable, Sendable` (`notifiedTaskIDs: [UUID]`, `sentSummary: Bool`, `scheduledIdentifiers: [String]`)
  - `public final class NotificationScheduler: Sendable` (`maxPendingSlots: Int = 64`, `init(client: NotificationCenterClient, maxPendingSlots: Int = 64)`, `func reconcile(tasks: [TaskItem], now: Date) async -> NotificationReconcileResult`, `func cancel(taskID: UUID) async`, `func reschedule(task: TaskItem, now: Date) async`)

- [ ] **Step 1: Write failing tests in `Tests/TaskRadarCoreTests/NotificationSchedulerTests.swift`**

Use an in-memory `MockNotificationCenterClient` actor/spy to test:
1. `schedulesRepeating4HourTriggerForActiveTask`: active task updated at `now` schedules `task-nag-<UUID>` with `timeInterval == 14_400`, `repeats == true`, `categoryIdentifier == "TASK_NAG"`.
2. `cancelsTriggerForDoneTask`: `.done` task triggers `removePending` and schedules nothing.
3. `singleOverdueTaskOnWakeSendsIndividualNotificationAndShiftsCycle`: 1 task with `lastUpdatedAt` 5 hours ago sends 1 immediate individual notification (`timeInterval == 1`, `repeats == false`, `notifiedTaskIDs == [task.id]`, `sentSummary == false`) AND schedules next repeating `task-nag-<UUID>` for `14_400`s (`now + 4h`).
4. `multipleOverdueTasksOnWakeSendOneGroupedSummary`: 3 overdue tasks send 1 grouped summary (`identifier == "task-nag-summary"`, `sentSummary == true`, `notifiedTaskIDs` contains all 3 IDs) and reschedule repeating triggers for all 3 at `14_400`s.
5. `rapidConsecutiveReconcilesDoNotDuplicate` *(Review Focus #1)*: after wake catch-up sets `lastNotifiedAt = now`, running `reconcile(tasks: updatedTasks, now: now.addingTimeInterval(60))` returns `notifiedTaskIDs == []` and `sentSummary == false`.
6. `capsPendingRequestsAt64PrioritizingEarliestNextDue` *(Review Focus #3)*: given 70 active tasks with staggered `lastUpdatedAt`, only the 64 earliest-due tasks are scheduled and any stale pending IDs outside those 64 are removed.

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift test --filter NotificationSchedulerTests`
Expected: FAIL.

- [ ] **Step 3: Implement `Sources/TaskRadarCore/NotificationScheduling.swift`**

Implement `NotificationScheduler` with identifiers `"task-nag-\(id.uuidString)"` and `"task-nag-summary"`.
Algorithm for `reconcile(tasks:now:)`:
1. Partition tasks: active (`status.isActive`) vs done (`!status.isActive`).
2. Identify tasks where `task.isCatchUpDue(at: now)` (`now - max(lastUpdatedAt, lastNotifiedAt ?? .distantPast) >= nagIntervalSeconds`).
3. If `catchUpTasks.count == 1`, emit 1 immediate individual request (`identifier: "task-nag-now-\(task.id.uuidString)"`, `timeInterval: 1`, `repeats: false`, `categoryIdentifier: "TASK_NAG"`). If `catchUpTasks.count >= 2`, emit 1 summary request (`identifier: "task-nag-summary"`, `timeInterval: 1`, `repeats: false`, `categoryIdentifier: "TASK_SUMMARY"`).
4. Compute desired future repeating schedule across all active tasks sorted by effective `nextDueDate(for: task, now: now, wasNotifiedNow: catchUpIDs.contains(task.id))` ascending, keeping top `maxPendingSlots` (64). Each gets `timeInterval = max(1, nextDue.timeIntervalSince(now))` when `nextDue != now + 14_400`? Note: if `nextDue < now + 14_400` (e.g. task has 1h left before its 4h mark), `UNTimeIntervalNotificationTrigger` with `repeats: true` repeats at the SAME `timeInterval` (`14_400` if `repeats: true`!). So for tasks whose `remaining` `< 14_400`, either schedule a one-shot `task-nag-\(id)` for `remaining` (and let the 60s reconciler + wake handler catch & schedule `14_400` repeating once it fires), OR when `remaining == 14_400` (newly created/updated/notified), schedule `timeInterval: 14_400, repeats: true`. Document this clearly in `NotificationScheduler`: if `remaining >= nagIntervalSeconds - 1` (`14_400`), use `repeats: true, timeInterval: 14_400`; if `remaining < nagIntervalSeconds - 1`, use `repeats: false, timeInterval: max(1, remaining)` so the first nag fires at the exact 4h mark, and once it fires, the reconciler re-arms `14_400, repeats: true`! (Make sure Test 1 & Test 3 assert this exact behavior accurately!)
5. Cancel any existing `task-nag-*` pending identifiers not in the desired top-64 set.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift test --filter NotificationSchedulerTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git add Sources/TaskRadarCore/NotificationScheduling.swift Tests/TaskRadarCoreTests/NotificationSchedulerTests.swift && git commit -m "feat: implement 4-hour recurring NotificationScheduler with wake summary and 64-slot cap"
```

---

### Task 4: Observable Store & PM Workflows (`TaskStore`)

**Files:**
- Create: `Sources/TaskRadarCore/TaskStore.swift`
- Test: `Tests/TaskRadarCoreTests/TaskStoreTests.swift`

**Interfaces:**
- Consumes: `TaskItem`, `TaskStatus`, `TaskFilter`, `TaskPersisting`, `NotificationScheduler`
- Produces:
  - `@Observable @MainActor public final class TaskStore`
  - Properties: `tasks: [TaskItem]`, `selectedFilter: TaskFilter`, `selectedAssignee: String?`, `searchQuery: String`, `selectedTaskID: UUID?`, `loadErrorMessage: String?`, `now: Date`
  - Computed: `overdueCount: Int`, `distinctAssignees: [String]`, `filteredTasks: [TaskItem]`
  - Methods:
    - `init(persistence: TaskPersisting, scheduler: NotificationScheduler, clock: @escaping @Sendable () -> Date = { Date() })`
    - `func loadAndReconcile() async`
    - `@discardableResult func addTask(title: String, assignee: String = "", project: String = "", status: TaskStatus = .new) async -> TaskItem?`
    - `func updateStatus(taskID: UUID, status: TaskStatus, note: String? = nil) async`
    - `func recordPing(taskID: UUID, note: String = "") async`
    - `func updateDetails(taskID: UUID, title: String, assignee: String, project: String) async`
    - `func deleteTask(taskID: UUID) async`
    - `func reconcileNow() async`
    - `func startReconcileTimer()` / `func stopReconcileTimer()`

- [ ] **Step 1: Write failing tests in `Tests/TaskRadarCoreTests/TaskStoreTests.swift`**

Using an in-memory `TaskPersisting` stub + `MockNotificationCenterClient` and injectable mutable clock:
1. `rejectsBlankTitleAndTrimsInputs` *(Review Focus #5)*: `addTask(title: "   \n")` returns `nil` and leaves `tasks` empty; valid title `"  ЮНУ API  "` trims cleanly.
2. `recordPingWithEmptyNoteDefaultsSummaryAndResets4hTimer` *(Review Focus #5)*: advances clock by 5h (`isOverdue == true`), calls `recordPing(taskID: id, note: "   ")`, asserts `lastUpdatedAt == now`, `lastNotifiedAt == nil`, `isOverdue == false`, and last update entry summary is `"Пнул ответственного"`.
3. `reopeningDoneTaskResetsTimerAndResumesNotifications` *(Review Focus #4)*: marks task `.done` (`completedAt != nil`), advances clock 6h, sets status back to `.waiting`, asserts `completedAt == nil`, `lastUpdatedAt == now`, `lastNotifiedAt == nil`, and pending trigger is scheduled again.
4. `filteringAndUrgencySorting`: verifies `.overdue` filter includes only active tasks with silence `>= 4h`, sorted longest-silent first; `active` sorts overdue first then soonest-to-overdue; assignee and search filters narrow results.
5. `corruptPersistenceSurfacesLoadErrorWithoutOverwriting`: store preserves `loadErrorMessage != nil` when `persistence.load()` throws.

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift test --filter TaskStoreTests`
Expected: FAIL.

- [ ] **Step 3: Implement `Sources/TaskRadarCore/TaskStore.swift`**

Implement `TaskStore` coordinating mutations, atomic persistence saves, `scheduler.reconcile` / `scheduler.reschedule` / `scheduler.cancel`, `distinctAssignees`, filtering, urgency sorting, and a 60-second Swift concurrency tick task (`Task.sleep(for: .seconds(60))`) that updates `now` and runs `reconcileNow()`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift test`
Expected: All `TaskRadarCoreTests` PASS.

- [ ] **Step 5: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git add Sources/TaskRadarCore/TaskStore.swift Tests/TaskRadarCoreTests/TaskStoreTests.swift && git commit -m "feat: add TaskStore for PM workflows, filtering, sorting, and 60s reconciler"
```

---

### Task 5: macOS System Adapters (Notifications, Global Hotkey, App Lifecycle)

**Files:**
- Create: `Sources/TaskRadar/SystemNotificationClient.swift`
- Create: `Sources/TaskRadar/GlobalHotKeyManager.swift`
- Create: `Sources/TaskRadar/AppDelegate.swift`

**Interfaces:**
- Consumes: `NotificationCenterClient`, `ScheduledNotificationRequest`, `TaskStore`, `TaskFilter` from `TaskRadarCore`
- Produces:
  - `SystemNotificationClient: NSObject, NotificationCenterClient, UNUserNotificationCenterDelegate` (`registerCategoriesAndRequestAuth()`, `onPingAction: (@MainActor (UUID) -> Void)?`, `onDoneAction: (@MainActor (UUID) -> Void)?`, `onOpenOverdue: (@MainActor () -> Void)?`)
  - `GlobalHotKeyManager` (`registerDefaultHotKey()`, `setEnabled(_ enabled: Bool)`, `onHotKeyPressed: (@MainActor () -> Void)?`)
  - `AppDelegate: NSObject, NSApplicationDelegate` (`applicationShouldTerminateAfterLastWindowClosed(_:) -> Bool` returns `false`; `showMainWindow()`, `setQuickCaptureBuilder(_ builder: @escaping @MainActor () -> AnyView)`, `toggleQuickCapture()`)

- [ ] **Step 1: Implement `SystemNotificationClient.swift`**

Register `TASK_NAG` category with actions `PING_NOW` (`"Пнул (сбросить 4ч)"`) and `MARK_DONE` (`"Выполнено"`), and `TASK_SUMMARY` category. Implement `UNUserNotificationCenterDelegate` (`willPresent` returning `[.banner, .sound, .list]` so notifications still appear if app is foreground, and `didReceive` dispatching `PING_NOW`, `MARK_DONE`, or default click to open the window on `.overdue`). Guard `UNUserNotificationCenter.current()` cleanly if launched outside a `.app` bundle during dev CLI runs so it never crashes.

- [ ] **Step 2: Implement `GlobalHotKeyManager.swift`**

Use `Carbon.HIToolbox` (`RegisterEventHotKey` for `kVK_Space` + `optionKey` = `⌥Space`) with `InstallEventHandler` dispatching to `@MainActor` callback, plus `NSWorkspace.shared.notificationCenter` observer for `NSWorkspace.didWakeNotification` to notify `TaskStore.reconcileNow()`.

- [ ] **Step 3: Implement `AppDelegate.swift`**

Keep app running in Menu Bar when main window closes (`applicationShouldTerminateAfterLastWindowClosed` returns `false`), handle Dock click (`applicationShouldHandleReopen`) to bring back the main window, and manage a borderless/titled floating `NSPanel` (`level = .floating`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`) hosting SwiftUI `QuickCapturePanelView`.

- [ ] **Step 4: Build check**

Run: `cd /Users/serg_goat/Documents/TaskRadar && swift build`
Expected: Compiles with 0 errors (once Task 6 wires `TaskRadarApp.swift` or with a minimal temporary placeholder if checked before Task 6; if building together with Task 6, commit Task 5 + 6 cleanly or verify compilation right after `TaskRadarApp.swift`).

- [ ] **Step 5: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git add Sources/TaskRadar/SystemNotificationClient.swift Sources/TaskRadar/GlobalHotKeyManager.swift Sources/TaskRadar/AppDelegate.swift && git commit -m "feat: add macOS UNUserNotificationCenter, Carbon hotkey, and window lifecycle adapters"
```

---

### Task 6: Native SwiftUI Workspace, Menu Bar, Quick Capture & `.app` Packaging

**Files:**
- Create: `Sources/TaskRadar/Views/TaskRowView.swift`
- Create: `Sources/TaskRadar/Views/MainWindowView.swift`
- Create: `Sources/TaskRadar/Views/MenuBarPopoverView.swift`
- Create: `Sources/TaskRadar/Views/QuickCapturePanelView.swift`
- Create: `Sources/TaskRadar/Views/SettingsView.swift`
- Create: `Sources/TaskRadar/TaskRadarApp.swift`
- Create: `scripts/build_app.sh`

**Interfaces:**
- Consumes: `TaskStore`, `TaskItem`, `TaskStatus`, `TaskFilter`, `SystemNotificationClient`, `GlobalHotKeyManager`, `AppDelegate`

- [ ] **Step 1: Implement `TaskRowView.swift` and `MainWindowView.swift`**

Build native macOS `NavigationSplitView` workspace:
- Left sidebar: smart filters (`Пора пнуть` with red badge count, `Все активные`, `Ждём ответа`, `Зависла`, `Выполнено`) + dynamic `Ответственные` list (e.g., `ЮНУ`).
- Middle list: searchable (`⌘F`), sorted by urgency; `TaskRowView` shows status indicator dot (red if overdue `>= 4h`, amber if `< 1h` to 4h, blue/green otherwise), title, assignee pill, inline status `Picker`, live elapsed timer (`"Молчит 4ч 15м"` / `"До пинга 1ч 20м"`), latest update line, and one-click `Пнул` + `✓` buttons; top toolbar has `+ Новая задача` (`⌘N`).
- Right detail inspector: editable title, assignee (with quick chips of recent assignees), project, status picker, quick ping/update composer (`⌘Enter` submits & resets 4h timer), full timestamped history timeline, and Delete button.
- Show an explicit non-destructive banner if `store.loadErrorMessage != nil`.

- [ ] **Step 2: Implement `MenuBarPopoverView.swift`, `QuickCapturePanelView.swift`, `SettingsView.swift`, and `TaskRadarApp.swift`**

- `MenuBarExtra` label displays `bolt.badge.clock` (or `exclamationmark.circle.fill`) + overdue badge count when `store.overdueCount > 0`.
- `MenuBarPopoverView` (width ~340pt): quick-add form (`Задача` + `Кого пинать` + Enter), top 5 tasks needing a poke with `Пнул` / `✓`, plus `Открыть окно`, `Настройки`, `Выйти`.
- `QuickCapturePanelView`: focused title field, optional assignee + project + initial status, `Enter` saves & dismisses panel, `Esc` dismisses.
- `SettingsView`: toggle global hotkey `⌥Space`, notification permission status + button to open System Settings if denied, `"Отправить тестовое уведомление"` button for instant verification, and `"Хранилище"` path display (`~/Library/Application Support/TaskRadar/tasks.json`).

- [ ] **Step 3: Write `scripts/build_app.sh`**

Script performs:
1. `swift build -c release`
2. Generates `TaskRadar.icns` using an inline Swift CoreGraphics script + `iconutil -c icns`
3. Assembles `build/TaskRadar.app/Contents/{MacOS,Resources}` and copies binary + `Info.plist` (`CFBundleIdentifier = com.local.TaskRadar`, `CFBundleName = TaskRadar`, `LSMinimumSystemVersion = 14.0`, `CFBundleIconFile = TaskRadar`)
4. Signs ad-hoc: `codesign --force --deep --sign - build/TaskRadar.app`
5. Installs to `~/Applications/TaskRadar.app` and verifies signature (`codesign --verify --deep --strict ~/Applications/TaskRadar.app`).

- [ ] **Step 4: Run full test suite and build `.app` bundle**

Run:
```bash
cd /Users/serg_goat/Documents/TaskRadar && swift test && bash scripts/build_app.sh
```
Expected: All `swift test` cases PASS, `~/Applications/TaskRadar.app` created and passes `codesign --verify`.

- [ ] **Step 5: Smoke-test launching the `.app` bundle**

Run:
```bash
open ~/Applications/TaskRadar.app && sleep 2 && pgrep -fl TaskRadar
```
Expected: Process `TaskRadar` is running from `~/Applications/TaskRadar.app/Contents/MacOS/TaskRadar` without crash.

- [ ] **Step 6: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git add Sources/TaskRadar/ scripts/build_app.sh && git commit -m "feat: implement SwiftUI workspace, Menu Bar popover, Quick Capture HUD, and .app packaging"
```

---

## Self-Review Checklist (Author Notes)
- **Spec coverage:** Every spec requirement (hybrid Main Window + Menu Bar + `⌥Space` Quick Capture, 5 statuses, 24/7 4h repeating notifications, 1 vs 2+ wake summary, `lastNotifiedAt` re-alignment, 64-slot cap, interactive banner actions, atomic JSON persistence, ad-hoc `.app` without Xcode) maps directly to Tasks 1–6.
- **Type consistency:** `TaskItem`, `TaskStatus`, `TaskFilter`, `TaskFileStore`, `NotificationScheduler`, `TaskStore`, `SystemNotificationClient`, `GlobalHotKeyManager`, `AppDelegate` match across all Interfaces blocks.
- **Review Focus coverage:** All 5 failure modes are explicitly pinned by named tests in Tasks 2, 3, and 4.
