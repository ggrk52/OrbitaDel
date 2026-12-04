import SwiftUI
import TaskRadarCore

struct TaskRowView: View {
    let row: VisibleTaskRow
    let now: Date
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
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 1)
            } else if row.depth > 0 {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(width: 18, height: 20)
                    .padding(.top, 1)
            }

            PingProgressRing(task: task, now: now, size: 17)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(task.title)
                        .font(.headline)
                        .lineLimit(2)
                        .strikethrough(task.status == .done, color: .secondary)
                        .foregroundStyle(task.status == .done ? .secondary : .primary)

                    Spacer(minLength: 4)

                    Text(timerText)
                        .font(.caption.monospacedDigit())
                        .fontWeight(isOverdue ? .semibold : .regular)
                        .foregroundStyle(isOverdue ? RadarPalette.urgentRed : .secondary)
                }

                HStack(spacing: 6) {
                    if !task.assignee.isEmpty {
                        AssigneeAvatarPill(name: task.assignee, compact: true)
                    }

                    if !task.project.isEmpty {
                        Text(task.project)
                            .font(.caption2)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 5))
                            .foregroundStyle(.secondary)
                    }

                    Menu {
                        ForEach(TaskStatus.allCases) { status in
                            Button(status.displayName) {
                                onSelectStatus(status)
                            }
                        }
                    } label: {
                        let statusColor = RadarPalette.statusColor(for: task.status)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 5, height: 5)
                            Text(task.status.displayName)
                                .font(.caption2.weight(.medium))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(statusColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(statusColor)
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
                                .background(RadarPalette.activeBlue.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                                .foregroundStyle(RadarPalette.activeBlue)
                        }
                        .buttonStyle(TactileButtonStyle())

                        Button {
                            onMarkDone()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 5))
                                .foregroundStyle(.secondary)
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
                    .foregroundStyle(.secondary)
                }

                if let lastUpdate = task.updates.last {
                    Text(lastUpdate.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.leading, CGFloat(row.depth) * 18)
        .padding(.vertical, 5)
    }
}
