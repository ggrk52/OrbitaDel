import SwiftUI
import TaskRadarCore

struct PingProgressRing: View {
    let task: TaskItem
    let now: Date
    var size: CGFloat = 16

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var progress: Double {
        guard task.status.isActive else { return 1.0 }
        return min(1.0, max(0.06, task.silenceDuration(at: now) / nagIntervalSeconds))
    }

    private var color: Color {
        RadarPalette.urgencyColor(for: task, at: now)
    }

    var body: some View {
        ZStack {
            if task.status == .done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: size))
                    .foregroundStyle(RadarPalette.doneGreen)
            } else {
                Circle()
                    .stroke(color.opacity(0.22), lineWidth: 2.2)
                    .frame(width: size, height: size)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: size, height: size)
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 1.0),
                        value: progress
                    )

                if task.isOverdue(at: now) {
                    Circle()
                        .fill(RadarPalette.urgentRed)
                        .frame(width: size * 0.38, height: size * 0.38)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct AssigneeAvatarPill: View {
    let name: String
    var compact: Bool = false

    private static let palette: [Color] = [
        Color(red: 0.24, green: 0.56, blue: 0.98),
        Color(red: 0.90, green: 0.45, blue: 0.22),
        Color(red: 0.54, green: 0.42, blue: 0.95),
        Color(red: 0.16, green: 0.68, blue: 0.55),
        Color(red: 0.85, green: 0.32, blue: 0.56)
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
                .lineLimit(1)
        }
        .padding(.leading, 2)
        .padding(.trailing, 7)
        .padding(.vertical, 2)
        .background(tint.opacity(0.14), in: Capsule())
        .overlay(Capsule().stroke(tint.opacity(0.25), lineWidth: 0.5))
    }
}

struct PulseHeaderBar: View {
    @Bindable var store: TaskStore
    let onOpenPalette: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    var body: some View {
        HStack(spacing: 8) {
            pulsePill(
                title: "Горит >4ч",
                value: "\(store.overdueCount)",
                accent: store.overdueCount > 0 ? RadarPalette.urgentRed : .secondary,
                isActive: store.selectedFilter == .overdue
            ) {
                store.selectedFilter = (store.selectedFilter == .overdue) ? .active : .overdue
            }

            if let soonest = store.soonestRemainingSeconds {
                pulsePill(
                    title: "До пинга",
                    value: formatDurationRu(soonest),
                    accent: soonest <= 3600 ? RadarPalette.warningAmber : RadarPalette.activeBlue,
                    isActive: false
                ) {
                    store.selectedFilter = .active
                }
            }

            pulsePill(
                title: "В работе",
                value: "\(store.activeCount)",
                accent: RadarPalette.activeBlue,
                isActive: store.selectedFilter == .active
            ) {
                store.selectedFilter = .active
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
    }

    private func pulsePill(
        title: String,
        value: String,
        accent: Color,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isActive ? accent : .primary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                isActive ? accent.opacity(0.14) : palette.subtleSurface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isActive ? accent.opacity(0.45) : palette.hairlineBorder, lineWidth: 1)
            )
        }
        .buttonStyle(TactileButtonStyle())
    }
}
