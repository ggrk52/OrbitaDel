import AppKit
import Observation
import SwiftUI
import TaskRadarCore

@Observable
@MainActor
final class AppController {
    let store: TaskStore
    let notificationClient: SystemNotificationClient
    let hotKeyManager: GlobalHotKeyManager

    var hotKeyEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hotKeyEnabled, forKey: "hotKeyEnabled")
            hotKeyManager.setEnabled(hotKeyEnabled)
        }
    }

    var hotKeyPreset: HotKeyPreset {
        didSet {
            UserDefaults.standard.set(hotKeyPreset.rawValue, forKey: "hotKeyPreset")
            hotKeyManager.setPreset(hotKeyPreset)
        }
    }

    private var started = false

    init() {
        let client = SystemNotificationClient()
        let scheduler = NotificationScheduler(client: client)
        let persistence = TaskFileStore()
        let store = TaskStore(persistence: persistence, scheduler: scheduler)

        self.notificationClient = client
        self.store = store
        self.hotKeyManager = GlobalHotKeyManager()

        if UserDefaults.standard.object(forKey: "hotKeyEnabled") == nil {
            self.hotKeyEnabled = true
        } else {
            self.hotKeyEnabled = UserDefaults.standard.bool(forKey: "hotKeyEnabled")
        }

        if let raw = UserDefaults.standard.string(forKey: "hotKeyPreset"),
           let preset = HotKeyPreset(rawValue: raw) {
            self.hotKeyPreset = preset
        } else {
            self.hotKeyPreset = .optionSpace
        }
    }

    func start(appDelegate: AppDelegate, openMainWindow: @escaping @MainActor () -> Void) async {
        guard !started else { return }
        started = true

        appDelegate.setOpenMainWindowAction(openMainWindow)
        appDelegate.setQuickCaptureBuilder { [store, weak appDelegate] in
            AnyView(
                QuickCapturePanelView(store: store) {
                    appDelegate?.closeQuickCapture()
                }
            )
        }

        notificationClient.onPingAction = { [store] taskID in
            Task { await store.recordPing(taskID: taskID) }
        }
        notificationClient.onDoneAction = { [store] taskID in
            Task { await store.updateStatus(taskID: taskID, status: .done) }
        }
        notificationClient.onOpenOverdue = { [store, weak appDelegate] in
            store.selectedFilter = .overdue
            appDelegate?.showMainWindow()
        }

        hotKeyManager.onHotKeyPressed = { [weak appDelegate] in
            appDelegate?.toggleQuickCapture()
        }
        hotKeyManager.onWake = { [store] in
            Task { await store.reconcileNow() }
        }
        hotKeyManager.setPreset(hotKeyPreset)
        hotKeyManager.setEnabled(hotKeyEnabled)

        _ = await notificationClient.registerCategoriesAndRequestAuth()
        await store.loadAndReconcile()
        store.startReconcileTimer()
    }
}

@main
struct TaskRadarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var controller = AppController()

    var body: some Scene {
        Window("TaskRadar", id: "main") {
            MainWindowView(store: controller.store)
                .task {
                    await controller.start(appDelegate: appDelegate) {
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "main")
                    }
                }
        }
        .defaultSize(width: 1020, height: 640)

        MenuBarExtra {
            MenuBarPopoverView(
                store: controller.store,
                onOpenMainWindow: {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                },
                onOpenQuickCapture: {
                    appDelegate.showQuickCapture()
                },
                onOpenSettings: {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
            )
            .task {
                await controller.start(appDelegate: appDelegate) {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: controller.store.overdueCount > 0 ? "exclamationmark.circle.fill" : "bolt.badge.clock")
                if controller.store.overdueCount > 0 {
                    Text("\(controller.store.overdueCount)")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(
                hotKeyEnabled: $controller.hotKeyEnabled,
                hotKeyPreset: $controller.hotKeyPreset,
                notificationClient: controller.notificationClient
            )
        }
    }
}
