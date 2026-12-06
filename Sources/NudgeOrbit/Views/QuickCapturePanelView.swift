import SwiftUI
import NudgeOrbitCore

struct QuickCapturePanelView: View {
    @Bindable var store: TaskStore
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var title = ""
    @State private var assignee = ""
    @State private var project = ""
    @State private var status: TaskStatus = .waiting
    @State private var nagPreset: NagIntervalPreset = .fourHours

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                NudgeOrbitLogoMark(size: 20, animated: true)
                Text("NudgeOrbit · Быстрая задача")
                    .font(RadarType.sectionTitle)
                Spacer()
                Text("Шаг \(nagPreset.shortLabel)")
                    .font(RadarType.monoTimerBold)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(palette.subtleSurface, in: Capsule())
                    .foregroundStyle(.secondary)
            }

            ExpandingTextInput(
                placeholder: "Например: разобраться с ЮНУ по API заказов…",
                text: $title,
                minLines: 2,
                maxLines: 8,
                font: .body,
                autoFocus: true,
                onSubmit: saveAndClose
            )

            HStack(spacing: 8) {
                ExpandingTextInput(
                    placeholder: "Кого пинать (ЮНУ)",
                    text: $assignee,
                    minLines: 1,
                    maxLines: 2,
                    font: .callout,
                    onSubmit: saveAndClose
                )

                ExpandingTextInput(
                    placeholder: "Проект",
                    text: $project,
                    minLines: 1,
                    maxLines: 2,
                    font: .callout,
                    onSubmit: saveAndClose
                )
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

            if !store.distinctProjects.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.distinctProjects.prefix(5), id: \.self) { proj in
                            Button {
                                project = proj
                            } label: {
                                Text("#\(proj)")
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(palette.subtleSurface, in: Capsule())
                                    .foregroundStyle(.secondary)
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
                .frame(width: 130)

                Picker("Пинг", selection: $nagPreset) {
                    ForEach(NagIntervalPreset.allCases) { preset in
                        Text(preset.shortLabel).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 156)

                Spacer()

                Button("Закрыть") {
                    onClose()
                }
                .buttonStyle(RadarButtonStyle(variant: .secondary, size: .regular))

                Button("Сохранить задачу") {
                    saveAndClose()
                }
                .buttonStyle(RadarButtonStyle(variant: .primary, size: .regular))
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 500)
        .background(palette.canvasBackground)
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
        let capturedInterval: TimeInterval? = (nagPreset == .fourHours) ? nil : nagPreset.rawValue

        Task {
            await store.addTask(
                title: capturedTitle,
                assignee: capturedAssignee,
                project: capturedProject,
                status: capturedStatus,
                nagIntervalSecondsOverride: capturedInterval
            )
        }
        onClose()
    }
}
