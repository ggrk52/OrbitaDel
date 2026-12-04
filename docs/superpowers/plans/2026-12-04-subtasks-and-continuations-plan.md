# Subtasks and Task Continuations Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add hierarchical subtasks (`parentTaskID`) and sequential continuation chains (`previousTaskID`) to `TaskRadar`, preserving independent 4-hour notifications per task, cycle safety, backward compatibility with existing `tasks.json`, and a parent-completion dialog.

**Architecture:** Extend `TaskItem` with optional `parentTaskID` and `previousTaskID` fields so the flat `tasks` array remains the single source of truth for `NotificationScheduler` and `TaskFileStore`. Add relationship queries, cycle guards, relinking-on-delete, cascade completion, and visible tree-row flattening to `TaskStore`, then wire tree indentation, badges, and inspector relation actions in `TaskRowView` and `MainWindowView`.

**Tech Stack:** Swift 6.4 (`SwiftPM`), `TaskRadarCore` (`Foundation`, `Observation`), `TaskRadar` (`SwiftUI`, `AppKit`), Swift Testing (`Testing.framework`), `scripts/build_app.sh`.

**Spec:** `docs/superpowers/specs/2026-12-04-subtasks-and-continuations-design.md`

## Global Constraints

- Target platform: macOS Apple Silicon (`arm64`), built with `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` and tested with `swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib`.
- Backward compatibility: existing `tasks.json` entries lacking `parentTaskID` and `previousTaskID` must decode with both set to `nil`.
- Every subtask and continuation task is a full `TaskItem` with its own 4-hour 24/7 notification schedule.
- Notification banner `Выполнено` action closes only the targeted task without UI prompts; in-app completion on a parent with open subtasks prompts «Закрыть только эту» / «Закрыть вместе с подзадачами (N)» / «Отмена».

## Review Focus

- **Legacy `tasks.json` missing relation fields:** `TaskFileStore.load()` decodes pre-feature JSON payloads cleanly with `parentTaskID == nil` and `previousTaskID == nil` (pinned in Task 1).
- **Multi-hop cycles (`A -> B -> C -> A`):** `setParent` and `linkContinuation` reject both self-links and multi-hop cycles (pinned in Task 2).
- **Deleting a parent or middle chain node:** `deleteTask` reparents direct children to `deleted.parentTaskID` and relinks continuations to `deleted.previousTaskID` with zero dangling UUIDs (pinned in Task 2).
- **Cascade-closing parent subtasks:** `updateStatus(..., status: .done, includeSubtasks: true)` closes nested descendants and cancels their pending notifications without closing `previousTaskID` continuations (pinned in Task 2).
- **Filtered subtask whose parent is excluded:** `visibleTreeRows(collapsedParentIDs:)` emits an overdue subtask at top level with `parentTitle` when its parent is outside the active filter (pinned in Task 2).

---

### Task 1: Backward-Compatible `TaskItem` Relation Fields

**Files:**
- Modify: `Sources/TaskRadarCore/Models.swift`
- Modify: `Tests/TaskRadarCoreTests/TaskFileStoreTests.swift`

**Interfaces:**
- Produces on `TaskItem`:
  - `public var parentTaskID: UUID?`
  - `public var previousTaskID: UUID?`
  - Updated `init(..., parentTaskID: UUID? = nil, previousTaskID: UUID? = nil)`
- Produces in `Models.swift`:
  - `public struct VisibleTaskRow: Identifiable, Equatable, Sendable` (`id: UUID`, `task: TaskItem`, `depth: Int`, `parentTitle: String?`, `subtaskCount: Int`, `openSubtaskCount: Int`, `hasVisibleChildren: Bool`, `previousTitle: String?`, `continuationCount: Int`)

- [ ] **Step 1: Write failing legacy JSON decode & relation round-trip test in `Tests/TaskRadarCoreTests/TaskFileStoreTests.swift`**

Write `legacyJSONWithoutRelationFieldsDecodesWithNilLinks()` decoding a JSON string from v1 (without `parentTaskID` / `previousTaskID`) and verifying both decode as `nil`, plus `roundTripPreservesParentAndPreviousTaskIDs()`.

- [ ] **Step 2: Run test to verify it fails**

Run: `cd /Users/serg_goat/Documents/TaskRadar && SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib --filter TaskFileStoreTests`
Expected: FAIL (missing `parentTaskID` / `previousTaskID` members).

- [ ] **Step 3: Add `parentTaskID`, `previousTaskID`, and `VisibleTaskRow` to `Sources/TaskRadarCore/Models.swift`**

Add both optional properties with `nil` defaults to `TaskItem` and add `VisibleTaskRow` struct.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd /Users/serg_goat/Documents/TaskRadar && SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib --filter TaskFileStoreTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git add Sources/TaskRadarCore/Models.swift Tests/TaskRadarCoreTests/TaskFileStoreTests.swift && git commit -m "feat: add parentTaskID and previousTaskID to TaskItem"
```

---

### Task 2: `TaskStore` Subtasks, Continuations, Cycle Safety & Tree Flattening

**Files:**
- Modify: `Sources/TaskRadarCore/TaskStore.swift`
- Modify: `Tests/TaskRadarCoreTests/TaskStoreTests.swift`

**Interfaces:**
- Consumes: `TaskItem` (`parentTaskID`, `previousTaskID`), `VisibleTaskRow`
- Produces on `TaskStore`:
  - `func subtasks(of parentID: UUID) -> [TaskItem]`
  - `func openSubtaskCount(of parentID: UUID) -> Int`
  - `func continuations(of taskID: UUID) -> [TaskItem]`
  - `func parentTask(of task: TaskItem) -> TaskItem?`
  - `func previousTask(of task: TaskItem) -> TaskItem?`
  - `func canSetParent(_ parentID: UUID?, for taskID: UUID) -> Bool`
  - `func canLinkContinuation(_ continuationID: UUID, after previousID: UUID) -> Bool`
  - `@discardableResult func addTask(title: String, assignee: String = "", project: String = "", status: TaskStatus = .new, parentTaskID: UUID? = nil, previousTaskID: UUID? = nil) async -> TaskItem?`
  - `@discardableResult func createSubtask(parentID: UUID, title: String, assignee: String = "", status: TaskStatus = .waiting) async -> TaskItem?`
  - `@discardableResult func createContinuation(from previousID: UUID, title: String, assignee: String = "", status: TaskStatus = .waiting) async -> TaskItem?`
  - `@discardableResult func setParent(_ parentID: UUID?, for taskID: UUID) async -> Bool`
  - `@discardableResult func linkContinuation(_ continuationID: UUID, after previousID: UUID?) async -> Bool`
  - `func updateStatus(taskID: UUID, status: TaskStatus, note: String? = nil, includeSubtasks: Bool = false) async`
  - `func visibleTreeRows(collapsedParentIDs: Set<UUID>) -> [VisibleTaskRow]`

- [ ] **Step 1: Write failing tests in `Tests/TaskRadarCoreTests/TaskStoreTests.swift`**

Add tests covering:
1. `createSubtaskAndContinuationScheduleIndependent4HourTimers`: creating a subtask and a continuation attaches `parentTaskID` / `previousTaskID` and schedules both in `NotificationScheduler`.
2. `rejectsSelfAndMultiHopCyclesForParentAndContinuation` *(Review Focus #2)*: `A -> B -> C` forbids `setParent(C, for: A)` and `linkContinuation(A, after: C)` and self-links.
3. `deletingMiddleTaskRelinksSubtasksAndContinuations` *(Review Focus #3)*: deleting `B` in `A -> B -> C` (both parent tree and continuation chain) reparents `C` to `A` and relinks continuation `C.previousTaskID = A.id` with zero dangling IDs.
4. `cascadeClosingParentClosesDescendantsNotContinuations` *(Review Focus #4)*: `updateStatus(taskID: parent.id, status: .done, includeSubtasks: true)` marks child and grandchild `.done`, cancels their notifications, and leaves a continuation linked via `previousTaskID` active.
5. `visibleTreeRowsIndentsWhenParentVisibleAndShowsParentBadgeWhenParentFilteredOut` *(Review Focus #5)*: in `.active`, subtask appears directly under parent at `depth == 1` (and hides when parent is in `collapsedParentIDs`); in `.overdue` when parent is fresh and subtask is overdue, subtask appears at `depth == 0` with `parentTitle == parent.title`.

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd /Users/serg_goat/Documents/TaskRadar && SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib --filter TaskStoreTests`
Expected: FAIL.

- [ ] **Step 3: Implement relation workflows and `visibleTreeRows` in `Sources/TaskRadarCore/TaskStore.swift`**

Implement cycle checks, `createSubtask`, `createContinuation`, `setParent`, `linkContinuation`, relinking in `deleteTask`, `includeSubtasks` handling in `updateStatus` (updating all affected tasks and passing all modified IDs to `syncPendingSchedules`), and `visibleTreeRows(collapsedParentIDs:)`.

- [ ] **Step 4: Run full test suite to verify it passes**

Run: `cd /Users/serg_goat/Documents/TaskRadar && SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib`
Expected: All `TaskRadarCoreTests` PASS.

- [ ] **Step 5: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git add Sources/TaskRadarCore/TaskStore.swift Tests/TaskRadarCoreTests/TaskStoreTests.swift && git commit -m "feat: add subtasks, continuations, cycle guards, cascade close, and tree rows"
```

---

### Task 3: SwiftUI Tree View, Relation Badges, Inspector Actions & `.app` Rebuild

**Files:**
- Modify: `Sources/TaskRadar/Views/TaskRowView.swift`
- Modify: `Sources/TaskRadar/Views/MainWindowView.swift`

**Interfaces:**
- Consumes: `VisibleTaskRow`, `TaskStore` relation methods (`createSubtask`, `createContinuation`, `linkContinuation`, `setParent`, `updateStatus(..., includeSubtasks:)`, `visibleTreeRows`)

- [ ] **Step 1: Update `TaskRowView.swift` to render `VisibleTaskRow` tree indent, collapse chevron, and relation badges**

Support:
- Leading indent `CGFloat(row.depth) * 18`
- Collapse/expand chevron button when `row.hasVisibleChildren`
- Compact pills when relevant: `Подзадача: <parentTitle>` (when `depth == 0 && parentTitle != nil`), `Подзадачи: <open>/<total>`, `← <previousTitle>` / `Продолжение (<count>)`

- [ ] **Step 2: Update `MainWindowView.swift` list & `TaskDetailInspectorView`**

- Render `store.visibleTreeRows(collapsedParentIDs: collapsedParentIDs)` in the middle list.
- Intercept marking a task `.done` when `store.openSubtaskCount(of: task.id) > 0` (both from row `✓` / status menu and inspector): show confirmation dialog with:
  - `"Закрыть только эту задачу"`
  - `"Закрыть вместе с подзадачами (\(openCount))"`
  - `"Отмена"`
- In `TaskDetailInspectorView`, add a `"Связи и подзадачи"` section:
  - Quick buttons: `+ Подзадача` (inline title + assignee composer), `+ Продолжение` (inline title + assignee composer, pre-filling `task.project`), and `Привязать существующую` menu/picker (to link another active task as subtask or continuation).
  - Clickable links to `Родитель`, `Подзадачи` (with status + ping time + `+` / unlink `×`), `Предыдущая`, and `Продолжения` (selecting any link sets `store.selectedTaskID` and ensures visibility if needed).

- [ ] **Step 3: Run full test suite, rebuild `.app`, and smoke-test launch**

Run:
```bash
cd /Users/serg_goat/Documents/TaskRadar && SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib && bash scripts/build_app.sh && pkill -x TaskRadar || true; sleep 1; open ~/Applications/TaskRadar.app && sleep 2 && pgrep -fl TaskRadar
```
Expected: All tests PASS, `.app` builds and passes `codesign --verify`, and `TaskRadar` runs cleanly.

- [ ] **Step 4: Commit**

```bash
cd /Users/serg_goat/Documents/TaskRadar && git add Sources/TaskRadar/Views/TaskRowView.swift Sources/TaskRadar/Views/MainWindowView.swift && git commit -m "feat: add subtasks tree UI, continuation links, and parent completion prompt"
```
