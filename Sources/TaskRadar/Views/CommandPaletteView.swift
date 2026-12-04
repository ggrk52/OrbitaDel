import SwiftUI
import TaskRadarCore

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
    @FocusState private var searchFocused: Bool

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    private var items: [CommandItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var list: [CommandItem] = []

        if let selectedID = store.selectedTaskID,
           let selected = store.tasks.first(where: { $0.id == selectedID }),
           selected.status.isActive {
            list.append(CommandItem(
                id: "cmd-ping-selected",
                icon: "bell.and.waves.left.and.right",
                iconColor: RadarPalette.activeBlue,
                title: "Пнуть выбранную задачу",
                subtitle: selected.title,
                badge: "⌘⇧P",
                action: {
                    onPingSelected()
                    isPresented = false
                }
            ))
            list.append(CommandItem(
                id: "cmd-done-selected",
                icon: "checkmark.circle",
                iconColor: RadarPalette.doneGreen,
                title: "Закрыть выбранную задачу",
                subtitle: selected.title,
                badge: "⌘⇧D",
                action: {
                    isPresented = false
                    onDoneSelected()
                }
            ))
        }

        list.append(CommandItem(
            id: "cmd-toggle-mode",
            icon: viewMode == .radar ? "rectangle.split.3x1" : "list.bullet.indent",
            iconColor: .purple,
            title: viewMode == .radar ? "Переключить на Доску по статусам" : "Переключить на список Радар",
            subtitle: "Смена вида рабочего экрана",
            badge: "⌘\\",
            action: {
                viewMode = (viewMode == .radar) ? .board : .radar
                isPresented = false
            }
        ))

        list.append(CommandItem(
            id: "cmd-new-task",
            icon: "plus.circle.fill",
            iconColor: RadarPalette.activeBlue,
            title: "Создать новую задачу",
            subtitle: "Добавить задачу с 4-часовым пингом",
            badge: "⌘N",
            action: {
                isPresented = false
                onOpenNewTask()
            }
        ))

        list.append(CommandItem(
            id: "cmd-overdue-filter",
            icon: "flame.fill",
            iconColor: RadarPalette.urgentRed,
            title: "Показать только «Пора пнуть» (>4ч)",
            subtitle: "Сейчас просрочено: \(store.overdueCount)",
            badge: nil,
            action: {
                store.selectedFilter = .overdue
                store.selectedAssignee = nil
                isPresented = false
            }
        ))

        list.append(CommandItem(
            id: "cmd-reset-filters",
            icon: "line.3.horizontal.decrease.circle",
            iconColor: .secondary,
            title: "Сбросить фильтры и показать все активные",
            subtitle: "Всего активных: \(store.activeCount)",
            badge: nil,
            action: {
                store.selectedFilter = .active
                store.selectedAssignee = nil
                store.searchQuery = ""
                isPresented = false
            }
        ))

        for assignee in store.distinctAssignees {
            list.append(CommandItem(
                id: "assignee-\(assignee)",
                icon: "person.fill",
                iconColor: RadarPalette.activeBlue,
                title: "Фильтр по ответственному: \(assignee)",
                subtitle: "Активных задач: \(store.tasks.count { $0.status.isActive && $0.assignee == assignee })",
                badge: nil,
                action: {
                    store.selectedFilter = .active
                    store.selectedAssignee = assignee
                    isPresented = false
                }
            ))
        }

        let sortedTasks = store.tasks.sorted { lhs, rhs in
            if lhs.status.isActive != rhs.status.isActive {
                return lhs.status.isActive
            }
            return lhs.lastUpdatedAt < rhs.lastUpdatedAt
        }

        for task in sortedTasks {
            let overdue = task.isOverdue(at: store.now)
            let timerLabel: String
            if !task.status.isActive {
                timerLabel = "Выполнено"
            } else if overdue {
                timerLabel = "молчит \(formatDurationRu(task.silenceDuration(at: store.now)))"
            } else {
                timerLabel = "до пинга \(formatDurationRu(max(0, nagIntervalSeconds - task.silenceDuration(at: store.now))))"
            }

            list.append(CommandItem(
                id: "task-\(task.id.uuidString)",
                icon: task.status == .done ? "checkmark.circle.fill" : (overdue ? "exclamationmark.circle.fill" : "circle.fill"),
                iconColor: RadarPalette.urgencyColor(for: task, at: store.now),
                title: task.title,
                subtitle: [task.assignee, task.project, task.status.displayName].filter { !$0.isEmpty }.joined(separator: " · "),
                badge: timerLabel,
                action: {
                    onNavigateToTask(task)
                    isPresented = false
                }
            ))
        }

        if trimmed.isEmpty {
            return Array(list.prefix(14))
        }

        return list.filter { item in
            item.title.localizedCaseInsensitiveContains(trimmed)
                || item.subtitle.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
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
                        .font(.title3)
                        .focused($searchFocused)
                        .onSubmit {
                            executeHighlighted()
                        }

                    Text("ESC")
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider()

                let currentItems = items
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
                                                    .font(.callout.weight(.medium))
                                                    .lineLimit(1)
                                                    .foregroundStyle(.primary)

                                                if !item.subtitle.isEmpty {
                                                    Text(item.subtitle)
                                                        .font(.caption)
                                                        .lineLimit(1)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }

                                            Spacer()

                                            if let badge = item.badge {
                                                Text(badge)
                                                    .font(.caption2.monospacedDigit())
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 5))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(
                                            index == highlightedIndex ? RadarPalette.activeBlue.opacity(0.16) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 8)
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(item.id)
                                    .onHover { hovering in
                                        if hovering {
                                            highlightedIndex = index
                                        }
                                    }
                                }
                            }
                            .padding(8)
                        }
                        .frame(maxHeight: 340)
                        .onChange(of: highlightedIndex) { _, newIdx in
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
        .onKeyPress(.downArrow) {
            let count = items.count
            if count > 0 {
                highlightedIndex = (highlightedIndex + 1) % count
            }
            return .handled
        }
        .onKeyPress(.upArrow) {
            let count = items.count
            if count > 0 {
                highlightedIndex = (highlightedIndex - 1 + count) % count
            }
            return .handled
        }
        .onExitCommand {
            isPresented = false
        }
    }

    private func executeHighlighted() {
        let current = items
        guard current.indices.contains(highlightedIndex) else { return }
        current[highlightedIndex].action()
    }
}
