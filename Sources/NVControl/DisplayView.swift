import NVControlCore
import SwiftUI

struct DisplayView: View {
    @Bindable var viewModel: AppViewModel
    private var l: L10n { viewModel.l10n }

    private var hdrSettings: [SettingDescriptor] {
        ["hdr", "10bit", "vrr", "startup-hz"].compactMap { DriverCatalog.byId[$0] }
    }

    private var colorSettings: [SettingDescriptor] {
        ["bpc", "format", "range"].compactMap { DriverCatalog.byId[$0] }
    }

    private var scalingSettings: [SettingDescriptor] {
        ["hidpi", "surround", "edp-backlight"].compactMap { DriverCatalog.byId[$0] }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                connectedDisplaysSection
                liveColorToneCard

                ProGroupCard(title: l.t("HDR 与刷新率（Boot-args · 需要重启）", "HDR & Refresh Rate (Boot-args · Reboot Required)"), icon: "sparkles.tv") {
                    settingsList(hdrSettings)
                }

                ProGroupCard(title: l.t("色彩信号（Boot-args · 需要重启）", "Color Output Signal (Boot-args · Reboot Required)"), icon: "paintpalette") {
                    settingsList(colorSettings)
                }

                ProGroupCard(title: l.t("分辨率、HiDPI 与笔记本屏幕（Boot-args · 需要重启）", "Scaling, HiDPI & Laptop Panel (Boot-args · Reboot Required)"), icon: "aspectratio") {
                    settingsList(scalingSettings)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, viewModel.hasPendingChanges ? 84 : 24)
        }
    }

    // MARK: - Live Resolution & Refresh Rate Switcher (No Reboot!)

    private var connectedDisplaysSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(viewModel.displays) { d in
                ProCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(NVTheme.canvasBg)
                                    .frame(width: 64, height: 42)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1.2)
                                    )
                                Text("\(d.refreshHz)Hz")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(NVTheme.textPrimary)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(d.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(NVTheme.textPrimary)
                                    StatusPill(text: l.t("立即生效 · 无需重启", "Live · No Reboot"), tone: .positive)
                                }
                                Text("\(d.pixelWidth) × \(d.pixelHeight) px  ·  \(l.t("显示为", "Looks like")) \(d.logicalResolution)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(NVTheme.textSecondary)
                            }

                            Spacer()

                            HStack(spacing: 6) {
                                if d.scaleFactor >= 2.0 {
                                    StatusPill(text: "HiDPI \(Int(d.scaleFactor))×", tone: .neutral)
                                }
                                StatusPill(
                                    text: d.supportsEDR ? String(format: "HDR %.1f×", d.maxEDRHeadroom) : "SDR",
                                    tone: .neutral
                                )
                            }
                        }

                        if !d.availableModes.isEmpty {
                            Rectangle().fill(NVTheme.hairline).frame(height: 1)

                            let currentMode = d.availableModes.first(where: \.isCurrent) ?? d.availableModes[0]
                            let uniqueRes: [DisplayModeOption] = {
                                var seen = Set<String>()
                                return d.availableModes.filter { m in
                                    let k = "\(m.width)x\(m.height)-\(m.isHiDPI)"
                                    if seen.contains(k) { return false }
                                    seen.insert(k)
                                    return true
                                }
                            }()
                            let ratesForCurrent = d.availableModes.filter {
                                $0.width == currentMode.width && $0.height == currentMode.height && $0.isHiDPI == currentMode.isHiDPI
                            }

                            HStack(spacing: 12) {
                                HStack(spacing: 6) {
                                    Text(l.t("分辨率：", "Resolution:"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(NVTheme.textSecondary)
                                    Picker("", selection: Binding(
                                        get: { "\(currentMode.width)x\(currentMode.height)-\(currentMode.isHiDPI)" },
                                        set: { chosenKey in
                                            if let match = d.availableModes.first(where: {
                                                "\($0.width)x\($0.height)-\($0.isHiDPI)" == chosenKey && $0.refreshHz == currentMode.refreshHz
                                            }) ?? d.availableModes.first(where: {
                                                "\($0.width)x\($0.height)-\($0.isHiDPI)" == chosenKey
                                            }) {
                                                viewModel.applyLiveDisplayMode(displayID: d.displayID, option: match)
                                            }
                                        }
                                    )) {
                                        ForEach(uniqueRes.prefix(14)) { m in
                                            Text(m.resolutionLabel).tag("\(m.width)x\(m.height)-\(m.isHiDPI)")
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 210)
                                }

                                Spacer()

                                if ratesForCurrent.count > 1 {
                                    HStack(spacing: 4) {
                                        Text(l.t("刷新率：", "Refresh:"))
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(NVTheme.textSecondary)
                                        ForEach(ratesForCurrent) { rm in
                                            Button {
                                                viewModel.applyLiveDisplayMode(displayID: d.displayID, option: rm)
                                            } label: {
                                                Text("\(rm.refreshHz) Hz")
                                                    .font(.system(size: 11, weight: rm.isCurrent ? .semibold : .regular, design: .rounded))
                                                    .foregroundStyle(rm.isCurrent ? NVTheme.textPrimary : NVTheme.textSecondary)
                                                    .padding(.horizontal, 9)
                                                    .padding(.vertical, 4)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                            .fill(rm.isCurrent ? NVTheme.controlActive : NVTheme.canvasBg)
                                                    )
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                            .strokeBorder(rm.isCurrent ? NVTheme.accent.opacity(0.6) : NVTheme.hairline, lineWidth: 1)
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Live Hardware LUT Color & Gamma (No Reboot, No Admin!)

    private var liveColorToneCard: some View {
        ProCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(l.t("实时伽马、对比度与色温", "Live Gamma, Contrast & Color Temperature"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(NVTheme.textPrimary)
                            StatusPill(text: l.t("立即生效 · 无需重启", "Instant · No Reboot"), tone: .positive)
                        }
                        Text(l.t("实时调整显示器硬件 LUT（无需密码，也无需重启）。", "Adjusts hardware display LUT in real time (no password, no reboot required)."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer()
                    Button {
                        viewModel.resetLiveColorTone()
                    } label: {
                        Text(l.t("恢复默认", "Reset"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.liveColorTone.isNeutral)
                }

                HStack(spacing: 18) {
                    toneSlider(
                        label: l.t("伽马", "Gamma"),
                        valueText: String(format: "%.2f", viewModel.liveColorTone.gamma),
                        value: Binding(
                            get: { viewModel.liveColorTone.gamma },
                            set: { v in
                                var next = viewModel.liveColorTone
                                next.gamma = v
                                viewModel.updateLiveColorTone(next)
                            }
                        ),
                        range: 0.70...1.50
                    )

                    toneSlider(
                        label: l.t("对比度", "Contrast"),
                        valueText: "\(Int((viewModel.liveColorTone.contrast * 100).rounded()))%",
                        value: Binding(
                            get: { viewModel.liveColorTone.contrast },
                            set: { v in
                                var next = viewModel.liveColorTone
                                next.contrast = v
                                viewModel.updateLiveColorTone(next)
                            }
                        ),
                        range: 0.75...1.35
                    )

                    toneSlider(
                        label: l.t("色温", "Warmth"),
                        valueText: viewModel.liveColorTone.warmth == 0
                            ? l.t("中性", "Neutral")
                            : (viewModel.liveColorTone.warmth > 0
                               ? l.t("暖 +\(Int((viewModel.liveColorTone.warmth * 100).rounded()))", "Warm +\(Int((viewModel.liveColorTone.warmth * 100).rounded()))")
                               : l.t("冷 \(Int((viewModel.liveColorTone.warmth * 100).rounded()))", "Cool \(Int((viewModel.liveColorTone.warmth * 100).rounded()))")),
                        value: Binding(
                            get: { viewModel.liveColorTone.warmth },
                            set: { v in
                                var next = viewModel.liveColorTone
                                next.warmth = v
                                viewModel.updateLiveColorTone(next)
                            }
                        ),
                        range: -0.25...0.25
                    )
                }
            }
        }
    }

    private func toneSlider(label: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(NVTheme.textSecondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(NVTheme.textPrimary)
            }
            Slider(value: value, in: range)
                .tint(NVTheme.accent)
        }
        .frame(maxWidth: .infinity)
    }

    private func settingsList(_ items: [SettingDescriptor]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, desc in
                ProSettingRow(descriptor: desc, viewModel: viewModel)
                if idx < items.count - 1 {
                    Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                }
            }
        }
    }
}

struct ProSettingRow: View {
    let descriptor: SettingDescriptor
    @Bindable var viewModel: AppViewModel
    @State private var hovered: Bool = false

    private var l: L10n { viewModel.l10n }
    private var currentValue: String? { viewModel.value(for: descriptor.id) }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(l.settingTitle(descriptor))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(NVTheme.textPrimary)
                    EffectTag(effect: descriptor.effect, l10n: l)
                }
                Text(l.settingSubtitle(descriptor))
                    .font(.system(size: 11.5))
                    .foregroundStyle(NVTheme.textSecondary)
                if let note = l.settingArchNote(descriptor) {
                    Text(note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(NVTheme.textTertiary)
                        .padding(.top, 1)
                }
            }

            Spacer(minLength: 16)

            controlView
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(hovered ? Color.white.opacity(0.022) : Color.clear)
        .onHover { hovered = $0 }
    }

    @ViewBuilder
    private var controlView: some View {
        switch descriptor.kind {
        case .toggle:
            if descriptor.storage == .bootArg || descriptor.storage == .bootArgFlag {
                ProPillSelector(
                    options: [
                        ("__off__", l.t("关闭", "Off")),
                        ("1", l.t("开启", "On"))
                    ],
                    selection: Binding(
                        get: { currentValue == "1" ? "1" : "__off__" },
                        set: { viewModel.setValue($0 == "1" ? "1" : nil, for: descriptor.id) }
                    )
                )
            } else {
                ProPillSelector(
                    options: [
                        ("__default__", l.t("自动", "Auto")),
                        ("0", l.t("关闭", "Off")),
                        ("1", l.t("开启", "On"))
                    ],
                    selection: Binding(
                        get: { currentValue ?? "__default__" },
                        set: { viewModel.setValue($0 == "__default__" ? nil : $0, for: descriptor.id) }
                    )
                )
            }

        case let .choice(options):
            if options.count <= 3 {
                let items: [(id: String, label: String)] = options.map { opt in
                    let short: String
                    if opt.value == "apps" { short = l.t("应用", "Apps") }
                    else if opt.value == "0" && (descriptor.id == "shared-vram" || descriptor.id == "hazard" || descriptor.id == "pretranslate") { short = l.t("关闭", "Off") }
                    else if opt.value == "1" && descriptor.id == "local-map-sysmem" { short = "RAM" }
                    else if opt.value == "0" && descriptor.id == "local-map-sysmem" { short = l.t("全部", "All") }
                    else if opt.value == "1" && (descriptor.id == "shared-vram" || descriptor.id == "hazard" || descriptor.id == "pretranslate") { short = l.t("全部", "All") }
                    else { short = l.optionLabel(descriptor, opt) }
                    return (opt.value, short)
                }
                ProPillSelector(
                    options: [("__default__", l.t("自动", "Auto"))] + items,
                    selection: Binding(
                        get: { currentValue ?? "__default__" },
                        set: { viewModel.setValue($0 == "__default__" ? nil : $0, for: descriptor.id) }
                    )
                )
            } else {
                Picker("", selection: Binding(
                    get: { currentValue ?? "__default__" },
                    set: { viewModel.setValue($0 == "__default__" ? nil : $0, for: descriptor.id) }
                )) {
                    Text(l.t("默认（\(l.defaultDesc(descriptor))）", "Default (\(l.defaultDesc(descriptor)))")).tag("__default__")
                    ForEach(options) { opt in
                        Text(l.optionLabel(descriptor, opt)).tag(opt.value)
                    }
                }
                .labelsHidden()
                .frame(width: 190)
            }

        case let .integer(minVal, maxVal, step, unit):
            HStack(spacing: 8) {
                if let str = currentValue, let num = Int(str) {
                    Stepper(
                        value: Binding(
                            get: { num },
                            set: { viewModel.setValue("\($0)", for: descriptor.id) }
                        ),
                        in: minVal...maxVal,
                        step: step
                    ) {
                        Text("\(num) \(l.settingUnit(unit))")
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NVTheme.textPrimary)
                            .frame(minWidth: 74, alignment: .trailing)
                    }
                    Button {
                        viewModel.setValue(nil, for: descriptor.id)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help(l.t("恢复默认", "Reset to default"))
                } else {
                    Text(l.defaultDesc(descriptor))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textTertiary)
                    Button {
                        let initial: Int
                        switch descriptor.id {
                        case "shared-vram-budget": initial = 512
                        case "vram-headroom": initial = 768
                        case "ws-rt-gate": initial = 5120
                        case "startup-hz": initial = 144
                        case "queue-depth": initial = 8
                        case "shader-cache-mb": initial = 2048
                        case "wired-cap": initial = 8192
                        case "pipeline-threads": initial = 8
                        case "pretranslate-threads": initial = 4
                        default: initial = max(minVal, 1)
                        }
                        viewModel.setValue("\(initial)", for: descriptor.id)
                    } label: {
                        Text(l.t("自定义", "Custom"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

        case .fpsMap, .cardMap, .csvList:
            Text(currentValue ?? l.defaultDesc(descriptor))
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(NVTheme.textSecondary)
        }
    }
}
