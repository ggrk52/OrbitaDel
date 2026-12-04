import SwiftUI
import TaskRadarCore

enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case dark
    case light

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "Системная"
        case .dark: return "Тёмная (Графит)"
        case .light: return "Светлая"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

enum WorkspaceViewMode: String, CaseIterable, Identifiable, Sendable {
    case radar
    case board

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .radar: return "Радар"
        case .board: return "Доска"
        }
    }

    var iconName: String {
        switch self {
        case .radar: return "list.bullet.indent"
        case .board: return "rectangle.split.3x1"
        }
    }
}

struct RadarPalette {
    let scheme: ColorScheme

    var canvasBackground: Color {
        scheme == .dark
            ? Color(red: 0.055, green: 0.063, blue: 0.082)
            : Color(red: 0.962, green: 0.968, blue: 0.980)
    }

    var columnBackground: Color {
        scheme == .dark
            ? Color(red: 0.078, green: 0.090, blue: 0.118)
            : Color(red: 0.935, green: 0.943, blue: 0.960)
    }

    var cardBackground: Color {
        scheme == .dark
            ? Color(red: 0.102, green: 0.118, blue: 0.153)
            : Color.white
    }

    var cardSelectedBackground: Color {
        scheme == .dark
            ? Color(red: 0.130, green: 0.155, blue: 0.215)
            : Color(red: 0.935, green: 0.962, blue: 1.0)
    }

    var hairlineBorder: Color {
        scheme == .dark ? Color.white.opacity(0.085) : Color.black.opacity(0.08)
    }

    var subtleSurface: Color {
        scheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.045)
    }

    static let urgentRed = Color(red: 0.973, green: 0.318, blue: 0.286)
    static let warningAmber = Color(red: 0.878, green: 0.620, blue: 0.133)
    static let activeBlue = Color(red: 0.220, green: 0.545, blue: 0.992)
    static let doneGreen = Color(red: 0.180, green: 0.627, blue: 0.263)

    static func urgencyColor(for task: TaskItem, at now: Date) -> Color {
        if !task.status.isActive { return doneGreen }
        let silence = task.silenceDuration(at: now)
        if silence >= nagIntervalSeconds { return urgentRed }
        if nagIntervalSeconds - silence <= 3600 { return warningAmber }
        return activeBlue
    }

    static func statusColor(for status: TaskStatus) -> Color {
        switch status {
        case .new: return activeBlue
        case .inProgress: return Color(red: 0.45, green: 0.43, blue: 0.98)
        case .waiting: return warningAmber
        case .blocked: return urgentRed
        case .done: return doneGreen
        }
    }
}

struct TactileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.82 : 1.0)
            .animation(
                reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1.0),
                value: configuration.isPressed
            )
    }
}
