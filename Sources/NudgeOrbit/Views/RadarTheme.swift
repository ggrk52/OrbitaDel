import SwiftUI
import NudgeOrbitCore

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
        if task.isSnoozed(at: now) { return progressIndigo }
        if task.isOverdue(at: now) { return urgentRed }
        if task.remainingUntilNextNag(at: now) <= 3_600 { return warningAmber }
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

/// Brand typography ("Orbit Pulse"): Avenir Next geometric-humanist display/UI + PT Mono telemetry.
enum RadarType {
    static let uiFamily = "Avenir Next"
    static let monoFamily = "PT Mono"

    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let postScript: String
        switch weight {
        case .heavy, .black: postScript = "AvenirNext-Heavy"
        case .bold: postScript = "AvenirNext-Bold"
        case .semibold: postScript = "AvenirNext-DemiBold"
        case .medium: postScript = "AvenirNext-Medium"
        default: postScript = "AvenirNext-Regular"
        }
        return Font.custom(postScript, size: size)
    }

    static func mono(_ size: CGFloat, bold: Bool = false) -> Font {
        Font.custom(bold ? "PTMono-Bold" : "PTMono-Regular", size: size)
    }

    static let display = ui(20, weight: .bold)
    static let sectionTitle = ui(16, weight: .bold)
    static let headline = ui(14.5, weight: .semibold)
    static let callout = ui(13.5, weight: .medium)
    static let body = ui(13.5, weight: .regular)
    static let caption = ui(11.5, weight: .medium)
    static let captionBold = ui(11.5, weight: .semibold)
    static let badge = ui(11, weight: .semibold)
    static let labelCaps = ui(10.5, weight: .bold)
    static let buttonPrimary = ui(13, weight: .semibold)
    static let buttonCompact = ui(12, weight: .semibold)
    static let monoTimer = mono(11.5, bold: false)
    static let monoTimerBold = mono(11.5, bold: true)
    static let monoKeycap = mono(11, bold: true)
}

enum RadarMotion {
    static let snappyEaseOut = Animation.timingCurve(0.23, 1.0, 0.32, 1.0, duration: 0.20)
    static let pressSpring = Animation.spring(response: 0.20, dampingFraction: 0.82)
    static let uiSpring = Animation.spring(response: 0.30, dampingFraction: 0.86)
    static let bouncySpring = Animation.spring(response: 0.34, dampingFraction: 0.70)
    static let ringSpring = Animation.spring(response: 0.38, dampingFraction: 0.78)
    static let pillSlide = Animation.spring(response: 0.28, dampingFraction: 0.84)
}

enum RadarButtonVariant {
    case primary
    case secondary
    case tinted(Color)
    case destructive
}

enum RadarButtonSize {
    case hero
    case regular
    case compact
    case pill

    var minHeight: CGFloat {
        switch self {
        case .hero: return 36
        case .regular: return 32
        case .compact: return 28
        case .pill: return 28
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .hero: return 15
        case .regular: return 13
        case .compact: return 11
        case .pill: return 11
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .hero: return 9
        case .regular: return 8
        case .compact: return 7
        case .pill: return 999
        }
    }

    var font: Font {
        switch self {
        case .hero, .regular: return RadarType.buttonPrimary
        case .compact, .pill: return RadarType.buttonCompact
        }
    }
}

struct RadarButtonStyle: ButtonStyle {
    var variant: RadarButtonVariant = .secondary
    var size: RadarButtonSize = .regular
    var fullWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        RadarButtonBody(
            configuration: configuration,
            variant: variant,
            size: size,
            fullWidth: fullWidth
        )
    }
}

private struct RadarButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let variant: RadarButtonVariant
    let size: RadarButtonSize
    let fullWidth: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    var body: some View {
        configuration.label
            .font(size.font)
            .lineLimit(1)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, size.horizontalPadding)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: size.minHeight)
            .background(backgroundShape)
            .overlay(borderOverlay)
            .shadow(color: shadowColor, radius: isHovered && isEnabled ? 8 : 3, y: isHovered && isEnabled ? 3 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.90 : 1.0) : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
            .animation(reduceMotion ? nil : RadarMotion.pressSpring, value: configuration.isPressed)
            .animation(reduceMotion ? nil : RadarMotion.snappyEaseOut, value: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
            .onHover { hovering in
                isHovered = hovering
            }
    }

    @ViewBuilder
    private var backgroundShape: some View {
        let shape = RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
        switch variant {
        case .primary:
            shape.fill(
                LinearGradient(
                    colors: [
                        palette.activeBlue.opacity(isHovered ? 1.0 : 0.96),
                        palette.activeBlue.opacity(colorScheme == .dark ? 0.80 : 0.90)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        case .secondary:
            shape.fill(
                colorScheme == .dark
                    ? Color.white.opacity(isHovered ? 0.12 : 0.075)
                    : (isHovered ? Color(red: 0.94, green: 0.955, blue: 0.985) : Color.white)
            )
        case .tinted(let tint):
            shape.fill(tint.opacity(isHovered ? 0.24 : 0.14))
        case .destructive:
            shape.fill(palette.urgentRed.opacity(isHovered ? 0.24 : 0.13))
        }
    }

    private var borderOverlay: some View {
        let shape = RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
        return ZStack {
            shape.stroke(borderColor, lineWidth: 1)
            // Subtle top specular catchlight on elevated controls
            shape
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(topCatchlightOpacity), .clear],
                        startPoint: .top,
                        endPoint: .center
                    ),
                    lineWidth: 1
                )
        }
    }

    private var topCatchlightOpacity: Double {
        switch variant {
        case .primary: return 0.30
        case .secondary: return colorScheme == .dark ? 0.14 : 0.60
        case .tinted, .destructive: return colorScheme == .dark ? 0.12 : 0.35
        }
    }

    private var borderColor: Color {
        switch variant {
        case .primary:
            return palette.cobaltSky.opacity(isHovered ? 0.65 : 0.40)
        case .secondary:
            return isHovered ? palette.activeBlue.opacity(0.45) : palette.hairlineBorder
        case .tinted(let tint):
            return tint.opacity(isHovered ? 0.62 : 0.36)
        case .destructive:
            return palette.urgentRed.opacity(isHovered ? 0.62 : 0.35)
        }
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary: return .white
        case .secondary: return .primary
        case .tinted(let tint): return tint
        case .destructive: return palette.urgentRed
        }
    }

    private var shadowColor: Color {
        guard isEnabled else { return .clear }
        switch variant {
        case .primary:
            return palette.activeBlue.opacity(isHovered ? 0.34 : 0.22)
        case .secondary:
            return Color.black.opacity(colorScheme == .dark ? 0.24 : 0.06)
        case .tinted(let tint):
            return tint.opacity(isHovered ? 0.18 : 0.06)
        case .destructive:
            return palette.urgentRed.opacity(isHovered ? 0.18 : 0.0)
        }
    }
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
