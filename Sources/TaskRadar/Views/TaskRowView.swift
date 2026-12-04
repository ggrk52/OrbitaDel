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

    private var task: TaskItem { row.task }

    private var silence: TimeInterval {
        task.silenceDuration(at: now)
    }

    private var isOverdue: Bool {
        task.isOverdue(at: now)
    }

    private var urgencyColor: Color {
        if !task.status.isActive { return .green }
        if isOverdue { return .red }
        if nagIntervalSeconds - silence <= 3600 { return .orange }
        return .blue
    }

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
        HStack(alignment: .top, spacing: 8) {
            if row.hasVisibleChildren {
                Button {
                    onToggleCollapse()
                } label: {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 18)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            } else if row.depth > 0 {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(width: 14, height: 18)
                    .padding(.top, 2)
            }

            Image(systemName: task.status == .done ? "checkmark.circle.fill" : (isOverdue ? "exclamationmark.circle.fill" : "circle.fill"))
                .font(.system(size: task.status == .done || isOverdue ? 14 : 9))
                .foregroundStyle(urgencyColor)
                .frame(width: 16, height: 18)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(task.title)
                        .font(.headline)
                        .lineLimit(2)
                        .strikethrough(task.status == .done, color: .secondary)
                        .foregroundStyle(task.status == .done ? .secondary : .primary)

                    Spacer(minLength: 4)

                    Text(timerText)
                        .font(.caption.monospacedDigit())
                        .fontWeight(isOverdue ? .semibold : .regular)
                        .foregroundStyle(isOverdue ? .red : .secondary)
                }

                HStack(spacing: 6) {
                    if !task.assignee.isEmpty {
                        Label(task.assignee, systemImage: "person.fill")
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }

                    if !task.project.isEmpty {
                        Text(task.project)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                    }

                    Menu {
                        ForEach(TaskStatus.allCases) { status in
                            Button(status.displayName) {
                                onSelectStatus(status)
                            }
                        }
                    } label: {
                        Text(task.status.displayName)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(statusBackground(task.status), in: Capsule())
                            .foregroundStyle(statusForeground(task.status))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Spacer()

                    if task.status.isActive {
                        Button("Пнул") {
                            onPing()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button {
                            onMarkDone()
                        } label: {
                            Image(systemName: "checkmark")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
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
                            Label("Подзадачи: \(row.openSubtaskCount)/\(row.subtaskCount) откр.", systemImage: "list.bullet.indent")
                        }
                        if let previousTitle = row.previousTitle {
                            Label("После: \(previousTitle)", systemImage: "arrow.left")
                                .lineLimit(1)
                        }
                        if row.continuationCount > 0 {
                            Label("Продолжение: \(row.continuationCount)", systemImage: "arrow.right")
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
        .padding(.vertical, 4)
    }

    private func statusBackground(_ status: TaskStatus) -> Color {
        switch status {
        case .new: return .blue.opacity(0.12)
        case .inProgress: return .indigo.opacity(0.12)
        case .waiting: return .orange.opacity(0.14)
        case .blocked: return .red.opacity(0.14)
        case .done: return .green.opacity(0.14)
        }
    }

    private func statusForeground(_ status: TaskStatus) -> Color {
        switch status {
        case .new: return .blue
        case .inProgress: return .indigo
        case .waiting: return .orange
        case .blocked: return .red
        case .done: return .green
        }
    }
}
