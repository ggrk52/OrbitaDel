# TaskRadar UI/UX Overhaul Implementation Plan

**Goal:** Upgrade TaskRadar's UI/UX into a crisp, fast, dual-mode PM workspace (`Радар` list + 4-column `Доска` Kanban with drag-and-drop, `⌘K` command palette, 4h progress rings, pulse bar, visual stage chain, and theme switcher).

**Tech Stack:** Swift 6.4, SwiftUI, AppKit, `TaskRadarCore`, `Swift Testing`.

**Spec:** `docs/superpowers/specs/2026-12-05-ui-ux-overhaul-design.md`

### Task 1: Store Pulse Metrics & Status-Column Helpers
- Add `activeCount: Int`, `soonestRemainingSeconds: TimeInterval?`, and `tasks(for status: TaskStatus) -> [TaskItem]` (respecting assignee & search filters) to `TaskStore` with TDD unit tests in `TaskStoreTests.swift`.

### Task 2: Design System Tokens & Reusable Micro-Components
- Create `Sources/TaskRadar/Views/RadarTheme.swift` (`AppAppearanceMode`, adaptive graphite/light surface palette, `TactileButtonStyle` respecting `accessibilityReduceMotion`).
- Create `Sources/TaskRadar/Views/RadarComponents.swift` (`PingProgressRing`, `AssigneeAvatarPill`, `PulseHeaderBar`).

### Task 3: Kanban Board & `⌘K` Command Palette
- Create `Sources/TaskRadar/Views/KanbanBoardView.swift` (4 active columns, drag-and-drop via `UUID` string transfer, urgent stripe, ring, ping/done actions, parent-subtask prompt integration).
- Create `Sources/TaskRadar/Views/CommandPaletteView.swift` (`⌘K` overlay with live search, arrow navigation, Enter execution, quick commands, assignee jumps, and task jumps).

### Task 4: Workspace, Menu Bar, Quick Capture & Settings Polish + `.app` Rebuild
- Update `TaskRowView.swift`, `MainWindowView.swift`, `MenuBarPopoverView.swift`, `QuickCapturePanelView.swift`, `SettingsView.swift`, and `TaskRadarApp.swift`.
- Run `swift test`, `scripts/build_app.sh`, relaunch `~/Applications/TaskRadar.app`, and run whole-branch code review.
