import AppKit
import NVControlCore
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var viewModel: AppViewModel
    let onOpenMain: () -> Void
    let onQuit: () -> Void

    private var l: L10n { viewModel.l10n }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(viewModel.gpuInfo.name.replacingOccurrences(of: "NVIDIA GeForce ", with: ""))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(NVTheme.textPrimary)
                        .lineLimit(1)
                    Text(l.archLabel(viewModel.gpuInfo.architecture))
                        .font(.system(size: 10.5))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer()
                if let ps = viewModel.smi.pstate {
                    StatusPill(text: ps, color: NVTheme.emeraldBright)
                }
            }

            // Dual mini radial gauges
            HStack(spacing: 10) {
                let temp = viewModel.smi.temperatureC ?? 0
                RadialGaugeView(
                    title: l.t("Nhiệt độ", "Temp"),
                    valueText: viewModel.smi.temperatureC.map { String(format: "%.0f°", $0) } ?? "—",
                    unitText: "°C",
                    subText: viewModel.smi.powerW.map { String(format: "%.1f W", $0) } ?? "—",
                    progress: min(max((temp - 20) / 75.0, 0), 1),
                    gradient: [NVTheme.emerald, NVTheme.emeraldBright, NVTheme.amber],
                    size: 86
                )

                Rectangle().fill(NVTheme.hairline).frame(width: 1, height: 84)

                let util = Double(viewModel.smi.gpuUtilPct ?? 0)
                RadialGaugeView(
                    title: l.t("Tải GPU", "GPU Load"),
                    valueText: viewModel.smi.gpuUtilPct.map { "\($0)" } ?? "—",
                    unitText: "%",
                    subText: viewModel.smi.graphicsClockMHz.map { "\($0) MHz" } ?? "—",
                    progress: min(max(util / 100.0, 0), 1),
                    gradient: [NVTheme.violet, NVTheme.cyan],
                    size: 86
                )
            }
            .padding(.vertical, 8)
            .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))

            // Compact memory bars
            VStack(spacing: 8) {
                let wiredCap = max(viewModel.kernel.capWiredMiB, 1024)
                CapacityMeterBar(
                    title: l.t("RAM Wired NVRM", "NVRM Wired RAM"),
                    valueLabel: String(format: "%.0f / %.0f MiB", viewModel.kernel.wiredMiB, wiredCap),
                    fraction: viewModel.kernel.wiredMiB / wiredCap,
                    peakFraction: viewModel.kernel.peakWiredMiB / wiredCap,
                    colors: [NVTheme.emerald, NVTheme.emeraldBright]
                )
                HStack {
                    Text(l.t("Swap hệ thống", "System Swap"))
                        .font(.system(size: 11))
                        .foregroundStyle(NVTheme.textSecondary)
                    Spacer()
                    Text(String(format: "%.1f MiB", viewModel.kernel.swapUsedMB))
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(viewModel.kernel.swapUsedMB > 128 ? NVTheme.amber : NVTheme.emeraldBright)
                }
            }
            .padding(11)
            .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))

            // Quick Presets
            VStack(alignment: .leading, spacing: 6) {
                Text(l.t("Cấu hình nhanh", "Quick Presets"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(NVTheme.textSecondary)
                HStack(spacing: 6) {
                    ForEach(viewModel.presets.prefix(3)) { preset in
                        let active = viewModel.matchesPreset(preset)
                        Button {
                            viewModel.applyPreset(preset)
                            onOpenMain()
                        } label: {
                            Text(shortPresetLabel(preset))
                                .font(.system(size: 11, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? Color.black : NVTheme.textPrimary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(active ? NVTheme.emeraldBright : NVTheme.surfaceElevated)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Rectangle().fill(NVTheme.hairline).frame(height: 1)

            HStack {
                Button(action: onOpenMain) {
                    Text(l.t("Mở bảng điều khiển…", "Open NVControl…"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(NVTheme.emeraldBright, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                Spacer()
                Button(l.t("Thoát", "Quit"), action: onQuit)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(NVTheme.textSecondary)
            }
        }
        .padding(15)
        .frame(width: 340)
        .background(NVTheme.canvasBg)
        .preferredColorScheme(.dark)
    }

    private func shortPresetLabel(_ preset: PerformancePreset) -> String {
        switch preset.id {
        case "balanced-apps": return l.t("Cân bằng", "Balanced")
        case "max-gaming": return l.t("Chơi game", "Gaming")
        case "low-latency": return l.t("Độ trễ thấp", "Low Lag")
        default: return l.presetName(preset)
        }
    }
}
