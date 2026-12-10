import NVControlCore
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var viewModel: AppViewModel
    let onOpenMain: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "cpu.fill")
                    .foregroundStyle(NVTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(viewModel.gpuInfo.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(viewModel.gpuInfo.architecture.rawValue)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let ps = viewModel.smi.pstate {
                    StatusPill(text: ps, color: NVTheme.accent)
                }
            }

            Divider()

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                miniMetric(
                    title: "Temp",
                    value: viewModel.smi.temperatureC.map { String(format: "%.1f °C", $0) } ?? "—",
                    color: (viewModel.smi.temperatureC ?? 0) >= 82 ? .orange : NVTheme.accent
                )
                miniMetric(
                    title: "Power",
                    value: viewModel.smi.powerW.map { String(format: "%.1f W", $0) } ?? "—",
                    color: NVTheme.cyan
                )
                miniMetric(
                    title: "GPU Load",
                    value: viewModel.smi.gpuUtilPct.map { "\($0)%" } ?? "—",
                    color: NVTheme.violet
                )
                miniMetric(
                    title: "Clocks",
                    value: viewModel.smi.graphicsClockMHz.map { "\($0) MHz" } ?? "—",
                    color: .primary
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Kernel Wired RAM")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.0f / %.0f MiB", viewModel.kernel.wiredMiB, viewModel.kernel.capWiredMiB))
                        .font(.caption2.monospacedDigit())
                }
                if viewModel.kernel.capWiredMiB > 0 {
                    ProgressView(value: min(viewModel.kernel.wiredMiB / viewModel.kernel.capWiredMiB, 1.0))
                        .tint(NVTheme.accent)
                }
                HStack {
                    Text("Swap Used")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f MiB", viewModel.kernel.swapUsedMB))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(viewModel.kernel.swapUsedMB > 256 ? .orange : .secondary)
                }
            }
            .padding(8)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 6) {
                Text("Quick Presets")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(viewModel.presets.prefix(3)) { preset in
                        Button {
                            viewModel.applyPreset(preset)
                            onOpenMain()
                        } label: {
                            Text(preset.name.replacingOccurrences(of: "Competitive ", with: ""))
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(viewModel.matchesPreset(preset) ? NVTheme.accent : .secondary)
                    }
                }
            }

            Divider()

            HStack {
                Button("Open NVControl…", action: onOpenMain)
                    .buttonStyle(.borderedProminent)
                    .tint(NVTheme.accent)
                Spacer()
                Button("Quit", action: onQuit)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func miniMetric(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.callout, design: .rounded).monospacedDigit().weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }
}
