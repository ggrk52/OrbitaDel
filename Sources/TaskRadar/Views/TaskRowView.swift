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

    private var task: TaskItem { row.task }
    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }
    private var silence: TimeInterval { task.silenceDuration(at: now) }
    private var isOverdue: Bool { task.isOverdue(at: now) }

    private var timerText: String {
        if !task.status.isActive {
            return "Выполнено"
        }
        if isOverdue {
            return "Молчит \(formatDurationRu(silence))"
        }
        let remaining = max(0, nagIntervalSeconds - silence)
        return "До пинга \(formatDurationRu(remaining))"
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
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isSelected ? .white : .secondary)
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
                        .lineLimit(2)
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
                        Button {
                            onPing()
                        } label: {
                            Text("Пнул")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    isSelected ? Color.white.opacity(0.24) : palette.activeBlue.opacity(0.13),
                                    in: RoundedRectangle(cornerRadius: 5)
                                )
                                .foregroundStyle(isSelected ? Color.white : palette.activeBlue)
                        }
                        .buttonStyle(TactileButtonStyle())

                        Button {
                            onMarkDone()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    isSelected ? Color.white.opacity(0.20) : palette.subtleSurface,
                                    in: RoundedRectangle(cornerRadius: 5)
                                )
                                .foregroundStyle(isSelected ? .white : .secondary)
                        }
                        .buttonStyle(TactileButtonStyle())
                        .help("Отметить выполненной")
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
    }
}
