import AppKit
import Observation
import os
import ServiceManagement
import SwiftUI
import OrbitaDelCore

private final class QuietHoursLockBox: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: QuietHoursConfig())

    init(_ initial: QuietHoursConfig) {
        lock.withLock { $0 = initial }
    }

    func get() -> QuietHoursConfig {
        lock.withLock { $0 }
    }

    func set(_ value: QuietHoursConfig) {
        lock.withLock { $0 = value }
    }
}

@Observable
@MainActor
final class AppController {
    let store: TaskStore
    let notificationClient: SystemNotificationClient
    let hotKeyManager: GlobalHotKeyManager
    private let quietHoursBox: QuietHoursLockBox
    private weak var appDelegateRef: AppDelegate?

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

    var quietHours: QuietHoursConfig {
        didSet {
            quietHoursBox.set(quietHours)
            if let data = try? JSONEncoder().encode(quietHours) {
                UserDefaults.standard.set(data, forKey: "quietHoursConfig")
            }
            Task { @MainActor [weak self] in
                await self?.store.reconcileNow()
            }
        }
    }

    var hideDockIconWhenClosed: Bool {
        didSet {
            UserDefaults.standard.set(hideDockIconWhenClosed, forKey: "hideDockIconWhenClosed")
            appDelegateRef?.setHideDockIconWhenClosed(hideDockIconWhenClosed)
        }
    }

    var launchAtLoginEnabled: Bool
    var launchAtLoginMessage: String?

    private var startTask: Task<Void, Never>?
    private var readyContinuations: [CheckedContinuation<Void, Never>] = []
    private var isReady = false

    init() {
        Self.migrateLegacyDefaultsIfNeeded()

        let initialQuiet: QuietHoursConfig
        if let data = UserDefaults.standard.data(forKey: "quietHoursConfig"),
           let decoded = try? JSONDecoder().decode(QuietHoursConfig.self, from: data) {
            initialQuiet = decoded
        } else {
            initialQuiet = QuietHoursConfig()
        }
        let box = QuietHoursLockBox(initialQuiet)
        self.quietHoursBox = box
        self.quietHours = initialQuiet

        let client = SystemNotificationClient()
        let scheduler = NotificationScheduler(client: client) {
            box.get()
        }
        let persistence = TaskFileStore()
        let store = TaskStore(persistence: persistence, scheduler: scheduler)

        self.notificationClient = client
        self.store = store
        self.hotKeyManager = GlobalHotKeyManager()
        self.hideDockIconWhenClosed = UserDefaults.standard.bool(forKey: "hideDockIconWhenClosed")
        self.launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)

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
        client.onSnooze1hAction = { [weak self] taskID in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.ensureReady()
                await self.store.snoozeTask(taskID: taskID, by: 3_600, reason: "Отложено на 1ч из уведомления")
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

    private static func migrateLegacyDefaultsIfNeeded() {
        let defaults = UserDefaults.standard
        let markerKey = "didMigrateLegacyOrbitaDelDefaults"
        guard !defaults.bool(forKey: markerKey) else { return }
        defer { defaults.set(true, forKey: markerKey) }

        let keys = [
            "hotKeyEnabled",
            "hotKeyPreset",
            "appearanceMode",
            "hideDockIconWhenClosed",
            "quietHoursConfig",
            "workspaceViewMode"
        ]
        for suite in ["dev.nudgeorbit.app", "com.local.TaskRadar"] {
            guard let legacy = UserDefaults(suiteName: suite) else { continue }
            for key in keys where defaults.object(forKey: key) == nil {
                if let value = legacy.object(forKey: key) {
                    defaults.set(value, forKey: key)
                }
            }
        }
    }

    func start(appDelegate: AppDelegate, openMainWindow: @escaping @MainActor () -> Void) async {
        appDelegateRef = appDelegate
        appDelegate.setHideDockIconWhenClosed(hideDockIconWhenClosed)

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
                .environment(\.font, RadarType.body)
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
            await self.store.loadAndReconcile()
            self.store.startReconcileTimer()

            self.isReady = true
            let waiting = self.readyContinuations
            self.readyContinuations.removeAll()
            for cont in waiting {
                cont.resume()
            }

            if await self.notificationClient.registerCategoriesAndRequestAuth() {
                await self.store.reconcileNow()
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

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            launchAtLoginMessage = nil
        } catch {
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            launchAtLoginMessage = "Не удалось изменить автозапуск: \(error.localizedDescription)"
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
struct OrbitaDelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var controller = AppController()

    var body: some Scene {
        Window("Орбита Дел", id: "main") {
            MainWindowView(store: controller.store)
                .environment(\.font, RadarType.body)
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
                    appDelegate.ensureRegularActivation()
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
            )
            .environment(\.font, RadarType.body)
            .preferredColorScheme(controller.appearanceMode.colorScheme)
            .task {
                await controller.start(appDelegate: appDelegate) {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: OrbitaDelMenuBarIcon.templateImage)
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
                appearanceMode: $controller.appearanceMode,
                hideDockIconWhenClosed: $controller.hideDockIconWhenClosed,
                quietHours: $controller.quietHours,
                launchAtLoginEnabled: Binding(
                    get: { controller.launchAtLoginEnabled },
                    set: { controller.setLaunchAtLogin($0) }
                ),
                launchAtLoginMessage: controller.launchAtLoginMessage,
                notificationClient: controller.notificationClient
            )
            .environment(\.font, RadarType.body)
            .preferredColorScheme(controller.appearanceMode.colorScheme)
        }
    }
}
