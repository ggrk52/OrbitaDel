import AppKit
import SwiftUI
import TaskRadarCore

@MainActor
func copyTextToPasteboard(_ text: String) {
    guard !text.isEmpty else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// Brand mark for TaskRadar ("Orbit Pulse"): 270° cobalt countdown arc, central beacon dot, and coral signal node.
struct OrbitPulseLogoMark: View {
    var size: CGFloat = 24
    var showBackdrop: Bool = true
    var animated: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweepAngle: Double = 0
    @State private var flareActive = false
    @State private var isHovered = false

    private var shouldAnimate: Bool {
        animated && !reduceMotion
    }

    var body: some View {
        ZStack {
            if showBackdrop {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.090, green: 0.125, blue: 0.200),
                                Color(red: 0.043, green: 0.055, blue: 0.086)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: max(0.75, size * 0.02))
                    )
            }

            let orbitSize = size * (showBackdrop ? 0.62 : 0.78)
            let strokeWidth = max(1.6, size * (showBackdrop ? 0.065 : 0.09))

            Circle()
                .stroke(
                    showBackdrop ? Color.white.opacity(0.12) : Color.primary.opacity(0.14),
                    lineWidth: max(1, strokeWidth * 0.36)
                )
                .frame(width: orbitSize, height: orbitSize)

            // Rotating sweep group when animated
            ZStack {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color(red: 0.475, green: 0.753, blue: 1.000),
                                Color(red: 0.220, green: 0.545, blue: 0.992)
                            ],
                            startPoint: .top,
                            endPoint: .bottomLeading
                        ),
                        style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: orbitSize, height: orbitSize)

                // Coral signal node at 9 o'clock
                ZStack {
                    Circle()
                        .stroke(
                            Color(red: 1.0, green: 0.42, blue: 0.341)
                                .opacity(flareActive ? 0.12 : 0.42),
                            lineWidth: max(1, strokeWidth * 0.35)
                        )
                        .frame(width: size * 0.22, height: size * 0.22)
                        .scaleEffect(flareActive ? 1.55 : 1.0)

                    Circle()
                        .fill(Color(red: 1.0, green: 0.42, blue: 0.341))
                        .frame(width: size * 0.14, height: size * 0.14)
                }
                .offset(x: -orbitSize * 0.5)
            }
            .rotationEffect(.degrees(sweepAngle))

            // Central beacon dot
            Circle()
                .fill(showBackdrop ? Color(red: 0.941, green: 0.965, blue: 0.988) : Color.primary)
                .frame(width: size * 0.18, height: size * 0.18)
                .scaleEffect(flareActive ? 1.16 : 1.0)
        }
        .frame(width: size, height: size)
        .scaleEffect(isHovered && !reduceMotion ? 1.05 : 1.0)
        .animation(reduceMotion ? nil : RadarMotion.snappyEaseOut, value: isHovered)
        .onHover { hovering in
            isHovered = hovering
            if hovering && !reduceMotion {
                triggerSweepPulse()
            }
        }
        .onAppear {
            if animated && !reduceMotion {
                triggerSweepPulse()
            }
        }
    }

    private func triggerSweepPulse() {
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.9)) {
            sweepAngle += 360
            flareActive = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(550))
            withAnimation(RadarMotion.snappyEaseOut) {
                flareActive = false
            }
        }
    }
}

enum OrbitPulseMenuBarIcon {
    @MainActor
    static let templateImage: NSImage = renderTemplateImage()

    @MainActor
    static func makeTemplateImage() -> NSImage {
        templateImage
    }

    @MainActor
    private static func renderTemplateImage() -> NSImage {
        let pointSize = NSSize(width: 18, height: 18)
        let pixelScale = 2
        let pixelWidth = Int(pointSize.width) * pixelScale
        let pixelHeight = Int(pointSize.height) * pixelScale

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return NSImage(size: pointSize)
        }
        rep.size = pointSize

        NSGraphicsContext.saveGraphicsState()
        if let context = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = context
            let center = NSPoint(x: pointSize.width / 2, y: pointSize.height / 2)
            let radius: CGFloat = 6.2

            NSColor.black.setStroke()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 180, clockwise: true)
            arc.lineWidth = 2.0
            arc.lineCapStyle = .round
            arc.stroke()

            NSColor.black.setFill()
            let dotRect = NSRect(x: center.x - 2.0, y: center.y - 2.0, width: 4.0, height: 4.0)
            NSBezierPath(ovalIn: dotRect).fill()

            let nodeCenter = NSPoint(x: center.x - radius, y: center.y)
            let nodeRect = NSRect(x: nodeCenter.x - 1.85, y: nodeCenter.y - 1.85, width: 3.7, height: 3.7)
            NSBezierPath(ovalIn: nodeRect).fill()
            context.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: pointSize)
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }
}

struct PingProgressRing: View {
    let task: TaskItem
    let now: Date
    var size: CGFloat = 16
    var invertedOnSelection: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var overdueBurst = false
    @State private var rippleProgress: CGFloat = 0
    @State private var rippleVisible = false

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    private var progress: Double {
        guard task.status.isActive else { return 1.0 }
        return min(1.0, max(0.06, task.silenceDuration(at: now) / nagIntervalSeconds))
    }

    private var isOverdue: Bool {
        task.isOverdue(at: now)
    }

    private var color: Color {
        if invertedOnSelection {
            return isOverdue ? Color(red: 1.0, green: 0.72, blue: 0.70) : .white
        }
        return palette.urgencyColor(for: task, at: now)
    }

    var body: some View {
        ZStack {
            if task.status == .done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: size))
                    .foregroundStyle(invertedOnSelection ? .white : palette.doneGreen)
                    .transition(.opacity.combined(with: .scale(scale: 0.80)))
            } else {
                if isOverdue {
                    Circle()
                        .stroke(color.opacity(overdueBurst ? 0.05 : 0.28), lineWidth: 1.4)
                        .frame(width: size, height: size)
                        .scaleEffect(overdueBurst && !reduceMotion ? 1.8 : 1.24)
                }

                if rippleVisible && !reduceMotion {
                    Circle()
                        .stroke(invertedOnSelection ? Color.white : palette.doneGreen, lineWidth: 2.0)
                        .frame(width: size, height: size)
                        .scaleEffect(0.85 + rippleProgress * 1.25)
                        .opacity(Double(1.0 - rippleProgress) * 0.85)

                    Circle()
                        .stroke(invertedOnSelection ? Color.white.opacity(0.6) : palette.activeBlue, lineWidth: 1.4)
                        .frame(width: size, height: size)
                        .scaleEffect(0.75 + rippleProgress * 0.85)
                        .opacity(Double(1.0 - rippleProgress) * 0.65)
                }

                Circle()
                    .stroke(color.opacity(invertedOnSelection ? 0.35 : 0.22), lineWidth: 2.2)
                    .frame(width: size, height: size)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: size, height: size)
                    .animation(reduceMotion ? nil : RadarMotion.ringSpring, value: progress)

                if isOverdue {
                    Circle()
                        .fill(color)
                        .frame(width: size * 0.40, height: size * 0.40)
                        .scaleEffect(overdueBurst && !reduceMotion ? 1.2 : 1.0)
                }
            }
        }
        .frame(width: size, height: size)
        .onChange(of: isOverdue) { wasOverdue, nowOverdue in
            guard !wasOverdue, nowOverdue, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.48)) {
                overdueBurst = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                overdueBurst = false
            }
        }
        .onChange(of: task.lastUpdatedAt) { oldVal, newVal in
            guard newVal > oldVal, !reduceMotion else { return }
            rippleProgress = 0
            rippleVisible = true
            withAnimation(.timingCurve(0.23, 1.0, 0.32, 1.0, duration: 0.52)) {
                rippleProgress = 1
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(550))
                rippleVisible = false
                rippleProgress = 0
            }
        }
    }
}

/// Shared tactile "Пнул" button with bouncy morph confirmation ("Пнул" → "✓ 4ч").
struct PingActionButton: View {
    var compact: Bool = false
    var fullWidth: Bool = false
    var invertedOnSelection: Bool = false
    let onPing: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var justPinged = false

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    var body: some View {
        Button {
            triggerPing()
        } label: {
            HStack(spacing: 4) {
                if justPinged {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    Text("4ч")
                        .transition(.opacity)
                } else {
                    if !compact {
                        Image(systemName: "bell.badge")
                            .font(.caption2)
                    }
                    Text("Пнул")
                }
            }
            .font(.caption2.weight(.semibold))
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, compact ? 8 : 9)
            .padding(.vertical, compact ? 3 : 4)
            .background(
                backgroundColor,
                in: RoundedRectangle(cornerRadius: compact ? 5 : 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 5 : 6)
                    .stroke(justPinged ? palette.doneGreen.opacity(0.55) : Color.clear, lineWidth: 1)
            )
            .foregroundStyle(foregroundColor)
            .scaleEffect(justPinged && !reduceMotion ? 1.04 : 1.0)
            .animation(reduceMotion ? nil : RadarMotion.bouncySpring, value: justPinged)
        }
        .buttonStyle(TactileButtonStyle())
    }

    private var backgroundColor: Color {
        if invertedOnSelection {
            return justPinged ? Color.white.opacity(0.36) : Color.white.opacity(0.24)
        }
        return justPinged ? palette.doneGreen.opacity(0.20) : palette.activeBlue.opacity(0.13)
    }

    private var foregroundColor: Color {
        if invertedOnSelection { return .white }
        return justPinged ? palette.doneGreen : palette.activeBlue
    }

    private func triggerPing() {
        onPing()
        guard !reduceMotion else { return }
        withAnimation(RadarMotion.bouncySpring) {
            justPinged = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            withAnimation(RadarMotion.snappyEaseOut) {
                justPinged = false
            }
        }
    }
}

struct CompleteActionButton: View {
    var compact: Bool = true
    var invertedOnSelection: Bool = false
    let onComplete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    var body: some View {
        Button(action: onComplete) {
            Image(systemName: "checkmark")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, compact ? 7 : 9)
                .padding(.vertical, compact ? 3 : 4)
                .background(
                    invertedOnSelection ? Color.white.opacity(0.20) : palette.subtleSurface,
                    in: RoundedRectangle(cornerRadius: compact ? 5 : 6)
                )
                .foregroundStyle(invertedOnSelection ? Color.white : Color.secondary)
        }
        .buttonStyle(TactileButtonStyle())
        .help("Отметить выполненной")
    }
}

struct AssigneeAvatarPill: View {
    let name: String
    var compact: Bool = false
    var invertedOnSelection: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private static let palette: [Color] = [
        Color(red: 0.16, green: 0.45, blue: 0.88),
        Color(red: 0.80, green: 0.36, blue: 0.14),
        Color(red: 0.42, green: 0.30, blue: 0.86),
        Color(red: 0.10, green: 0.56, blue: 0.44),
        Color(red: 0.74, green: 0.20, blue: 0.45)
    ]

    private var tint: Color {
        let sum = name.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return Self.palette[abs(sum) % Self.palette.count]
    }

    private var initials: String {
        let parts = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
        if parts.count >= 2 {
            return String(parts[0].prefix(1) + parts[1].prefix(1)).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }

    var body: some View {
        HStack(spacing: 5) {
            Text(initials)
                .font(.system(size: compact ? 8 : 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: compact ? 15 : 17, height: compact ? 15 : 17)
                .background(tint.gradient, in: Circle())

            Text(name)
                .font(compact ? .caption2.weight(.medium) : .caption.weight(.medium))
                .foregroundStyle(invertedOnSelection ? .white : .primary)
                .lineLimit(1)
        }
        .padding(.leading, 2)
        .padding(.trailing, 7)
        .padding(.vertical, 2)
        .background(
            invertedOnSelection ? Color.white.opacity(0.20) : tint.opacity(colorScheme == .dark ? 0.18 : 0.12),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .stroke(invertedOnSelection ? Color.white.opacity(0.32) : tint.opacity(0.28), lineWidth: 0.5)
        )
    }
}

/// Auto-expanding multiline text input with clean focus ring and full-box hit area.
struct ExpandingTextInput: View {
    let placeholder: String
    @Binding var text: String
    var minLines: Int = 2
    var maxLines: Int = 10
    var font: Font = .body
    var autoFocus: Bool = false
    var onSubmit: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }
    private var minHeight: CGFloat {
        max(20, CGFloat(minLines) * 19)
    }

    var body: some View {
        Group {
            if let onSubmit {
                textField
                    .onSubmit(onSubmit)
            } else {
                textField
            }
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    isFocused ? palette.activeBlue.opacity(0.85) : palette.hairlineBorder,
                    lineWidth: isFocused ? 1.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            isFocused = true
        }
        .animation(reduceMotion ? nil : RadarMotion.snappyEaseOut, value: isFocused)
        .onAppear {
            if autoFocus {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }

    private var textField: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(font)
            .lineLimit(minLines...maxLines)
            .fixedSize(horizontal: false, vertical: true)
            .focused($isFocused)
    }
}

struct PulseHeaderBar: View {
    @Bindable var store: TaskStore
    let onOpenPalette: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNamespace
    @State private var overdueBurst = false

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    var body: some View {
        HStack(spacing: 8) {
            pulsePill(
                id: "overdue",
                title: "Горит >4ч",
                value: "\(store.overdueCount)",
                accent: store.overdueCount > 0 ? palette.urgentRed : .secondary,
                isActive: store.selectedFilter == .overdue,
                pulsingDot: store.overdueCount > 0
            ) {
                let target: TaskFilter = (store.selectedFilter == .overdue) ? .active : .overdue
                if reduceMotion { store.selectedFilter = target }
                else { withAnimation(RadarMotion.pillSlide) { store.selectedFilter = target } }
            }

            if let soonest = store.soonestRemainingSeconds {
                pulsePill(
                    id: "soonest",
                    title: "До пинга",
                    value: formatDurationRu(soonest),
                    accent: soonest <= 3600 ? palette.warningAmber : palette.activeBlue,
                    isActive: false,
                    pulsingDot: false
                ) {
                    if reduceMotion { store.selectedFilter = .active }
                    else { withAnimation(RadarMotion.pillSlide) { store.selectedFilter = .active } }
                }
            }

            pulsePill(
                id: "active",
                title: "В работе",
                value: "\(store.activeCount)",
                accent: palette.activeBlue,
                isActive: store.selectedFilter == .active,
                pulsingDot: false
            ) {
                if reduceMotion { store.selectedFilter = .active }
                else { withAnimation(RadarMotion.pillSlide) { store.selectedFilter = .active } }
            }

            Spacer()

            Button {
                onOpenPalette()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "command")
                        .font(.caption2)
                    Text("K")
                        .font(.caption.weight(.semibold).monospaced())
                    Text("Команды")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.hairlineBorder, lineWidth: 1))
            }
            .buttonStyle(TactileButtonStyle())
            .help("Палитра команд (⌘K)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.hairlineBorder)
                .frame(height: 1)
        }
        .onChange(of: store.overdueCount) { oldCount, newCount in
            guard newCount > oldCount, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.45)) {
                overdueBurst = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(480))
                overdueBurst = false
            }
        }
    }

    private func pulsePill(
        id: String,
        title: String,
        value: String,
        accent: Color,
        isActive: Bool,
        pulsingDot: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    if pulsingDot {
                        Circle()
                            .stroke(accent.opacity(overdueBurst ? 0.06 : 0.32), lineWidth: 1.4)
                            .frame(width: 8, height: 8)
                            .scaleEffect(overdueBurst && !reduceMotion ? 2.1 : 1.35)
                    }
                    Circle()
                        .fill(accent)
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isActive ? accent : .primary)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background {
                if isActive {
                    Capsule()
                        .fill(accent.opacity(0.16))
                        .matchedGeometryEffect(id: "pulseActiveBg", in: pillNamespace)
                } else {
                    Capsule()
                        .fill(palette.subtleSurface)
                }
            }
            .overlay(
                Capsule()
                    .stroke(isActive ? accent.opacity(0.50) : palette.hairlineBorder, lineWidth: 1)
            )
        }
        .buttonStyle(TactileButtonStyle())
    }
}
