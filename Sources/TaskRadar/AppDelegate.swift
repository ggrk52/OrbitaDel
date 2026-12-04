import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var quickCapturePanel: NSPanel?
    private var quickCaptureBuilder: (@MainActor () -> AnyView)?
    private var openMainWindowAction: (@MainActor () -> Void)?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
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

    public func showMainWindow() {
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
