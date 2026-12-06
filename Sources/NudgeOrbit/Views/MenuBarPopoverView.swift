import SwiftUI
import NudgeOrbitCore

struct MenuBarPopoverView: View {
    @Bindable var store: TaskStore
    let onOpenMainWindow: () -> Void
    let onOpenQuickCapture: () -> Void
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var quickTitle = ""
    @State private var quickAssignee = ""
    @State private var pendingDonePrompt: (task: TaskItem, openCount: Int)?
    @State private var hoveredTaskID: UUID?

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
            HStack(spacing: 8) {
                NudgeOrbitLogoMark(size: 20, animated: false)
                Text("NudgeOrbit")
                    .font(RadarType.sectionTitle)
                Spacer()
                if store.overdueCount > 0 {
                    Text("Горит: \(store.overdueCount)")
                        .font(RadarType.monoTimerBold)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(palette.urgentBadgeFill, in: Capsule())
                        .foregroundStyle(.white)
                } else {
                    Text("Всё под контролем")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 6) {
                ExpandingTextInput(
                    placeholder: "Быстрая задача…",
                    text: $quickTitle,
                    minLines: 2,
                    maxLines: 6,
                    font: .callout,
                    onSubmit: submitQuickTask
                )

                HStack(spacing: 6) {
                    ExpandingTextInput(
                        placeholder: "Кого пинать (напр. ЮНУ)",
                        text: $quickAssignee,
                        minLines: 1,
                        maxLines: 2,
                        font: .callout,
                        onSubmit: submitQuickTask
                    )

                    Button("Добавить") {
                        submitQuickTask()
                    }
                    .buttonStyle(RadarButtonStyle(variant: .primary, size: .regular))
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
                        let snoozed = task.isSnoozed(at: store.now)
                        let silence = task.silenceDuration(at: store.now)
                        let remaining = task.remainingUntilNextNag(at: store.now)

                        HStack(alignment: .top, spacing: 9) {
                            PingProgressRing(task: task, now: store.now, size: 15)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(task.title)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(3)

                                HStack(spacing: 6) {
                                    if !task.assignee.isEmpty {
                                        AssigneeAvatarPill(name: task.assignee, compact: true)
                                    }
                                    if snoozed, let wakeAt = task.snoozedUntil {
                                        Label("до \(wakeAt.formatted(date: .omitted, time: .shortened))", systemImage: "moon.zzz")
                                            .font(.caption2)
                                            .foregroundStyle(palette.progressIndigo)
                                    } else {
                                        Text(overdue ? "молчит \(formatDurationRu(silence))" : "-\(formatDurationRu(remaining))")
                                            .font(.caption2.monospacedDigit())
                                            .fontWeight(overdue ? .semibold : .regular)
                                            .foregroundStyle(overdue ? palette.urgentRed : .secondary)
                                            .lineLimit(1)
                                            .layoutPriority(1)
                                    }
                                }
                            }

                            Spacer(minLength: 4)

                            PingActionButton(compact: true) {
                                Task { await store.recordPing(taskID: task.id) }
                            }

                            CompleteActionButton(compact: true) {
                                let openCount = store.openSubtaskCount(of: task.id)
                                if openCount > 0 {
                                    if reduceMotion {
                                        pendingDonePrompt = (task, openCount)
                                    } else {
                                        withAnimation(RadarMotion.uiSpring) {
                                            pendingDonePrompt = (task, openCount)
                                        }
                                    }
                                } else {
                                    Task { await store.updateStatus(taskID: task.id, status: .done) }
                                }
                            }
                        }
                        .padding(7)
                        .background(
                            hoveredTaskID == task.id ? palette.cardSelectedBackground : palette.cardBackground,
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(
                                    hoveredTaskID == task.id
                                        ? palette.activeBlue.opacity(0.45)
                                        : (overdue ? palette.urgentRed.opacity(0.35) : palette.hairlineBorder),
                                    lineWidth: 1
                                )
                        )
                        .scaleEffect(hoveredTaskID == task.id && !reduceMotion ? 1.012 : 1.0)
                        .animation(reduceMotion ? nil : RadarMotion.snappyEaseOut, value: hoveredTaskID)
                        .onHover { hovering in
                            hoveredTaskID = hovering ? task.id : (hoveredTaskID == task.id ? nil : hoveredTaskID)
                        }
                        .contextMenu {
                            Button("Пнул (сбросить таймер)") {
                                Task { await store.recordPing(taskID: task.id) }
                            }
                            Button("Отложить на 1ч") {
                                Task { await store.snoozeTask(taskID: task.id, by: 3_600) }
                            }
                            Button("Отложить до утра 10:00") {
                                let wake = TaskSummaryBuilder.nextMorningDate(after: store.now)
                                Task { await store.snoozeTask(taskID: task.id, until: wake, reason: "Отложено до утра 10:00") }
                            }
                            Button("Скопировать пинг-сводку") {
                                let text = TaskSummaryBuilder.buildPingSummary(tasks: [task], assignee: task.assignee, now: store.now)
                                copyTextToPasteboard(text)
                            }
                        }
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
                .animation(reduceMotion ? nil : RadarMotion.uiSpring, value: topActiveTasks.map(\.id))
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
                        .buttonStyle(RadarButtonStyle(variant: .secondary, size: .compact))

                        Button("С подзадачами (\(prompt.openCount))") {
                            let id = prompt.task.id
                            pendingDonePrompt = nil
                            Task { await store.updateStatus(taskID: id, status: .done, includeSubtasks: true) }
                        }
                        .buttonStyle(RadarButtonStyle(variant: .primary, size: .compact))

                        Spacer()

                        Button("Отмена") {
                            if reduceMotion {
                                pendingDonePrompt = nil
                            } else {
                                withAnimation(RadarMotion.uiSpring) {
                                    pendingDonePrompt = nil
                                }
                            }
                        }
                        .buttonStyle(RadarButtonStyle(variant: .secondary, size: .compact))
                    }
                }
                .padding(8)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    onOpenMainWindow()
                } label: {
                    Label("Открыть окно", systemImage: "macwindow")
                }
                .buttonStyle(RadarButtonStyle(variant: .primary, size: .regular))

                Button("⌥Space") {
                    onOpenQuickCapture()
                }
                .buttonStyle(RadarButtonStyle(variant: .secondary, size: .regular))
                .help("Быстрый захват задачи")

                Spacer()

                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(RadarButtonStyle(variant: .secondary, size: .compact))
                .help("Настройки")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(RadarButtonStyle(variant: .destructive, size: .compact))
                .help("Выйти из NudgeOrbit")
            }
        }
        .padding(14)
        .frame(width: 400)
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
