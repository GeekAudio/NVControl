import NVControlCore
import SwiftUI

struct DashboardView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                gpuHeroCard
                telemetryGrid
                presetsSection
                healthAndClocksRow
            }
            .padding(20)
        }
    }

    private var gpuHeroCard: some View {
        NVCard {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [NVTheme.accent, NVTheme.accent.opacity(0.65)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 56, height: 56)
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(viewModel.gpuInfo.name)
                            .font(.title2.weight(.bold))
                        StatusPill(text: viewModel.gpuInfo.architecture.rawValue, color: NVTheme.accent)
                        if let ps = viewModel.smi.pstate {
                            StatusPill(text: ps, color: NVTheme.cyan)
                        }
                    }

                    HStack(spacing: 14) {
                        Label("\(viewModel.gpuInfo.recommendedVramMB) MB Metal Working Set", systemImage: "memorychip")
                        if let limit = viewModel.smi.powerLimitEnforcedW {
                            Label(String(format: "%.0f W TGP", limit), systemImage: "bolt.circle")
                        }
                        if viewModel.kernel.tgpPresent {
                            Label(
                                viewModel.kernel.tgpStateOn ? "TGP Boost Active (\(viewModel.kernel.tgpOnAC ? "AC" : "Bat"))" : "TGP Idle",
                                systemImage: "flame"
                            )
                        }
                        if let nvrm = viewModel.loadedKexts.first(where: { $0.bundleId == "com.nullmoth.NVRM" }) {
                            Label("NVRM \(nvrm.uuid.prefix(8))", systemImage: "shippingbox")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    if viewModel.kernel.surfaceGpuTimeouts == 0 && viewModel.kernel.refusedWiredAllocs == 0 {
                        StatusPill(text: "Driver Healthy", color: NVTheme.accent, icon: "checkmark.seal.fill")
                    } else {
                        StatusPill(text: "Check Health", color: .orange, icon: "exclamationmark.triangle.fill")
                    }
                    if !viewModel.smi.available {
                        Text(viewModel.smiPath == nil ? "nvmtl-smi not found" : "Waiting for RUSD telemetry…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var telemetryGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            metricCard(
                title: "GPU Temp",
                value: viewModel.smi.temperatureC.map { String(format: "%.1f °C", $0) } ?? "—",
                sub: viewModel.smi.fanRPM.map { $0 > 0 ? "Fan \($0) RPM" : "Fan 0 RPM / EC" } ?? "RUSD Thermal",
                values: viewModel.history.map(\.tempC),
                minVal: 25,
                maxVal: 95,
                color: (viewModel.smi.temperatureC ?? 0) >= 82 ? .orange : NVTheme.accent
            )

            metricCard(
                title: "Power Draw",
                value: viewModel.smi.powerW.map { String(format: "%.1f W", $0) } ?? "—",
                sub: viewModel.smi.powerLimitEnforcedW.map { String(format: "Limit %.0f W", $0) } ?? "Instant Power",
                values: viewModel.history.map(\.powerW),
                minVal: 0,
                maxVal: max(viewModel.smi.powerLimitEnforcedW ?? 115, 40),
                color: NVTheme.cyan
            )

            metricCard(
                title: "GPU Load",
                value: viewModel.smi.gpuUtilPct.map { "\($0)%" } ?? "—",
                sub: viewModel.smi.memoryUtilPct.map { "Mem \($0)% · Enc \(viewModel.smi.nvencUtilPct ?? 0)% · Dec \(viewModel.smi.nvdecUtilPct ?? 0)%" } ?? "Utilization",
                values: viewModel.history.map(\.gpuUtilPct),
                minVal: 0,
                maxVal: 100,
                color: NVTheme.violet
            )

            metricCard(
                title: "NVRM Wired RAM",
                value: String(format: "%.0f MiB", viewModel.kernel.wiredMiB),
                sub: viewModel.kernel.capWiredMiB > 0
                    ? String(format: "Peak %.0f / Cap %.0f MiB", viewModel.kernel.peakWiredMiB, viewModel.kernel.capWiredMiB)
                    : String(format: "Swap %.0f MiB", viewModel.kernel.swapUsedMB),
                values: viewModel.history.map(\.wiredMiB),
                minVal: 0,
                maxVal: max(viewModel.kernel.capWiredMiB, max(viewModel.kernel.peakWiredMiB * 1.3, 1024)),
                color: .blue
            )
        }
    }

    private func metricCard(
        title: String,
        value: String,
        sub: String,
        values: [Double],
        minVal: Double,
        maxVal: Double,
        color: Color
    ) -> some View {
        NVCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(color)
                SparklineChart(values: values, minVal: minVal, maxVal: maxVal, color: color, unit: "")
                Text(sub)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Quick Performance Presets",
                subtitle: "Apply curated driver profiles cleanly inside the preserved user settings block",
                icon: "wand.and.stars"
            )

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(viewModel.presets) { preset in
                    let active = viewModel.matchesPreset(preset)
                    Button {
                        viewModel.applyPreset(preset)
                    } label: {
                        NVCard {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: preset.icon)
                                    .font(.title3)
                                    .foregroundStyle(active ? .white : NVTheme.accent)
                                    .frame(width: 36, height: 36)
                                    .background(active ? NVTheme.accent : NVTheme.accentSoft, in: RoundedRectangle(cornerRadius: 9))
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(preset.name)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if active {
                                            StatusPill(text: "Active", color: NVTheme.accent)
                                        }
                                    }
                                    Text(preset.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var healthAndClocksRow: some View {
        HStack(alignment: .top, spacing: 12) {
            NVCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Clocks & Throttle State")
                        .font(.callout.weight(.semibold))
                    Divider()
                    statRow("Graphics Clock", viewModel.smi.graphicsClockMHz.map { "\($0) MHz" } ?? "—")
                    statRow("Memory Clock", viewModel.smi.memoryClockMHz.map { "\($0) MHz" } ?? "—")
                    statRow("Video Engine Clock", viewModel.smi.videoClockMHz.map { "\($0) MHz" } ?? "—")
                    statRow("SM Clock", viewModel.smi.smClockMHz.map { "\($0) MHz" } ?? "—")

                    HStack(alignment: .top) {
                        Text("Throttle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        let reasons = viewModel.smi.decodedThrottleReasons
                        if reasons.isEmpty {
                            StatusPill(text: viewModel.smi.available ? "None" : "—", color: NVTheme.accent)
                        } else {
                            HStack(spacing: 4) {
                                ForEach(reasons.prefix(3)) { reason in
                                    StatusPill(text: reason.label, color: reason.isWarning ? .orange : .secondary)
                                }
                            }
                        }
                    }
                }
            }

            NVCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Compositor & Kernel Health")
                        .font(.callout.weight(.semibold))
                    Divider()
                    statRow("VRAM Mapped / Budget", String(format: "%.0f / %.0f MiB", viewModel.kernel.vramMappedMiB, viewModel.kernel.vramBudgetMiB))
                    statRow("Avg / Max Display Flip", String(format: "%.0f µs / %llu µs", viewModel.kernel.avgFlipUs, viewModel.kernel.flipUsMax))
                    statRow("Surface GPU Timeouts", "\(viewModel.kernel.surfaceGpuTimeouts) (waits: \(viewModel.kernel.surfaceGpuWaits))")
                    statRow("Wired RAM Refused", "\(viewModel.kernel.refusedWiredAllocs)")
                    statRow("macOS Swap Used", String(format: "%.1f MiB", viewModel.kernel.swapUsedMB))
                }
            }
        }
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.monospacedDigit().weight(.medium))
        }
    }
}
