import SwiftUI
import TaskRadarCore

struct QuickCapturePanelView: View {
    @Bindable var store: TaskStore
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var title = ""
    @State private var assignee = ""
    @State private var project = ""
    @State private var status: TaskStatus = .waiting
    @FocusState private var titleFocused: Bool

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Быстрая задача", systemImage: "bolt.fill")
                    .font(.headline)
                    .foregroundStyle(RadarPalette.activeBlue)
                Spacer()
                Text("4ч пинг 24/7")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(palette.subtleSurface, in: Capsule())
                    .foregroundStyle(.secondary)
            }

            TextField("Например: разобраться с ЮНУ по API заказов…", text: $title)
                .textFieldStyle(.roundedBorder)
                .font(.body)
                .focused($titleFocused)
                .onSubmit(saveAndClose)

            HStack(spacing: 8) {
                TextField("Кого пинать (ЮНУ)", text: $assignee)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveAndClose)

                TextField("Проект", text: $project)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveAndClose)
            }

            if !store.distinctAssignees.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.distinctAssignees.prefix(5), id: \.self) { name in
                            Button {
                                assignee = name
                            } label: {
                                AssigneeAvatarPill(name: name, compact: true)
                            }
                            .buttonStyle(TactileButtonStyle())
                        }
                    }
                }
            }

            HStack {
                Picker("Статус", selection: $status) {
                    ForEach(TaskStatus.allCases.filter(\.isActive)) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .labelsHidden()
                .frame(width: 150)

                Spacer()

                Text("Enter — сохранить · Esc — закрыть")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Button("Сохранить") {
                    saveAndClose()
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 460)
        .background(palette.canvasBackground)
        .onAppear {
            DispatchQueue.main.async {
                titleFocused = true
            }
        }
        .onExitCommand {
            onClose()
        }
    }

    private func saveAndClose() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let capturedTitle = cleanTitle
        let capturedAssignee = assignee
        let capturedProject = project
        let capturedStatus = status

        Task {
            await store.addTask(
                title: capturedTitle,
                assignee: capturedAssignee,
                project: capturedProject,
                status: capturedStatus
            )
        }
        onClose()
    }
}
