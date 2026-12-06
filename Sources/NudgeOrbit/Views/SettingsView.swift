import AppKit
import SwiftUI
import UserNotifications
import NudgeOrbitCore

struct SettingsView: View {
    @Binding var hotKeyEnabled: Bool
    @Binding var hotKeyPreset: HotKeyPreset
    @Binding var appearanceMode: AppAppearanceMode
    @Binding var hideDockIconWhenClosed: Bool
    @Binding var quietHours: QuietHoursConfig
    @Binding var launchAtLoginEnabled: Bool
    let launchAtLoginMessage: String?
    let notificationClient: SystemNotificationClient

    @State private var authStatus: UNAuthorizationStatus = .notDetermined
    @State private var testResultMessage: String?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    NudgeOrbitLogoMark(size: 48, animated: true)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text("NudgeOrbit")
                                .font(RadarType.display)
                            Text("v1.0.0 · MIT")
                                .font(RadarType.monoKeycap)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                        Text("Умный таск-менеджер с ритмом напоминаний")
                            .font(RadarType.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Оформление") {
                Picker("Тема", selection: $appearanceMode) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            Section("Система и фон") {
                Toggle("Запускать при входе в macOS", isOn: $launchAtLoginEnabled)

                if let launchAtLoginMessage {
                    Text(launchAtLoginMessage)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Toggle("Скрывать иконку в Dock, когда окно закрыто", isOn: $hideDockIconWhenClosed)
                Text("Приложение продолжает работать в меню-баре и слать уведомления.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Тихие часы") {
                Toggle("Не беспокоить в ночное время", isOn: $quietHours.isEnabled)

                if quietHours.isEnabled {
                    HStack {
                        Picker("С", selection: $quietHours.startHour) {
                            ForEach(0..<24, id: \.self) { hour in
                                Text(String(format: "%02d:00", hour)).tag(hour)
                            }
                        }
                        .frame(width: 150)

                        Spacer()

                        Picker("До", selection: $quietHours.endHour) {
                            ForEach(0..<24, id: \.self) { hour in
                                Text(String(format: "%02d:00", hour)).tag(hour)
                            }
                        }
                        .frame(width: 150)
                    }
                    Text("Напоминания, попавшие в тихие часы, автоматически перенесутся на \(String(format: "%02d:00", quietHours.endHour)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Быстрый захват") {
                Toggle("Включить глобальный хоткей", isOn: $hotKeyEnabled)

                Picker("Комбинация клавиш", selection: $hotKeyPreset) {
                    ForEach(HotKeyPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .disabled(!hotKeyEnabled)
            }

            Section("Уведомления") {
                HStack {
                    Text("Статус разрешений")
                    Spacer()
                    Text(authStatusText)
                        .foregroundStyle(authStatus == .authorized ? .green : .orange)
                }

                HStack {
                    Button("Отправить тестовое уведомление") {
                        Task {
                            do {
                                try await notificationClient.sendTestNotification()
                                testResultMessage = "Отправлено (появится через ~1 секунду)."
                            } catch {
                                testResultMessage = "Ошибка: \(error.localizedDescription)"
                            }
                        }
                    }

                    Spacer()

                    if authStatus == .denied {
                        Button("Открыть Системные настройки") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }

                if let testResultMessage {
                    Text(testResultMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Локальное хранилище") {
                let fileURL = TaskFileStore.defaultFileURL()
                VStack(alignment: .leading, spacing: 6) {
                    Text(fileURL.path)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)

                    Button("Показать в Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 610)
        .task {
            authStatus = await notificationClient.currentAuthorizationStatus()
        }
    }

    private var authStatusText: String {
        switch authStatus {
        case .authorized, .provisional, .ephemeral:
            return "Разрешены"
        case .denied:
            return "Запрещены в системе"
        case .notDetermined:
            return "Не запрошены (или запуск без .app)"
        @unknown default:
            return "Неизвестно"
        }
    }
}
