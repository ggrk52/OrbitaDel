import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var quickCapturePanel: NSPanel?
    private var quickCaptureBuilder: (@MainActor () -> AnyView)?
    private var openMainWindowAction: (@MainActor () -> Void)?
    private var hideDockIconWhenClosed = false
    private var windowCloseObserver: NSObjectProtocol?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        refreshActivationPolicy(forceRegularIfAnyWindowVisible: true)
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            let closedWindow = notif.object as? NSWindow
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshActivationPolicy(excluding: closedWindow)
            }
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    public func setQuickCaptureBuilder(_ builder: @escaping @MainActor () -> AnyView) {
        quickCaptureBuilder = builder
    }

    public func setOpenMainWindowAction(_ action: @escaping @MainActor () -> Void) {
        openMainWindowAction = action
    }

    public func setHideDockIconWhenClosed(_ enabled: Bool) {
        hideDockIconWhenClosed = enabled
        refreshActivationPolicy(forceRegularIfAnyWindowVisible: false)
    }

    public func ensureRegularActivation() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }

    private func refreshActivationPolicy(excluding closedWindow: NSWindow? = nil, forceRegularIfAnyWindowVisible: Bool = false) {
        guard let app = NSApp else { return }
        guard hideDockIconWhenClosed else {
            if app.activationPolicy() != .regular {
                app.setActivationPolicy(.regular)
            }
            return
        }

        let hasVisibleWindow = app.windows.contains { window in
            window !== closedWindow && !(window is NSPanel) && window.isVisible && window.canBecomeMain
        }
        if hasVisibleWindow || forceRegularIfAnyWindowVisible {
            if app.activationPolicy() != .regular {
                app.setActivationPolicy(.regular)
            }
        } else if app.activationPolicy() != .accessory {
            app.setActivationPolicy(.accessory)
        }
    }

    public func showMainWindow() {
        ensureRegularActivation()
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { !($0 is NSPanel) && $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openMainWindowAction?()
        }
    }

    public func toggleQuickCapture() {
        if let panel = quickCapturePanel, panel.isVisible {
            closeQuickCapture()
            return
        }
        showQuickCapture()
    }

    public func showQuickCapture() {
        guard let quickCaptureBuilder else { return }

        if quickCapturePanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 220),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.level = .floating
            panel.isFloatingPanel = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            quickCapturePanel = panel
        }

        guard let panel = quickCapturePanel else { return }
        panel.contentView = NSHostingView(rootView: quickCaptureBuilder())
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    public func closeQuickCapture() {
        quickCapturePanel?.orderOut(nil)
    }
}
