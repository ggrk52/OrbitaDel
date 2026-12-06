import SwiftUI
import TaskRadarCore

struct KanbanBoardView: View {
    @Bindable var store: TaskStore
    let onRequestStatusChange: (TaskItem, TaskStatus) -> Void
    let onPing: (TaskItem) -> Void
    let onAddTaskInStatus: (TaskStatus) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var targetedStatus: TaskStatus?

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }
    private let boardStatuses: [TaskStatus] = [.new, .inProgress, .waiting, .blocked]

    var body: some View {
        GeometryReader { proxy in
            let available = max(0, proxy.size.width - 28 - CGFloat(boardStatuses.count - 1) * 10)
            let columnWidth = max(210, available / CGFloat(boardStatuses.count))

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(boardStatuses.enumerated()), id: \.element) { index, status in
                        columnView(for: status, width: columnWidth, index: index)
                    }
                }
                .padding(14)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .onAppear {
                guard !appeared else { return }
                appeared = true
            }
        }
        .background(palette.canvasBackground)
    }

    private func columnView(for status: TaskStatus, width: CGFloat, index: Int) -> some View {
        let columnTasks = store.tasks(for: status)
        let overdueInColumn = columnTasks.count { $0.isOverdue(at: store.now) }
        let isTargeted = targetedStatus == status
        let statusColor = palette.statusColor(for: status)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)

                Text(status.displayName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text("\(columnTasks.count)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(palette.subtleSurface, in: Capsule())
                    .foregroundStyle(.secondary)

                if overdueInColumn > 0 {
                    Text("\(overdueInColumn)")
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(palette.urgentBadgeFill, in: Capsule())
                        .foregroundStyle(.white)
                }

                Spacer(minLength: 2)

                Button {
                    onAddTaskInStatus(status)
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactileButtonStyle())
                .help("Добавить задачу в «\(status.displayName)»")
            }
            .padding(.horizontal, 4)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 8) {
                    if columnTasks.isEmpty {
                        Text("Перетащите сюда задачу")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                                    .foregroundStyle(palette.hairlineBorder)
                            )
                    } else {
                        ForEach(columnTasks) { task in
                            KanbanCardView(
                                task: task,
                                store: store,
                                isSelected: store.selectedTaskID == task.id,
                                onSelect: {
                                    store.selectedTaskID = task.id
                                },
                                onPing: {
                                    onPing(task)
                                },
                                onMarkDone: {
                                    onRequestStatusChange(task, .done)
                                }
                            )
                            .draggable(task.id.uuidString)
                            .transition(
                                reduceMotion
                                    ? .identity
                                    : .asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.95)),
                                        removal: .opacity
                                    )
                            )
                        }
                    }
                }
                .padding(.bottom, 8)
                .animation(reduceMotion ? nil : RadarMotion.uiSpring, value: columnTasks.map(\.id))
            }
        }
        .padding(10)
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            isTargeted ? statusColor.opacity(0.10) : palette.columnBackground,
            in: RoundedRectangle(cornerRadius: 12)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isTargeted ? statusColor.opacity(0.75) : palette.hairlineBorder, lineWidth: isTargeted ? 1.5 : 1)
        )
        .scaleEffect(isTargeted && !reduceMotion ? 1.015 : 1.0)
        .shadow(color: isTargeted ? statusColor.opacity(0.22) : .clear, radius: isTargeted ? 12 : 0, y: 2)
        .opacity(appeared || reduceMotion ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 12)
        .animation(
            reduceMotion ? nil : RadarMotion.uiSpring.delay(Double(index) * 0.045),
            value: appeared
        )
        .animation(reduceMotion ? nil : RadarMotion.bouncySpring, value: isTargeted)
        .dropDestination(for: String.self) { items, _ in
            guard let idString = items.first,
                  let droppedID = UUID(uuidString: idString),
                  let droppedTask = store.tasks.first(where: { $0.id == droppedID }),
                  droppedTask.status != status else {
                return false
            }
            onRequestStatusChange(droppedTask, status)
            return true
        } isTargeted: { isTargetedNow in
            targetedStatus = isTargetedNow ? status : (targetedStatus == status ? nil : targetedStatus)
        }
    }
}

private struct KanbanCardView: View {
    let task: TaskItem
    let store: TaskStore
    let isSelected: Bool
    let onSelect: () -> Void
    let onPing: () -> Void
    let onMarkDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var pingFlash = false

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }
    private var silence: TimeInterval { task.silenceDuration(at: store.now) }
    private var isOverdue: Bool { task.isOverdue(at: store.now) }
    private var urgencyColor: Color { palette.urgencyColor(for: task, at: store.now) }

    private var directSubtasks: [TaskItem] { store.subtasks(of: task.id) }
    private var continuationCount: Int { store.continuations(of: task.id).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(task.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                PingProgressRing(task: task, now: store.now, size: 16)
            }

            if task.parentTaskID != nil || !directSubtasks.isEmpty || task.previousTaskID != nil || continuationCount > 0 {
                HStack(spacing: 8) {
                    if let parent = store.parentTask(of: task) {
                        Label(parent.title, systemImage: "arrow.up.left")
                            .lineLimit(1)
                    }
                    if !directSubtasks.isEmpty {
                        let open = directSubtasks.count { $0.status.isActive }
                        Label("\(open)/\(directSubtasks.count)", systemImage: "list.bullet.indent")
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    if continuationCount > 0 {
                        Label("→ \(continuationCount)", systemImage: "arrow.right")
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            if let lastNote = task.updates.last?.summary {
                Text(lastNote)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                if !task.assignee.isEmpty {
                    AssigneeAvatarPill(name: task.assignee, compact: true)
                }

                if !task.project.isEmpty {
                    Text(task.project)
                        .font(.caption2)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.secondary)
                }

                if let dueDate = task.dueDate, task.status.isActive {
                    let dueOverdue = task.isDueOverdue(at: store.now)
                    Label(dueDate.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            dueOverdue ? palette.urgentRed.opacity(0.16) : palette.warningAmber.opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                        .foregroundStyle(dueOverdue ? palette.urgentRed : palette.warningAmber)
                }

                Spacer(minLength: 4)

                if task.isSnoozed(at: store.now), let wakeAt = task.snoozedUntil {
                    Label("до \(wakeAt.formatted(date: .omitted, time: .shortened))", systemImage: "moon.zzz")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.progressIndigo)
                        .lineLimit(1)
                        .layoutPriority(1)
                } else {
                    Text(isOverdue ? "молчит \(formatDurationRu(silence))" : "-\(formatDurationRu(task.remainingUntilNextNag(at: store.now)))")
                        .font(.caption2.monospacedDigit())
                        .fontWeight(isOverdue ? .bold : .regular)
                        .foregroundStyle(isOverdue ? palette.urgentRed : .secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }

            HStack(spacing: 6) {
                PingActionButton(
                    compact: false,
                    fullWidth: true,
                    onPing: onPing
                )

                CompleteActionButton(
                    compact: false,
                    onComplete: onMarkDone
                )
            }
        }
        .padding(10)
        .padding(.leading, 3)
        .background(
            pingFlash
                ? palette.doneGreen.opacity(0.14)
                : (isSelected ? palette.cardSelectedBackground : palette.cardBackground),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(pingFlash ? palette.doneGreen : urgencyColor)
                .frame(width: 3)
                .padding(.vertical, 7)
                .padding(.leading, 3)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    pingFlash
                        ? palette.doneGreen.opacity(0.72)
                        : (isSelected
                            ? palette.activeBlue.opacity(0.75)
                            : (isHovered
                                ? palette.activeBlue.opacity(0.45)
                                : (isOverdue ? palette.urgentRed.opacity(0.45) : palette.hairlineBorder))),
                    lineWidth: (isSelected || pingFlash) ? 1.5 : 1
                )
        )
        .scaleEffect(
            reduceMotion
                ? 1.0
                : (pingFlash ? 1.022 : (isHovered ? 1.014 : 1.0))
        )
        .offset(y: isHovered && !reduceMotion ? -1.5 : 0)
        .shadow(
            color: Color.black.opacity(isHovered ? (colorScheme == .dark ? 0.30 : 0.08) : 0),
            radius: isHovered ? 8 : 0,
            y: isHovered ? 3 : 0
        )
        .animation(reduceMotion ? nil : RadarMotion.snappyEaseOut, value: isHovered)
        .animation(reduceMotion ? nil : RadarMotion.bouncySpring, value: pingFlash)
        .onHover { hovering in
            isHovered = hovering
        }
        .onChange(of: task.lastUpdatedAt) { oldValue, newValue in
            guard newValue > oldValue else { return }
            pingFlash = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(460))
                pingFlash = false
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .contextMenu {
            if task.status.isActive {
                Button("Пнул (сбросить таймер)") { onPing() }
                Button("Отложить на 1ч") {
                    Task { await store.snoozeTask(taskID: task.id, by: 3_600) }
                }
                Button("Отложить до утра 10:00") {
                    let wake = TaskSummaryBuilder.nextMorningDate(after: store.now)
                    Task { await store.snoozeTask(taskID: task.id, until: wake, reason: "Отложено до утра 10:00") }
                }
            }
            Button("Скопировать пинг-сводку") {
                let text = TaskSummaryBuilder.buildPingSummary(tasks: [task], assignee: task.assignee, now: store.now)
                copyTextToPasteboard(text)
            }
        }
    }
}
