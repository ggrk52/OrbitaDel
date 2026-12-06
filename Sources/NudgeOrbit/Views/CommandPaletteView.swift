import SwiftUI
import NudgeOrbitCore

private struct CommandItem: Identifiable {
    let id: String
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    let badge: String?
    let action: () -> Void
}

struct CommandPaletteView: View {
    @Bindable var store: TaskStore
    @Binding var viewMode: WorkspaceViewMode
    @Binding var isPresented: Bool
    let onOpenNewTask: () -> Void
    let onPingSelected: () -> Void
    let onDoneSelected: () -> Void
    let onNavigateToTask: (TaskItem) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""
    @State private var highlightedIndex = 0
    @State private var lastKeyboardNavAt: Date = .distantPast
    @FocusState private var searchFocused: Bool

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    private var items: [CommandItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var actionItems: [CommandItem] = []

        if let selectedID = store.selectedTaskID,
           let selected = store.tasks.first(where: { $0.id == selectedID }),
           selected.status.isActive {
            actionItems.append(CommandItem(
                id: "cmd-ping-selected",
                icon: "bell.and.waves.left.and.right",
                iconColor: palette.activeBlue,
                title: "Пнуть выбранную задачу",
                subtitle: selected.title,
                badge: "⌘⇧P",
                action: {
                    onPingSelected()
                    isPresented = false
                }
            ))
            actionItems.append(CommandItem(
                id: "cmd-snooze-selected",
                icon: "moon.zzz",
                iconColor: palette.progressIndigo,
                title: "Отложить выбранную на 1 час",
                subtitle: selected.title,
                badge: "Snooze",
                action: {
                    let targetID = selected.id
                    isPresented = false
                    Task { await store.snoozeTask(taskID: targetID, by: 3_600) }
                }
            ))
            actionItems.append(CommandItem(
                id: "cmd-done-selected",
                icon: "checkmark.circle",
                iconColor: palette.doneGreen,
                title: "Закрыть выбранную задачу",
                subtitle: selected.title,
                badge: "⌘⇧D",
                action: {
                    isPresented = false
                    onDoneSelected()
                }
            ))
        }

        if store.overdueCount > 0 {
            actionItems.append(CommandItem(
                id: "cmd-copy-overdue-summary",
                icon: "doc.on.clipboard",
                iconColor: palette.warningAmber,
                title: "Скопировать сводку по просроченным (\(store.overdueCount))",
                subtitle: "Готовый список для Telegram / Slack",
                badge: nil,
                action: {
                    let overdue = store.tasks.filter { $0.isOverdue(at: store.now) }
                    let summary = TaskSummaryBuilder.buildPingSummary(tasks: overdue, assignee: nil, now: store.now)
                    copyTextToPasteboard(summary)
                    isPresented = false
                }
            ))
        }

        actionItems.append(CommandItem(
            id: "cmd-toggle-mode",
            icon: viewMode == .radar ? "rectangle.split.3x1" : "list.bullet.indent",
            iconColor: palette.progressIndigo,
            title: viewMode == .radar ? "Переключить на Доску по статусам" : "Переключить на список Радар",
            subtitle: "Смена вида рабочего экрана",
            badge: "⌘\\",
            action: {
                viewMode = (viewMode == .radar) ? .board : .radar
                isPresented = false
            }
        ))

        actionItems.append(CommandItem(
            id: "cmd-new-task",
            icon: "plus.circle.fill",
            iconColor: palette.activeBlue,
            title: "Создать новую задачу",
            subtitle: "Добавить задачу с 4-часовым пингом",
            badge: "⌘N",
            action: {
                isPresented = false
                onOpenNewTask()
            }
        ))

        actionItems.append(CommandItem(
            id: "cmd-overdue-filter",
            icon: "flame.fill",
            iconColor: palette.urgentRed,
            title: "Показать только «Пора пнуть» (>4ч)",
            subtitle: "Сейчас просрочено: \(store.overdueCount)",
            badge: nil,
            action: {
                store.selectedFilter = .overdue
                store.selectedAssignee = nil
                store.selectedProject = nil
                isPresented = false
            }
        ))

        actionItems.append(CommandItem(
            id: "cmd-reset-filters",
            icon: "line.3.horizontal.decrease.circle",
            iconColor: .secondary,
            title: "Сбросить фильтры и показать все активные",
            subtitle: "Всего активных: \(store.activeCount)",
            badge: nil,
            action: {
                store.selectedFilter = .active
                store.selectedAssignee = nil
                store.selectedProject = nil
                store.searchQuery = ""
                isPresented = false
            }
        ))

        let projectItems: [CommandItem] = store.distinctProjects.map { project in
            let count = store.tasks.count {
                $0.status.isActive && $0.project.localizedCaseInsensitiveCompare(project) == .orderedSame
            }
            return CommandItem(
                id: "project-\(project)",
                icon: "folder.fill",
                iconColor: palette.progressIndigo,
                title: "Фильтр по проекту: \(project)",
                subtitle: "Активных задач: \(count)",
                badge: nil,
                action: {
                    store.selectedFilter = .active
                    store.selectedProject = project
                    isPresented = false
                }
            )
        }

        let assigneeItems: [CommandItem] = store.distinctAssignees.map { assignee in
            let count = store.tasks.count {
                $0.status.isActive && $0.assignee.localizedCaseInsensitiveCompare(assignee) == .orderedSame
            }
            return CommandItem(
                id: "assignee-\(assignee)",
                icon: "person.fill",
                iconColor: palette.activeBlue,
                title: "Фильтр по ответственному: \(assignee)",
                subtitle: "Активных задач: \(count)",
                badge: nil,
                action: {
                    store.selectedFilter = .active
                    store.selectedAssignee = assignee
                    isPresented = false
                }
            )
        }

        let sortedTasks = store.tasks.sorted { lhs, rhs in
            if lhs.status.isActive != rhs.status.isActive {
                return lhs.status.isActive
            }
            if !lhs.status.isActive {
                return (lhs.completedAt ?? lhs.lastUpdatedAt) > (rhs.completedAt ?? rhs.lastUpdatedAt)
            }
            return lhs.lastUpdatedAt < rhs.lastUpdatedAt
        }

        let taskItems: [CommandItem] = sortedTasks.map { task in
            let overdue = task.isOverdue(at: store.now)
            let timerLabel: String
            if !task.status.isActive {
                timerLabel = "Выполнено"
            } else if task.isSnoozed(at: store.now), let wakeAt = task.snoozedUntil {
                timerLabel = "спит до \(wakeAt.formatted(date: .omitted, time: .shortened))"
            } else if overdue {
                timerLabel = "молчит \(formatDurationRu(task.silenceDuration(at: store.now)))"
            } else {
                timerLabel = "до пинга \(formatDurationRu(task.remainingUntilNextNag(at: store.now)))"
            }

            return CommandItem(
                id: "task-\(task.id.uuidString)",
                icon: task.status == .done ? "checkmark.circle.fill" : (overdue ? "exclamationmark.circle.fill" : "circle.fill"),
                iconColor: palette.urgencyColor(for: task, at: store.now),
                title: task.title,
                subtitle: [task.assignee, task.project, task.status.displayName].filter { !$0.isEmpty }.joined(separator: " · "),
                badge: timerLabel,
                action: {
                    onNavigateToTask(task)
                    isPresented = false
                }
            )
        }

        if trimmed.isEmpty {
            return actionItems + Array(assigneeItems.prefix(3)) + Array(projectItems.prefix(2)) + Array(taskItems.prefix(8))
        }

        return (actionItems + assigneeItems + projectItems + taskItems).filter { item in
            item.title.localizedCaseInsensitiveContains(trimmed)
                || item.subtitle.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        let currentItems = items
        let safeHighlight = min(highlightedIndex, max(0, currentItems.count - 1))

        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    isPresented = false
                }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.title3)
                        .foregroundStyle(.secondary)

                    TextField("Поиск задачи, ответственного или команды…", text: $query)
                        .textFieldStyle(.plain)
                        .font(RadarType.ui(17, weight: .medium))
                        .focused($searchFocused)
                        .onSubmit {
                            executeHighlighted(in: currentItems)
                        }
                        .onKeyPress(.downArrow) {
                            moveHighlight(delta: 1, count: currentItems.count)
                            return .handled
                        }
                        .onKeyPress(.upArrow) {
                            moveHighlight(delta: -1, count: currentItems.count)
                            return .handled
                        }
                        .onKeyPress(.escape) {
                            isPresented = false
                            return .handled
                        }

                    Text("ESC")
                        .font(RadarType.monoKeycap)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider()

                if currentItems.isEmpty {
                    VStack(spacing: 6) {
                        Text("Ничего не найдено")
                            .font(.callout.weight(.medium))
                        Text("Попробуйте другое слово или создайте новую задачу")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(currentItems.enumerated()), id: \.element.id) { index, item in
                                    Button {
                                        item.action()
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: item.icon)
                                                .font(.callout)
                                                .foregroundStyle(item.iconColor)
                                                .frame(width: 20)

                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.title)
                                                    .font(RadarType.callout)
                                                    .lineLimit(1)
                                                    .foregroundStyle(.primary)

                                                if !item.subtitle.isEmpty {
                                                    Text(item.subtitle)
                                                        .font(RadarType.caption)
                                                        .lineLimit(1)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }

                                            Spacer()

                                            if let badge = item.badge {
                                                Text(badge)
                                                    .font(RadarType.monoTimer)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 3)
                                                    .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 5))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(
                                            index == safeHighlight ? palette.activeBlue.opacity(0.16) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 8)
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(item.id)
                                    .onHover { hovering in
                                        if hovering, Date().timeIntervalSince(lastKeyboardNavAt) > 0.25 {
                                            highlightedIndex = index
                                        }
                                    }
                                }
                            }
                            .padding(8)
                        }
                        .frame(maxHeight: 340)
                        .onChange(of: safeHighlight) { _, newIdx in
                            if currentItems.indices.contains(newIdx) {
                                proxy.scrollTo(currentItems[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }

                Divider()

                HStack {
                    Text("↑↓ выбор · ↩ выполнить · Esc закрыть")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .frame(width: 580)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(palette.hairlineBorder, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 28, y: 12)
        }
        .onAppear {
            highlightedIndex = 0
            DispatchQueue.main.async {
                searchFocused = true
            }
        }
        .onChange(of: query) { _, _ in
            highlightedIndex = 0
        }
        .onChange(of: currentItems.count) { _, newCount in
            if highlightedIndex >= newCount {
                highlightedIndex = max(0, newCount - 1)
            }
        }
        .onExitCommand {
            isPresented = false
        }
    }

    private func moveHighlight(delta: Int, count: Int) {
        guard count > 0 else { return }
        lastKeyboardNavAt = Date()
        let clamped = min(highlightedIndex, count - 1)
        highlightedIndex = (clamped + delta + count) % count
    }

    private func executeHighlighted(in currentItems: [CommandItem]) {
        guard !currentItems.isEmpty else { return }
        let idx = min(highlightedIndex, currentItems.count - 1)
        currentItems[idx].action()
    }
}
