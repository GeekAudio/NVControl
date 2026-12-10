import NVControlCore
import SwiftUI

struct DashboardView: View {
    @Bindable var viewModel: AppViewModel
    private var l: L10n { viewModel.l10n }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                gpuHeroCard
                gaugesRow
                liveChartAndMemoryRow
                presetsSection
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, viewModel.hasPendingChanges ? 84 : 24)
        }
    }

    // MARK: - Hero GPU Card

    private var gpuHeroCard: some View {
        ProCard(padding: 20, highlightColor: NVTheme.emerald) {
            HStack(alignment: .center, spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: NVTheme.emerald.opacity(0.35), radius: 12, x: 0, y: 4)

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Text(viewModel.gpuInfo.name)
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(NVTheme.textPrimary)
                        StatusPill(text: l.archLabel(viewModel.gpuInfo.architecture), color: NVTheme.emeraldBright)
                        if let ps = viewModel.smi.pstate {
                            StatusPill(text: ps, color: NVTheme.cyan)
                        }
                    }

                    HStack(spacing: 16) {
                        heroSpec("memorychip", "\(viewModel.gpuInfo.recommendedVramMB) MB VRAM")
                        if let limit = viewModel.smi.powerLimitEnforcedW {
                            heroSpec("bolt.fill", String(format: "%.0f W TGP", limit))
                        }
                        if viewModel.kernel.tgpPresent {
                            heroSpec(
                                "flame.fill",
                                viewModel.kernel.tgpStateOn
                                    ? l.t("TGP Boost Bật (\(viewModel.kernel.tgpOnAC ? "Nguồn AC" : "Pin"))",
                                          "TGP Boost On (\(viewModel.kernel.tgpOnAC ? "AC" : "Battery"))")
                                    : l.t("TGP Chờ", "TGP Idle")
                            )
                        }
                        if let nvrm = viewModel.loadedKexts.first(where: { $0.bundleId == "com.nullmoth.NVRM" }) {
                            heroSpec("shippingbox.fill", "NVRM \(nvrm.uuid.prefix(8))")
                        }
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    let healthy = viewModel.kernel.surfaceGpuTimeouts == 0 && viewModel.kernel.refusedWiredAllocs == 0
                    StatusPill(
                        text: healthy ? l.t("Driver ổn định", "Driver Healthy") : l.t("Cần kiểm tra", "Check Health"),
                        color: healthy ? NVTheme.emeraldBright : NVTheme.amber,
                        icon: healthy ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                    )
                    if !viewModel.smi.available {
                        Text(viewModel.smiPath == nil
                             ? l.t("Chưa có nvmtl-smi", "nvmtl-smi missing")
                             : l.t("Đang đồng bộ cảm biến RUSD…", "Syncing RUSD telemetry…"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(NVTheme.textTertiary)
                    } else {
                        Text(l.t("Đang cập nhật trực tiếp", "Live RUSD Telemetry"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                }
            }
        }
    }

    private func heroSpec(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundStyle(NVTheme.emeraldBright.opacity(0.85))
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(NVTheme.textSecondary)
        }
    }

    // MARK: - 3 Pro Radial Arc Gauges

    private var gaugesRow: some View {
        ProCard(padding: 20) {
            HStack(spacing: 12) {
                let temp = viewModel.smi.temperatureC ?? 0
                let tempColors: [Color] = temp >= 82
                    ? [NVTheme.amber, NVTheme.danger]
                    : [NVTheme.emerald, NVTheme.emeraldBright, NVTheme.amber]
                RadialGaugeView(
                    title: l.t("Nhiệt độ GPU", "GPU Temperature"),
                    valueText: viewModel.smi.temperatureC.map { String(format: "%.0f°", $0) } ?? "—",
                    unitText: "°C",
                    subText: viewModel.smi.fanRPM.map { $0 > 0 ? l.t("Quạt \($0) RPM", "Fan \($0) RPM") : l.t("Quạt 0 RPM / EC", "Fan 0 RPM / EC") } ?? l.t("Cảm biến RUSD", "RUSD Thermal"),
                    progress: min(max((temp - 20) / 75.0, 0), 1),
                    gradient: tempColors
                )

                verticalDivider

                let power = viewModel.smi.powerW ?? 0
                let limit = max(viewModel.smi.powerLimitEnforcedW ?? 105.0, 30.0)
                RadialGaugeView(
                    title: l.t("Công suất điện", "Power Draw"),
                    valueText: viewModel.smi.powerW.map { String(format: "%.1f", $0) } ?? "—",
                    unitText: String(format: "/ %.0f W", limit),
                    subText: viewModel.smi.pstate.map { l.t("Trạng thái \($0)", "P-State \($0)") } ?? l.t("Điện năng tức thời", "Instant Power"),
                    progress: min(max(power / limit, 0), 1),
                    gradient: [NVTheme.cyan, NVTheme.emeraldBright]
                )

                verticalDivider

                let util = Double(viewModel.smi.gpuUtilPct ?? 0)
                RadialGaugeView(
                    title: l.t("Tải nhân GPU", "GPU Core Load"),
                    valueText: viewModel.smi.gpuUtilPct.map { "\($0)" } ?? "—",
                    unitText: "%",
                    subText: viewModel.smi.graphicsClockMHz.map { "\($0) MHz · Mem \(viewModel.smi.memoryUtilPct ?? 0)%" } ?? l.t("Mức sử dụng", "Utilization"),
                    progress: min(max(util / 100.0, 0), 1),
                    gradient: [NVTheme.violet, NVTheme.cyan]
                )

                verticalDivider

                // Compact Clocks & Media Engines column
                VStack(alignment: .leading, spacing: 9) {
                    Text(l.t("Xung nhịp & Bộ mã hóa", "Clocks & Engines"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)

                    compactKV(l.t("Nhân đồ họa", "Graphics"), viewModel.smi.graphicsClockMHz.map { "\($0) MHz" } ?? "—", NVTheme.emeraldBright)
                    compactKV(l.t("Bộ nhớ VRAM", "Memory"), viewModel.smi.memoryClockMHz.map { "\($0) MHz" } ?? "—", NVTheme.cyan)
                    compactKV("NVENC / NVDEC", "\(viewModel.smi.nvencUtilPct ?? 0)% / \(viewModel.smi.nvdecUtilPct ?? 0)%", NVTheme.violet)

                    HStack(spacing: 4) {
                        let reasons = viewModel.smi.decodedThrottleReasons
                        if reasons.isEmpty {
                            StatusPill(text: viewModel.smi.available ? l.t("Không nghẽn", "No Throttle") : "—", color: NVTheme.emeraldBright)
                        } else {
                            ForEach(reasons.prefix(2)) { r in
                                StatusPill(text: r.label, color: r.isWarning ? NVTheme.amber : NVTheme.textSecondary)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
            }
        }
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(NVTheme.hairline)
            .frame(width: 1, height: 110)
    }

    private func compactKV(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(NVTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
        }
    }

    // MARK: - Smooth Area Chart + Memory & Compositor Health

    private var liveChartAndMemoryRow: some View {
        HStack(alignment: .top, spacing: 14) {
            ProCard(padding: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(l.t("Biểu đồ thời gian thực", "Live Telemetry History"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NVTheme.textPrimary)
                        Spacer()
                        ProPillSelector(
                            options: [
                                ("temp", l.t("Nhiệt", "Temp")),
                                ("power", l.t("Điện", "Power")),
                                ("util", "GPU %"),
                                ("wired", "Wired")
                            ],
                            selection: Binding(
                                get: { viewModel.selectedChart.rawValue },
                                set: { viewModel.selectedChart = ChartMetric(rawValue: $0) ?? .temp }
                            )
                        )
                    }

                    switch viewModel.selectedChart {
                    case .temp:
                        SmoothAreaChart(values: viewModel.history.map(\.tempC), minVal: 25, maxVal: 95, color: NVTheme.emeraldBright, unit: "°C")
                    case .power:
                        SmoothAreaChart(values: viewModel.history.map(\.powerW), minVal: 0, maxVal: max(viewModel.smi.powerLimitEnforcedW ?? 110, 40), color: NVTheme.cyan, unit: "W")
                    case .util:
                        SmoothAreaChart(values: viewModel.history.map(\.gpuUtilPct), minVal: 0, maxVal: 100, color: NVTheme.violet, unit: "%")
                    case .wired:
                        SmoothAreaChart(values: viewModel.history.map(\.wiredMiB), minVal: 0, maxVal: max(viewModel.kernel.capWiredMiB, 1024), color: NVTheme.amber, unit: "MiB")
                    }
                }
            }
            .frame(maxWidth: .infinity)

            ProCard(padding: 18) {
                VStack(alignment: .leading, spacing: 13) {
                    Text(l.t("Bộ nhớ & Sức khỏe Kernel", "Memory & Kernel Health"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)

                    let vramCap = max(viewModel.kernel.vramBudgetMiB, Double(max(viewModel.gpuInfo.recommendedVramMB, 1024)))
                    CapacityMeterBar(
                        title: l.t("VRAM đã ánh xạ (NVRMFB)", "Mapped VRAM (NVRMFB)"),
                        valueLabel: String(format: "%.0f / %.0f MiB", viewModel.kernel.vramMappedMiB, vramCap),
                        fraction: viewModel.kernel.vramMappedMiB / vramCap,
                        peakFraction: nil,
                        colors: [NVTheme.cyan, NVTheme.emeraldBright]
                    )

                    let wiredCap = max(viewModel.kernel.capWiredMiB, 1024)
                    CapacityMeterBar(
                        title: l.t("RAM Wired của NVRM (đỉnh màu trắng)", "NVRM Wired RAM (white = peak)"),
                        valueLabel: String(format: "%.0f / %.0f MiB", viewModel.kernel.wiredMiB, wiredCap),
                        fraction: viewModel.kernel.wiredMiB / wiredCap,
                        peakFraction: viewModel.kernel.peakWiredMiB / wiredCap,
                        colors: [NVTheme.emerald, NVTheme.emeraldBright]
                    )

                    Rectangle().fill(NVTheme.hairline).frame(height: 1)

                    HStack(spacing: 10) {
                        healthBadge(
                            title: l.t("Độ trễ Flip TB", "Avg Flip"),
                            value: String(format: "%.0f µs", viewModel.kernel.avgFlipUs),
                            ok: viewModel.kernel.avgFlipUs < 2000
                        )
                        healthBadge(
                            title: l.t("GPU Timeouts", "Timeouts"),
                            value: "\(viewModel.kernel.surfaceGpuTimeouts)",
                            ok: viewModel.kernel.surfaceGpuTimeouts == 0
                        )
                        healthBadge(
                            title: "Swap",
                            value: String(format: "%.0f M", viewModel.kernel.swapUsedMB),
                            ok: viewModel.kernel.swapUsedMB < 128
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func healthBadge(title: String, value: String, ok: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(NVTheme.textTertiary)
            Text(value)
                .font(.system(size: 12.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(ok ? NVTheme.emeraldBright : NVTheme.amber)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(NVTheme.canvasBg.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
    }

    // MARK: - Quick Performance Presets

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(l.t("Cấu hình nhanh (Presets)", "Quick Performance Presets"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NVTheme.textPrimary)
                Spacer()
                Text(l.t("Áp dụng gọn vào block cá nhân trong nvrm610.conf", "Stages cleanly inside user block in nvrm610.conf"))
                    .font(.system(size: 11))
                    .foregroundStyle(NVTheme.textTertiary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(viewModel.presets) { preset in
                    let active = viewModel.matchesPreset(preset)
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            viewModel.applyPreset(preset)
                        }
                    } label: {
                        ProCard(padding: 15, highlightColor: active ? NVTheme.emerald : nil) {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: preset.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(active ? Color.black : NVTheme.emeraldBright)
                                    .frame(width: 36, height: 36)
                                    .background(
                                        active ? NVTheme.emeraldBright : NVTheme.emeraldSoft,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(l.presetName(preset))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(NVTheme.textPrimary)
                                        Spacer()
                                        if active {
                                            StatusPill(text: l.t("Đang dùng", "Active"), color: NVTheme.emeraldBright)
                                        }
                                    }
                                    Text(l.presetSubtitle(preset, arch: viewModel.gpuInfo.architecture))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(NVTheme.textSecondary)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
