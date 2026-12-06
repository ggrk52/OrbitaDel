import AppKit
import Carbon.HIToolbox

public enum HotKeyPreset: String, CaseIterable, Identifiable, Sendable {
    case optionSpace = "option_space"
    case controlOptionSpace = "control_option_space"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlOptionSpace: return "⌃⌥ Space"
        }
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .optionSpace: return UInt32(optionKey)
        case .controlOptionSpace: return UInt32(controlKey | optionKey)
        }
    }
}

@MainActor
public final class GlobalHotKeyManager {
    public var onHotKeyPressed: (@MainActor () -> Void)?
    public var onWake: (@MainActor () -> Void)?

    private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private nonisolated(unsafe) var wakeObserver: NSObjectProtocol?
    private var isEnabled = true
    private var preset: HotKeyPreset = .optionSpace

    public init() {
        installWakeObserver()
    }

    public func registerDefaultHotKey() {
        register(preset: preset)
    }

    public func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if enabled {
            register(preset: preset)
        } else {
            unregisterHotKey()
        }
    }

    public func setPreset(_ newPreset: HotKeyPreset) {
        preset = newPreset
        if isEnabled {
            register(preset: newPreset)
        }
    }

    private func register(preset: HotKeyPreset) {
        unregisterHotKey()
        guard isEnabled else { return }

        if eventHandlerRef == nil {
            var eventSpec = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let userData = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, _, userData -> OSStatus in
                    guard let userData else { return noErr }
                    let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                    Task { @MainActor [weak manager] in
                        manager?.onHotKeyPressed?()
                    }
                    return noErr
                },
                1,
                &eventSpec,
                userData,
                &eventHandlerRef
            )
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x4F44_454C), id: 1) // "ODEL"
        RegisterEventHotKey(
            UInt32(kVK_Space),
            preset.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    private func unregisterHotKey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    private func installWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onWake?()
            }
        }
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }
}
