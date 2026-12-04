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
        case .dark: return "Тёмная (Obsidian)"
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

    // Orbit Pulse brand surfaces
    var canvasBackground: Color {
        scheme == .dark
            ? Color(red: 0.043, green: 0.055, blue: 0.086) // #0B0E16 Obsidian
            : Color(red: 0.960, green: 0.968, blue: 0.982)
    }

    var columnBackground: Color {
        scheme == .dark
            ? Color(red: 0.063, green: 0.080, blue: 0.122)
            : Color(red: 0.928, green: 0.938, blue: 0.956)
    }

    var cardBackground: Color {
        scheme == .dark
            ? Color(red: 0.086, green: 0.108, blue: 0.165)
            : Color.white
    }

    var cardSelectedBackground: Color {
        scheme == .dark
            ? Color(red: 0.115, green: 0.148, blue: 0.228)
            : Color(red: 0.910, green: 0.946, blue: 1.0)
    }

    var hairlineBorder: Color {
        scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.09)
    }

    var subtleSurface: Color {
        scheme == .dark ? Color.white.opacity(0.065) : Color.black.opacity(0.055)
    }

    // Orbit Pulse accents: Cobalt + Coral + Soft Gold
    var urgentRed: Color {
        scheme == .dark
            ? Color(red: 1.000, green: 0.420, blue: 0.341) // #FF6B57 Coral
            : Color(red: 0.780, green: 0.145, blue: 0.145)
    }

    var urgentBadgeFill: Color {
        scheme == .dark
            ? Color(red: 0.925, green: 0.300, blue: 0.240)
            : Color(red: 0.760, green: 0.120, blue: 0.120)
    }

    var warningAmber: Color {
        scheme == .dark
            ? Color(red: 0.949, green: 0.663, blue: 0.231) // #F2A93B
            : Color(red: 0.640, green: 0.360, blue: 0.000)
    }

    var activeBlue: Color {
        scheme == .dark
            ? Color(red: 0.220, green: 0.545, blue: 0.992) // #388BFD Cobalt
            : Color(red: 0.045, green: 0.365, blue: 0.840)
    }

    var cobaltSky: Color {
        Color(red: 0.475, green: 0.753, blue: 1.000) // #79C0FF
    }

    var doneGreen: Color {
        scheme == .dark
            ? Color(red: 0.230, green: 0.730, blue: 0.380)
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
}

enum RadarMotion {
    static let snappyEaseOut = Animation.timingCurve(0.23, 1.0, 0.32, 1.0, duration: 0.20)
    static let pressSpring = Animation.spring(response: 0.20, dampingFraction: 0.82)
    static let uiSpring = Animation.spring(response: 0.30, dampingFraction: 0.86)
    static let bouncySpring = Animation.spring(response: 0.34, dampingFraction: 0.70)
    static let ringSpring = Animation.spring(response: 0.38, dampingFraction: 0.78)
    static let pillSlide = Animation.spring(response: 0.28, dampingFraction: 0.84)
}

struct TactileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.84 : 1.0)
            .animation(reduceMotion ? nil : RadarMotion.pressSpring, value: configuration.isPressed)
    }
}
