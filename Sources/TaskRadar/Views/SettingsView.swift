import AppKit
import SwiftUI
import UserNotifications
import TaskRadarCore

struct SettingsView: View {
    @Binding var hotKeyEnabled: Bool
    @Binding var hotKeyPreset: HotKeyPreset
    @Binding var appearanceMode: AppAppearanceMode
    let notificationClient: SystemNotificationClient

    @State private var authStatus: UNAuthorizationStatus = .notDetermined
    @State private var testResultMessage: String?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    OrbitPulseLogoMark(size: 46, animated: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TaskRadar")
                            .font(.title3.weight(.bold))
                        Text("Контроль параллельных задач · 4ч радар 24/7")
                            .font(.caption)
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

            Section("Быстрый захват") {
                Toggle("Включить глобальный хоткей", isOn: $hotKeyEnabled)

                Picker("Комбинация клавиш", selection: $hotKeyPreset) {
                    ForEach(HotKeyPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .disabled(!hotKeyEnabled)
            }

            Section("Уведомления (каждые 4 часа 24/7)") {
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
        .frame(width: 460, height: 450)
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
