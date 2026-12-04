import SwiftUI
import TaskRadarCore

struct MenuBarPopoverView: View {
    @Bindable var store: TaskStore
    let onOpenMainWindow: () -> Void
    let onOpenQuickCapture: () -> Void
    let onOpenSettings: () -> Void

    @State private var quickTitle = ""
    @State private var quickAssignee = ""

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
                    Text("Пора пнуть: \(store.overdueCount)")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red, in: Capsule())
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
                    .padding(.vertical, 12)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(topActiveTasks) { task in
                        let overdue = task.isOverdue(at: store.now)
                        let silence = task.silenceDuration(at: store.now)

                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(overdue ? Color.red : Color.blue)
                                .frame(width: 7, height: 7)
                                .padding(.top, 5)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(2)

                                HStack(spacing: 6) {
                                    if !task.assignee.isEmpty {
                                        Text(task.assignee)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    Text(overdue ? "молчит \(formatDurationRu(silence))" : "до пинга \(formatDurationRu(max(0, nagIntervalSeconds - silence)))")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(overdue ? .red : .secondary)
                                }
                            }

                            Spacer(minLength: 4)

                            Button("Пнул") {
                                Task { await store.recordPing(taskID: task.id) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            Button {
                                Task { await store.updateStatus(taskID: task.id, status: .done) }
                            } label: {
                                Image(systemName: "checkmark")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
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
        .frame(width: 360)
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
