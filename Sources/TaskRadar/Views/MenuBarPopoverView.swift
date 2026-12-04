import SwiftUI
import TaskRadarCore

struct MenuBarPopoverView: View {
    @Bindable var store: TaskStore
    let onOpenMainWindow: () -> Void
    let onOpenQuickCapture: () -> Void
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var quickTitle = ""
    @State private var quickAssignee = ""
    @State private var pendingDonePrompt: (task: TaskItem, openCount: Int)?

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    private var topActiveTasks: [TaskItem] {
        store.tasks
            .filter { $0.status.isActive }
            .sorted { $0.lastUpdatedAt < $1.lastUpdatedAt }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("TaskRadar", systemImage: "bolt.badge.clock")
                    .font(.headline)
                Spacer()
                if store.overdueCount > 0 {
                    Text("Горит: \(store.overdueCount)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(palette.urgentBadgeFill, in: Capsule())
                        .foregroundStyle(.white)
                } else {
                    Text("Всё под контролем")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 6) {
                TextField("Быстрая задача…", text: $quickTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submitQuickTask)

                HStack(spacing: 6) {
                    TextField("Кого пинать (напр. ЮНУ)", text: $quickAssignee)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(submitQuickTask)

                    Button("Добавить") {
                        submitQuickTask()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Divider()

            if topActiveTasks.isEmpty {
                Text("Активных задач нет")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 14)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(topActiveTasks) { task in
                        let overdue = task.isOverdue(at: store.now)
                        let silence = task.silenceDuration(at: store.now)

                        HStack(alignment: .top, spacing: 9) {
                            PingProgressRing(task: task, now: store.now, size: 15)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(task.title)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(2)

                                HStack(spacing: 6) {
                                    if !task.assignee.isEmpty {
                                        AssigneeAvatarPill(name: task.assignee, compact: true)
                                    }
                                    Text(overdue ? "молчит \(formatDurationRu(silence))" : "-\(formatDurationRu(max(0, nagIntervalSeconds - silence)))")
                                        .font(.caption2.monospacedDigit())
                                        .fontWeight(overdue ? .semibold : .regular)
                                        .foregroundStyle(overdue ? palette.urgentRed : .secondary)
                                        .lineLimit(1)
                                        .layoutPriority(1)
                                }
                            }

                            Spacer(minLength: 4)

                            Button {
                                Task { await store.recordPing(taskID: task.id) }
                            } label: {
                                Text("Пнул")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(palette.activeBlue.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
                                    .foregroundStyle(palette.activeBlue)
                            }
                            .buttonStyle(TactileButtonStyle())

                            Button {
                                let openCount = store.openSubtaskCount(of: task.id)
                                if openCount > 0 {
                                    pendingDonePrompt = (task, openCount)
                                } else {
                                    Task { await store.updateStatus(taskID: task.id, status: .done) }
                                }
                            } label: {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 5))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(TactileButtonStyle())
                        }
                        .padding(7)
                        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(overdue ? palette.urgentRed.opacity(0.35) : palette.hairlineBorder, lineWidth: 1)
                        )
                    }
                }
            }

            if let prompt = pendingDonePrompt {
                VStack(alignment: .leading, spacing: 6) {
                    Text("У «\(prompt.task.title)» ещё открыто подзадач: \(prompt.openCount)")
                        .font(.caption.weight(.semibold))
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        Button("Только эту") {
                            let id = prompt.task.id
                            pendingDonePrompt = nil
                            Task { await store.updateStatus(taskID: id, status: .done, includeSubtasks: false) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button("С подзадачами (\(prompt.openCount))") {
                            let id = prompt.task.id
                            pendingDonePrompt = nil
                            Task { await store.updateStatus(taskID: id, status: .done, includeSubtasks: true) }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)

                        Spacer()

                        Button("Отмена") {
                            pendingDonePrompt = nil
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.mini)
                    }
                }
                .padding(8)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            HStack {
                Button("Открыть окно") {
                    onOpenMainWindow()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("⌥Space") {
                    onOpenQuickCapture()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Быстрый захват задачи")

                Spacer()

                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Настройки")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(.borderless)
                .help("Выйти из TaskRadar")
            }
        }
        .padding(14)
        .frame(width: 372)
        .background(palette.canvasBackground)
    }

    private func submitQuickTask() {
        let title = quickTitle
        let assignee = quickAssignee
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        quickTitle = ""
        quickAssignee = ""
        Task {
            await store.addTask(title: title, assignee: assignee, status: .waiting)
        }
    }
}
