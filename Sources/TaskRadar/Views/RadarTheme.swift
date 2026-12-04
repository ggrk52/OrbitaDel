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
            : Color(red: 0.930, green: 0.938, blue: 0.955)
    }

    var cardBackground: Color {
        scheme == .dark
            ? Color(red: 0.102, green: 0.118, blue: 0.153)
            : Color.white
    }

    var cardSelectedBackground: Color {
        scheme == .dark
            ? Color(red: 0.130, green: 0.155, blue: 0.215)
            : Color(red: 0.915, green: 0.948, blue: 1.0)
    }

    var hairlineBorder: Color {
        scheme == .dark ? Color.white.opacity(0.085) : Color.black.opacity(0.09)
    }

    var subtleSurface: Color {
        scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.055)
    }

    var urgentRed: Color {
        scheme == .dark
            ? Color(red: 0.973, green: 0.318, blue: 0.286)
            : Color(red: 0.780, green: 0.145, blue: 0.145)
    }

    var urgentBadgeFill: Color {
        scheme == .dark
            ? Color(red: 0.920, green: 0.250, blue: 0.230)
            : Color(red: 0.760, green: 0.120, blue: 0.120)
    }

    var warningAmber: Color {
        scheme == .dark
            ? Color(red: 0.910, green: 0.660, blue: 0.180)
            : Color(red: 0.640, green: 0.360, blue: 0.000)
    }

    var activeBlue: Color {
        scheme == .dark
            ? Color(red: 0.290, green: 0.600, blue: 1.000)
            : Color(red: 0.045, green: 0.365, blue: 0.840)
    }

    var doneGreen: Color {
        scheme == .dark
            ? Color(red: 0.230, green: 0.720, blue: 0.340)
            : Color(red: 0.100, green: 0.480, blue: 0.200)
    }

    var progressIndigo: Color {
        scheme == .dark
            ? Color(red: 0.56, green: 0.54, blue: 1.0)
            : Color(red: 0.26, green: 0.22, blue: 0.79)
    }

    func urgencyColor(for task: TaskItem, at now: Date) -> Color {
        if !task.status.isActive { return doneGreen }
        let silence = task.silenceDuration(at: now)
        if silence >= nagIntervalSeconds { return urgentRed }
        if nagIntervalSeconds - silence <= 3600 { return warningAmber }
        return activeBlue
    }

    func statusColor(for status: TaskStatus) -> Color {
        switch status {
        case .new: return activeBlue
        case .inProgress: return progressIndigo
        case .waiting: return warningAmber
        case .blocked: return urgentRed
        case .done: return doneGreen
        }
    }

    // Legacy static fallbacks kept for concise calls without scheme context where needed
    static let urgentRed = Color(red: 0.920, green: 0.250, blue: 0.230)
    static let warningAmber = Color(red: 0.878, green: 0.620, blue: 0.133)
    static let activeBlue = Color(red: 0.220, green: 0.545, blue: 0.992)
    static let doneGreen = Color(red: 0.180, green: 0.627, blue: 0.263)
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
