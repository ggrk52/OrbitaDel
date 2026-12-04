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

    var appearanceMode: AppAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: "appearanceMode")
            applyAppearance()
        }
    }

    private var startTask: Task<Void, Never>?
    private var readyContinuations: [CheckedContinuation<Void, Never>] = []
    private var isReady = false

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

        if let rawMode = UserDefaults.standard.string(forKey: "appearanceMode"),
           let mode = AppAppearanceMode(rawValue: rawMode) {
            self.appearanceMode = mode
        } else {
            self.appearanceMode = .dark
        }
        applyAppearance()

        client.onPingAction = { [weak self] taskID in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.ensureReady()
                await self.store.recordPing(taskID: taskID)
            }
        }
        client.onDoneAction = { [weak self] taskID in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.ensureReady()
                await self.store.updateStatus(taskID: taskID, status: .done)
            }
        }
        client.installDelegateAndCategoriesSync()
    }

    func start(appDelegate: AppDelegate, openMainWindow: @escaping @MainActor () -> Void) async {
        if let existing = startTask {
            await existing.value
            return
        }

        appDelegate.setOpenMainWindowAction(openMainWindow)
        appDelegate.setQuickCaptureBuilder { [weak self, store, weak appDelegate] in
            AnyView(
                QuickCapturePanelView(store: store) {
                    appDelegate?.closeQuickCapture()
                }
                .preferredColorScheme(self?.appearanceMode.colorScheme)
            )
        }

        notificationClient.onOpenOverdue = { [weak self, weak appDelegate] taskID in
            Task { @MainActor [weak self, weak appDelegate] in
                guard let self else { return }
                await self.ensureReady()
                await self.store.reconcileNow()
                self.store.selectedFilter = .overdue
                if let taskID {
                    self.store.selectedTaskID = taskID
                }
                appDelegate?.showMainWindow()
            }
        }

        hotKeyManager.onHotKeyPressed = { [weak appDelegate] in
            appDelegate?.toggleQuickCapture()
        }
        hotKeyManager.onWake = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.ensureReady()
                await self.store.reconcileNow()
            }
        }
        hotKeyManager.setPreset(hotKeyPreset)
        hotKeyManager.setEnabled(hotKeyEnabled)

        applyAppearance()

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await self.notificationClient.registerCategoriesAndRequestAuth()
            await self.store.loadAndReconcile()
            self.store.startReconcileTimer()

            self.isReady = true
            let waiting = self.readyContinuations
            self.readyContinuations.removeAll()
            for cont in waiting {
                cont.resume()
            }
        }

        startTask = task
        await task.value
    }

    func applyAppearance() {
        guard let app = NSApp else { return }
        switch appearanceMode {
        case .system:
            app.appearance = nil
        case .dark:
            app.appearance = NSAppearance(named: .darkAqua)
        case .light:
            app.appearance = NSAppearance(named: .aqua)
        }
    }

    func ensureReady() async {
        if isReady { return }
        await withCheckedContinuation { continuation in
            if isReady {
                continuation.resume()
            } else {
                readyContinuations.append(continuation)
            }
        }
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
                .preferredColorScheme(controller.appearanceMode.colorScheme)
                .task {
                    await controller.start(appDelegate: appDelegate) {
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "main")
                    }
                }
        }
        .defaultSize(width: 1240, height: 720)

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
            .preferredColorScheme(controller.appearanceMode.colorScheme)
            .task {
                await controller.start(appDelegate: appDelegate) {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: OrbitPulseMenuBarIcon.makeTemplateImage())
                if controller.store.overdueCount > 0 {
                    Text("\(controller.store.overdueCount)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(
                hotKeyEnabled: $controller.hotKeyEnabled,
                hotKeyPreset: $controller.hotKeyPreset,
                appearanceMode: $controller.appearanceMode,
                notificationClient: controller.notificationClient
            )
            .preferredColorScheme(controller.appearanceMode.colorScheme)
        }
    }
}
