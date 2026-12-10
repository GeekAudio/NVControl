import NVControlCore
import SwiftUI

enum NVTheme {
    // Obsidian Studio Palette
    static let canvasBg = Color(red: 0.055, green: 0.067, blue: 0.082)        // #0E1115
    static let sidebarBg = Color(red: 0.071, green: 0.086, blue: 0.106)       // #12161B
    static let surface = Color(red: 0.094, green: 0.114, blue: 0.141)         // #181D24
    static let surfaceElevated = Color(red: 0.122, green: 0.149, blue: 0.184) // #1F262F
    static let hairline = Color.white.opacity(0.08)
    static let topRim = Color.white.opacity(0.11)

    // Accents
    static let emerald = Color(red: 0.463, green: 0.725, blue: 0.0)           // #76B900
    static let emeraldBright = Color(red: 0.61, green: 0.91, blue: 0.16)      // #9BE829
    static let emeraldSoft = Color(red: 0.463, green: 0.725, blue: 0.0).opacity(0.16)
    static let cyan = Color(red: 0.18, green: 0.78, blue: 0.94)
    static let violet = Color(red: 0.58, green: 0.48, blue: 0.98)
    static let amber = Color(red: 0.96, green: 0.66, blue: 0.16)
    static let danger = Color(red: 0.94, green: 0.30, blue: 0.30)

    static let textPrimary = Color.white.opacity(0.94)
    static let textSecondary = Color.white.opacity(0.58)
    static let textTertiary = Color.white.opacity(0.38)
}

struct ProCard<Content: View>: View {
    var padding: CGFloat = 18
    var highlightColor: Color? = nil
    let content: Content

    init(padding: CGFloat = 18, highlightColor: Color? = nil, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.highlightColor = highlightColor
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(NVTheme.surface)
                    if let highlightColor {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [highlightColor.opacity(0.12), Color.clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                highlightColor?.opacity(0.45) ?? NVTheme.topRim,
                                highlightColor?.opacity(0.18) ?? NVTheme.hairline
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 4)
    }
}

struct ProGroupCard<Content: View>: View {
    let title: String
    let icon: String
    var accent: Color = NVTheme.emerald
    let content: Content

    init(title: String, icon: String, accent: Color = NVTheme.emerald, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.accent = accent
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 24, height: 24)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NVTheme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 2)

            ProCard(padding: 0) {
                content
            }
        }
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.75))
    }
}

struct EffectTag: View {
    let effect: SettingEffect
    let l10n: L10n

    var color: Color {
        switch effect {
        case .relaunchApp: return NVTheme.textSecondary
        case .relogin: return NVTheme.cyan
        case .reboot: return NVTheme.amber
        }
    }

    var body: some View {
        Text(l10n.effectLabel(effect))
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct ProPillSelector: View {
    let options: [(id: String, label: String)]
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.id) { opt in
                let active = selection == opt.id
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selection = opt.id
                    }
                } label: {
                    Text(opt.label)
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? Color.black : NVTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(active ? NVTheme.emeraldBright : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(NVTheme.canvasBg.opacity(0.85), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(NVTheme.hairline, lineWidth: 1)
        )
    }
}

struct RadialGaugeView: View {
    let title: String
    let valueText: String
    let unitText: String
    let subText: String
    let progress: Double
    let gradient: [Color]
    var size: CGFloat = 112

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Canvas { ctx, sz in
                    let center = CGPoint(x: sz.width / 2, y: sz.height / 2)
                    let radius = min(sz.width, sz.height) / 2 - 9
                    let startDeg: Double = 135
                    let sweepDeg: Double = 270
                    let clamped = min(max(progress, 0.0), 1.0)

                    var bg = Path()
                    bg.addArc(
                        center: center,
                        radius: radius,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(startDeg + sweepDeg),
                        clockwise: false
                    )
                    ctx.stroke(
                        bg,
                        with: .color(Color.white.opacity(0.08)),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round)
                    )

                    if clamped > 0.005 {
                        var fg = Path()
                        fg.addArc(
                            center: center,
                            radius: radius,
                            startAngle: .degrees(startDeg),
                            endAngle: .degrees(startDeg + sweepDeg * clamped),
                            clockwise: false
                        )
                        ctx.stroke(
                            fg,
                            with: .conicGradient(
                                Gradient(colors: gradient),
                                center: center,
                                angle: .degrees(startDeg)
                            ),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round)
                        )
                    }
                }
                .frame(width: size, height: size)

                VStack(spacing: 1) {
                    Text(valueText)
                        .font(.system(size: size * 0.22, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(unitText)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                .offset(y: 2)
            }

            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NVTheme.textPrimary)
                Text(subText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(NVTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct SmoothAreaChart: View {
    let values: [Double]
    let minVal: Double
    let maxVal: Double
    let color: Color
    let unit: String

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Canvas { ctx, size in
                let topPad: CGFloat = 10
                let botPad: CGFloat = 8
                let usableH = max(size.height - topPad - botPad, 10)

                // Horizontal grid lines
                for frac in [0.0, 0.5, 1.0] {
                    let y = topPad + CGFloat(frac) * usableH
                    var grid = Path()
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(
                        grid,
                        with: .color(Color.white.opacity(0.06)),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 4])
                    )
                }

                guard values.count >= 2 else { return }
                let span = max(maxVal - minVal, 1.0)
                let stepX = size.width / CGFloat(max(values.count - 1, 1))

                let pts: [CGPoint] = values.enumerated().map { idx, val in
                    let x = CGFloat(idx) * stepX
                    let norm = min(max((val - minVal) / span, 0), 1)
                    let y = topPad + (1 - CGFloat(norm)) * usableH
                    return CGPoint(x: x, y: y)
                }

                var curve = Path()
                curve.move(to: pts[0])
                for i in 1..<pts.count {
                    let prev = pts[i - 1]
                    let curr = pts[i]
                    let midX = (prev.x + curr.x) / 2
                    curve.addCurve(
                        to: curr,
                        control1: CGPoint(x: midX, y: prev.y),
                        control2: CGPoint(x: midX, y: curr.y)
                    )
                }

                var area = curve
                area.addLine(to: CGPoint(x: pts.last!.x, y: size.height))
                area.addLine(to: CGPoint(x: pts.first!.x, y: size.height))
                area.closeSubpath()

                ctx.fill(
                    area,
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(0.32), color.opacity(0.01)]),
                        startPoint: CGPoint(x: 0, y: topPad),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
                ctx.stroke(curve, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                if let last = pts.last {
                    let glowRect = CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)
                    ctx.fill(Path(ellipseIn: glowRect), with: .color(color.opacity(0.3)))
                    let dotRect = CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(color))
                }
            }
            .frame(height: 112)

            if let latest = values.last {
                Text(String(format: "%.0f %@", latest, unit))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(color)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(NVTheme.canvasBg.opacity(0.85), in: Capsule())
                    .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.75))
                    .padding(4)
            }
        }
    }
}

struct CapacityMeterBar: View {
    let title: String
    let valueLabel: String
    let fraction: Double
    let peakFraction: Double?
    let colors: [Color]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(NVTheme.textSecondary)
                Spacer()
                Text(valueLabel)
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(NVTheme.textPrimary)
            }

            GeometryReader { geo in
                let w = geo.size.width
                let fillW = max(min(fraction, 1.0), 0.0) * w
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(fillW, fraction > 0 ? 6 : 0))
                    if let peak = peakFraction, peak > 0.02 {
                        Rectangle()
                            .fill(Color.white.opacity(0.65))
                            .frame(width: 2, height: 10)
                            .offset(x: min(max(peak, 0), 1) * w - 1)
                    }
                }
            }
            .frame(height: 8)
        }
    }
}
