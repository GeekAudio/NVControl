import NVControlCore
import SwiftUI

struct DashboardView: View {
    @Bindable var viewModel: AppViewModel
    private var l: L10n { viewModel.l10n }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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

    // MARK: - Clean Hero Card

    private var gpuHeroCard: some View {
        ProCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(viewModel.gpuInfo.displayName)
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .foregroundStyle(NVTheme.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                            StatusPill(text: l.archLabel(viewModel.gpuInfo.architecture), tone: .neutral)
                            if let ps = viewModel.smi.pstate {
                                StatusPill(text: ps, tone: .neutral)
                            }
                        }

                        HStack(spacing: 12) {
                            if let chip = viewModel.gpuInfo.chipCodename {
                                heroSpec(chip)
                            }
                            heroSpec("\(viewModel.gpuInfo.recommendedVramMB) MB VRAM")
                            if let bar1 = viewModel.gpuInfo.bar1SizeMB {
                                let barLabel = bar1 >= 1024 ? "\(bar1 / 1024) GB" : "\(bar1) MB"
                                heroSpec(
                                    viewModel.gpuInfo.isSmallBar
                                        ? l.t("BAR1 \(barLabel) (Small-BAR)", "BAR1 \(barLabel) (Small-BAR)")
                                        : l.t("BAR1 \(barLabel) (ReBAR)", "BAR1 \(barLabel) (Full ReBAR)")
                                )
                            }
                            if let limit = viewModel.smi.powerLimitEnforcedW {
                                heroSpec(String(format: "%.0f W TGP", limit))
                            }
                            if viewModel.kernel.tgpPresent {
                                heroSpec(
                                    viewModel.kernel.tgpStateOn
                                        ? l.t("TGP Boost Bật (\(viewModel.kernel.tgpOnAC ? "Nguồn AC" : "Pin"))",
                                              "TGP Boost On (\(viewModel.kernel.tgpOnAC ? "AC" : "Battery"))")
                                        : l.t("TGP Chờ", "TGP Idle")
                                )
                            }
                            if let nvrm = viewModel.loadedKexts.first(where: { $0.bundleId == "com.nullmoth.NVRM" }) {
                                heroSpec("NVRM v\(nvrm.version) · \(nvrm.uuid.prefix(8))")
                            }
                        }
                        .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 5) {
                        let timeouts = viewModel.kernel.surfaceGpuTimeouts
                        let waits = max(viewModel.kernel.surfaceGpuWaits, 1)
                        let timeoutRatePct = Double(timeouts) / Double(waits) * 100.0
                        let refused = viewModel.kernel.refusedWiredAllocs
                        let healthy = refused == 0 && (timeouts < 20 || timeoutRatePct < 0.05)
                        let healthTooltip = l.t(
                            "Surface GPU Timeouts: \(timeouts) / \(viewModel.kernel.surfaceGpuWaits) lượt chờ (\(String(format: "%.4f", timeoutRatePct))%) · Từ chối Wired RAM: \(refused)",
                            "Surface GPU Timeouts: \(timeouts) / \(viewModel.kernel.surfaceGpuWaits) waits (\(String(format: "%.4f", timeoutRatePct))%) · Refused Wired RAM: \(refused)"
                        )
                        StatusPill(
                            text: healthy ? l.t("Driver ổn định", "Driver Healthy") : l.t("Cần kiểm tra", "Check Health"),
                            tone: healthy ? .positive : .warning,
                            icon: healthy ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .help(healthTooltip)
                        Text(telemetryStatusLabel)
                            .font(.system(size: 10.5))
                            .foregroundStyle(NVTheme.textTertiary)
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                Rectangle().fill(NVTheme.hairline).frame(height: 1)

                HStack(spacing: 10) {
                    if !viewModel.gpuInfo.hasTensorCores {
                        StatusPill(text: l.t("GTX · Không có Tensor/RT Core", "GTX · No Tensor/RT Cores"), tone: .neutral)
                    } else if viewModel.gpuInfo.dlssInstalled {
                        let ver = viewModel.gpuInfo.dlssVersion.map { " \($0)" } ?? ""
                        StatusPill(text: "NGX DLSS 4\(ver)", tone: .positive, icon: "sparkles")
                    } else {
                        StatusPill(text: l.t("Chưa cài NGX DLSS", "NGX DLSS Not Found"), tone: .neutral)
                    }

                    if viewModel.gpuInfo.isSmallBar {
                        StatusPill(
                            text: l.t("Small-BAR · Đã kích hoạt chế độ an toàn", "Small-BAR · Safe Presets Active"),
                            tone: .warning,
                            icon: "exclamationmark.shield"
                        )
                    }

                    if viewModel.gpuInfo.supportsRaytracing {
                        StatusPill(text: l.t("Ray Tracing BVH", "BVH Ray Tracing"), tone: .neutral, icon: "rays")
                    }

                    Spacer()

                    Button {
                        viewModel.openGPUDemo(mode: .dlssSplit)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .semibold))
                            Text(l.t("Test DLSS 4", "Test DLSS 4"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(NVTheme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(NVTheme.accentSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(NVTheme.accent.opacity(0.35), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        viewModel.openGPUDemo(mode: .rtNative)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "rays")
                                .font(.system(size: 11, weight: .medium))
                            Text(l.t("Test Ray Tracing", "Test Ray Tracing"))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(NVTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(NVTheme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var telemetryStatusLabel: String {
        switch viewModel.smi.source {
        case .rusd:
            return l.t("Cảm biến RUSD đang chạy", "Live RUSD Telemetry")
        case .iokit:
            return l.t("Cảm biến IOKit NVAccel", "Live IOKit Telemetry")
        case .none:
            return viewModel.smiPath == nil
                ? l.t("Chế độ kernel sysctl", "Kernel sysctl mode")
                : l.t("Đang đồng bộ cảm biến…", "Syncing telemetry…")
        }
    }

    private func heroSpec(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(NVTheme.textSecondary)
            .lineLimit(1)
    }

    // MARK: - 3 Clean Monochrome + Status Gauges

    private var gaugesRow: some View {
        ProCard(padding: 18) {
            HStack(spacing: 12) {
                let temp = viewModel.smi.temperatureC ?? 0
                let tempTint: Color = temp >= 88 ? NVTheme.danger : (temp >= 78 ? NVTheme.warning : NVTheme.accent)
                let tempSub = viewModel.smi.fanRPM.map {
                    $0 > 0 ? l.t("Quạt \($0) RPM", "Fan \($0) RPM") : l.t("Quạt 0 RPM / EC", "Fan 0 RPM / EC")
                } ?? (viewModel.smi.source == .iokit
                    ? l.t("Cảm biến IOKit", "IOKit Thermal")
                    : l.t("Cảm biến RUSD", "RUSD Thermal"))
                RadialGaugeView(
                    title: l.t("Nhiệt độ GPU", "GPU Temperature"),
                    valueText: viewModel.smi.temperatureC.map { String(format: "%.0f°", $0) } ?? "—",
                    unitText: "°C",
                    subText: tempSub,
                    progress: min(max((temp - 20) / 75.0, 0), 1),
                    tint: tempTint
                )

                verticalDivider

                let power = viewModel.smi.powerW ?? 0
                let limit = max(viewModel.smi.powerLimitEnforcedW ?? max(power, 100.0), 30.0)
                RadialGaugeView(
                    title: l.t("Công suất điện", "Power Draw"),
                    valueText: viewModel.smi.powerW.map { String(format: "%.1f", $0) } ?? "—",
                    unitText: viewModel.smi.powerLimitEnforcedW.map { String(format: "/ %.0f W", $0) } ?? "W",
                    subText: viewModel.smi.pstate.map { l.t("Trạng thái \($0)", "P-State \($0)") } ?? l.t("Điện năng tức thời", "Instant Power"),
                    progress: min(max(power / limit, 0), 1),
                    tint: Color.white.opacity(0.75)
                )

                verticalDivider

                let util = Double(viewModel.smi.gpuUtilPct ?? 0)
                let utilSub: String = {
                    if let clk = viewModel.smi.graphicsClockMHz {
                        return "\(clk) MHz · Mem \(viewModel.smi.memoryUtilPct ?? 0)%"
                    }
                    if let mem = viewModel.smi.memoryUtilPct {
                        return "Mem \(mem)%"
                    }
                    return l.t("Mức sử dụng", "Utilization")
                }()
                RadialGaugeView(
                    title: l.t("Tải nhân GPU", "GPU Core Load"),
                    valueText: viewModel.smi.gpuUtilPct.map { "\($0)" } ?? "—",
                    unitText: "%",
                    subText: utilSub,
                    progress: min(max(util / 100.0, 0), 1),
                    tint: NVTheme.accent
                )

                verticalDivider

                VStack(alignment: .leading, spacing: 9) {
                    Text(l.t("Xung nhịp & Bộ mã hóa", "Clocks & Engines"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NVTheme.textSecondary)

                    compactKV(l.t("Nhân đồ họa", "Graphics"), viewModel.smi.graphicsClockMHz.map { "\($0) MHz" } ?? "—")
                    compactKV(l.t("Bộ nhớ VRAM", "Memory"), viewModel.smi.memoryClockMHz.map { "\($0) MHz" } ?? "—")
                    let mediaText: String = {
                        if viewModel.smi.nvencUtilPct == nil && viewModel.smi.nvdecUtilPct == nil {
                            return "—"
                        }
                        return "\(viewModel.smi.nvencUtilPct ?? 0)% / \(viewModel.smi.nvdecUtilPct ?? 0)%"
                    }()
                    compactKV("NVENC / NVDEC", mediaText)

                    HStack(spacing: 4) {
                        let reasons = viewModel.smi.decodedThrottleReasons
                        if reasons.isEmpty {
                            let statusLabel: String = {
                                switch viewModel.smi.source {
                                case .rusd: return l.t("Không nghẽn", "No Throttle")
                                case .iokit: return l.t("Cảm biến IOKit", "IOKit Live")
                                case .none: return "—"
                                }
                            }()
                            StatusPill(text: statusLabel, tone: .neutral)
                        } else {
                            ForEach(reasons.prefix(2)) { r in
                                StatusPill(text: r.label, tone: r.isWarning ? .warning : .neutral)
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
            .frame(width: 1, height: 102)
    }

    private func compactKV(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(NVTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(NVTheme.textPrimary)
        }
    }

    // MARK: - Chart & Memory Health

    private var liveChartAndMemoryRow: some View {
        HStack(alignment: .top, spacing: 14) {
            ProCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(l.t("Biểu đồ thời gian thực", "Live Telemetry"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(NVTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Spacer(minLength: 4)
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
                        SmoothAreaChart(values: viewModel.history.map(\.tempC), minVal: 25, maxVal: 95, tint: NVTheme.accent, unit: "°C")
                    case .power:
                        SmoothAreaChart(values: viewModel.history.map(\.powerW), minVal: 0, maxVal: max(viewModel.smi.powerLimitEnforcedW ?? 110, 40), tint: Color.white.opacity(0.75), unit: "W")
                    case .util:
                        SmoothAreaChart(values: viewModel.history.map(\.gpuUtilPct), minVal: 0, maxVal: 100, tint: NVTheme.accent, unit: "%")
                    case .wired:
                        SmoothAreaChart(values: viewModel.history.map(\.wiredMiB), minVal: 0, maxVal: max(viewModel.kernel.capWiredMiB, 1024), tint: Color.white.opacity(0.75), unit: "MiB")
                    }
                }
            }
            .frame(maxWidth: .infinity)

            ProCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(l.t("Bộ nhớ & Sức khỏe Kernel", "Memory & Kernel Health"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)

                    let vramCap = max(viewModel.kernel.vramBudgetMiB, Double(max(viewModel.gpuInfo.recommendedVramMB, 1024)))
                    CapacityMeterBar(
                        title: l.t("VRAM đã ánh xạ (NVRMFB)", "Mapped VRAM (NVRMFB)"),
                        valueLabel: String(format: "%.0f / %.0f MiB", viewModel.kernel.vramMappedMiB, vramCap),
                        fraction: viewModel.kernel.vramMappedMiB / vramCap,
                        peakFraction: nil,
                        tint: Color.white.opacity(0.65)
                    )

                    let wiredCap = max(viewModel.kernel.capWiredMiB, 1024)
                    CapacityMeterBar(
                        title: l.t("RAM Wired của NVRM (vạch trắng = đỉnh)", "NVRM Wired RAM (white = peak)"),
                        valueLabel: String(format: "%.0f / %.0f MiB", viewModel.kernel.wiredMiB, wiredCap),
                        fraction: viewModel.kernel.wiredMiB / wiredCap,
                        peakFraction: viewModel.kernel.peakWiredMiB / wiredCap,
                        tint: NVTheme.accent
                    )

                    Rectangle().fill(NVTheme.hairline).frame(height: 1)

                    HStack(spacing: 8) {
                        healthBadge(
                            title: l.t("Độ trễ Flip TB", "Avg Flip"),
                            value: String(format: "%.0f µs", viewModel.kernel.avgFlipUs),
                            warning: viewModel.kernel.avgFlipUs >= 2000
                        )
                        healthBadge(
                            title: l.t("GPU Timeouts", "Timeouts"),
                            value: "\(viewModel.kernel.surfaceGpuTimeouts)",
                            warning: viewModel.kernel.surfaceGpuTimeouts > 0
                        )
                        healthBadge(
                            title: "Swap",
                            value: String(format: "%.0f M", viewModel.kernel.swapUsedMB),
                            warning: viewModel.kernel.swapUsedMB >= 128
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func healthBadge(title: String, value: String, warning: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(NVTheme.textTertiary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(warning ? NVTheme.warning : NVTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(NVTheme.canvasBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
    }

    // MARK: - Quick Performance Presets

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(l.t("Cấu hình nhanh (Presets)", "Quick Performance Presets"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NVTheme.textSecondary)
                Spacer()
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(viewModel.presets) { preset in
                    let active = viewModel.matchesPreset(preset)
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            viewModel.applyPreset(preset)
                        }
                    } label: {
                        ProCard(padding: 14, isHighlighted: active) {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: preset.icon)
                                    .font(.system(size: 14.5, weight: .medium))
                                    .foregroundStyle(active ? NVTheme.accent : NVTheme.textSecondary)
                                    .frame(width: 32, height: 32)
                                    .background(
                                        active ? NVTheme.accentSoft : NVTheme.surfaceElevated,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(l.presetName(preset))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(NVTheme.textPrimary)
                                        Spacer()
                                        if active {
                                            StatusPill(
                                                text: preset.id == "safe-stock"
                                                    ? l.t("Đang dùng", "Active")
                                                    : l.t("Đang bật · Bấm để tắt", "Active · Click to off"),
                                                tone: .positive
                                            )
                                        }
                                    }
                                    Text(l.presetSubtitle(preset, arch: viewModel.gpuInfo.architecture, isSmallBar: viewModel.gpuInfo.isSmallBar))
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
