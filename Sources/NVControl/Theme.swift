import NVControlCore
import SwiftUI

enum NVTheme {
    static let accent = Color(red: 0.463, green: 0.725, blue: 0.0) // #76B900
    static let accentSoft = Color(red: 0.463, green: 0.725, blue: 0.0).opacity(0.14)
    static let warning = Color.orange
    static let danger = Color.red
    static let cyan = Color(red: 0.16, green: 0.72, blue: 0.88)
    static let violet = Color(red: 0.62, green: 0.46, blue: 0.96)
    static let cardRadius: CGFloat = 12
}

struct NVCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: NVTheme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: NVTheme.cardRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: Capsule())
    }
}

struct EffectBadge: View {
    let effect: SettingEffect

    var color: Color {
        switch effect {
        case .relaunchApp: return .secondary
        case .relogin: return .blue
        case .reboot: return .orange
        }
    }

    var body: some View {
        Text(effect.rawValue)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

struct SparklineChart: View {
    let values: [Double]
    let minVal: Double
    let maxVal: Double
    let color: Color
    let unit: String

    var body: some View {
        Canvas { ctx, size in
            guard values.count >= 2 else { return }
            let span = max(maxVal - minVal, 1.0)
            let stepX = size.width / CGFloat(max(values.count - 1, 1))

            var line = Path()
            for (idx, val) in values.enumerated() {
                let x = CGFloat(idx) * stepX
                let clamped = min(max((val - minVal) / span, 0), 1)
                let y = size.height - CGFloat(clamped) * (size.height - 4) - 2
                if idx == 0 {
                    line.move(to: CGPoint(x: x, y: y))
                } else {
                    line.addLine(to: CGPoint(x: x, y: y))
                }
            }

            var fill = line
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()

            ctx.fill(
                fill,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.28), color.opacity(0.02)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 44)
    }
}

struct SectionHeaderView: View {
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(NVTheme.accent)
                .frame(width: 32, height: 32)
                .background(NVTheme.accentSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}
