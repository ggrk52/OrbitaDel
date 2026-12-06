import SwiftUI
import TaskRadarCore

struct TaskRowView: View {
    let row: VisibleTaskRow
    let now: Date
    let isSelected: Bool
    let isCollapsed: Bool
    let onToggleCollapse: () -> Void
    let onSelectStatus: (TaskStatus) -> Void
    let onPing: () -> Void
    let onMarkDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var pingFlash = false

    private var task: TaskItem { row.task }
    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }
    private var silence: TimeInterval { task.silenceDuration(at: now) }
    private var isOverdue: Bool { task.isOverdue(at: now) }

    private var timerText: String {
        if !task.status.isActive {
            return "Выполнено"
        }
        if task.isSnoozed(at: now), let wakeAt = task.snoozedUntil {
            return "Спит до \(wakeAt.formatted(date: .omitted, time: .shortened))"
        }
        if isOverdue {
            return "Молчит \(formatDurationRu(silence))"
        }
        return "До пинга \(formatDurationRu(task.remainingUntilNextNag(at: now)))"
    }

    private var hasRelationBadges: Bool {
        (row.depth == 0 && row.parentTitle != nil)
            || row.subtaskCount > 0
            || row.previousTitle != nil
            || row.continuationCount > 0
    }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            if row.hasVisibleChildren {
                Button {
                    onToggleCollapse()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isSelected ? .white : .secondary)
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                        .animation(reduceMotion ? nil : RadarMotion.uiSpring, value: isCollapsed)
                        .frame(width: 18, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 1)
            } else if row.depth > 0 {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption2)
                    .foregroundStyle(isSelected ? Color.white.opacity(0.75) : Color.secondary.opacity(0.65))
                    .frame(width: 18, height: 20)
                    .padding(.top, 1)
            }

            PingProgressRing(task: task, now: now, size: 17, invertedOnSelection: isSelected)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(task.title)
                        .font(.headline)
                        .lineLimit(3)
                        .strikethrough(task.status == .done, color: isSelected ? .white.opacity(0.7) : .secondary)
                        .foregroundStyle(
                            isSelected ? .white : (task.status == .done ? .secondary : .primary)
                        )

                    Spacer(minLength: 4)

                    Text(timerText)
                        .font(.caption.monospacedDigit())
                        .fontWeight(isOverdue ? .semibold : .regular)
                        .foregroundStyle(
                            isSelected
                                ? (isOverdue ? Color(red: 1.0, green: 0.78, blue: 0.76) : Color.white.opacity(0.9))
                                : (isOverdue ? palette.urgentRed : .secondary)
                        )
                }

                HStack(spacing: 6) {
                    if !task.assignee.isEmpty {
                        AssigneeAvatarPill(name: task.assignee, compact: true, invertedOnSelection: isSelected)
                    }

                    if !task.project.isEmpty {
                        Text(task.project)
                            .font(.caption2)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                isSelected ? Color.white.opacity(0.18) : palette.subtleSurface,
                                in: RoundedRectangle(cornerRadius: 5)
                            )
                            .foregroundStyle(isSelected ? .white : .secondary)
                    }

                    if task.nagIntervalSecondsOverride != nil {
                        Text(formatDurationRu(task.effectiveNagInterval))
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                isSelected ? Color.white.opacity(0.18) : palette.subtleSurface,
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                            .foregroundStyle(isSelected ? .white : .secondary)
                    }

                    if let dueDate = task.dueDate, task.status.isActive {
                        let dueOverdue = task.isDueOverdue(at: now)
                        Label(dueDate.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                isSelected
                                    ? Color.white.opacity(0.20)
                                    : (dueOverdue ? palette.urgentRed.opacity(0.15) : palette.warningAmber.opacity(0.14)),
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                            .foregroundStyle(
                                isSelected
                                    ? .white
                                    : (dueOverdue ? palette.urgentRed : palette.warningAmber)
                            )
                    }

                    Menu {
                        ForEach(TaskStatus.allCases) { status in
                            Button(status.displayName) {
                                onSelectStatus(status)
                            }
                        }
                    } label: {
                        let statusColor = palette.statusColor(for: task.status)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(isSelected ? Color.white : statusColor)
                                .frame(width: 5, height: 5)
                            Text(task.status.displayName)
                                .font(.caption2.weight(.medium))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? Color.white.opacity(0.20) : statusColor.opacity(0.14),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? Color.white : statusColor)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Spacer()

                    if task.status.isActive {
                        PingActionButton(
                            compact: true,
                            invertedOnSelection: isSelected,
                            onPing: onPing
                        )

                        CompleteActionButton(
                            compact: true,
                            invertedOnSelection: isSelected,
                            onComplete: onMarkDone
                        )
                    }
                }

                if hasRelationBadges {
                    HStack(spacing: 8) {
                        if row.depth == 0, let parentTitle = row.parentTitle {
                            Label("Подзадача: \(parentTitle)", systemImage: "arrow.up.left")
                                .lineLimit(1)
                        }
                        if row.subtaskCount > 0 {
                            Label("Подзадачи: \(row.openSubtaskCount)/\(row.subtaskCount)", systemImage: "list.bullet.indent")
                                .lineLimit(1)
                                .layoutPriority(1)
                        }
                        if let previousTitle = row.previousTitle {
                            Label("После: \(previousTitle)", systemImage: "arrow.left")
                                .lineLimit(1)
                        }
                        if row.continuationCount > 0 {
                            Label("Продолжений: \(row.continuationCount)", systemImage: "arrow.right")
                                .lineLimit(1)
                                .layoutPriority(1)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : .secondary)
                }

                if let lastUpdate = task.updates.last {
                    Text(lastUpdate.summary)
                        .font(.caption)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : .secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.leading, CGFloat(row.depth) * 18)
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(
                    pingFlash && !isSelected
                        ? palette.doneGreen.opacity(0.14)
                        : (isHovered && !isSelected ? palette.subtleSurface.opacity(0.7) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    pingFlash ? palette.doneGreen.opacity(0.55) : Color.clear,
                    lineWidth: pingFlash ? 1 : 0
                )
        )
        .scaleEffect(pingFlash && !reduceMotion ? 1.008 : 1.0)
        .animation(reduceMotion ? nil : RadarMotion.snappyEaseOut, value: isHovered)
        .animation(reduceMotion ? nil : RadarMotion.uiSpring, value: pingFlash)
        .onHover { hovering in
            isHovered = hovering
        }
        .onChange(of: task.lastUpdatedAt) { oldValue, newValue in
            guard newValue > oldValue else { return }
            pingFlash = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                pingFlash = false
            }
        }
    }
}
