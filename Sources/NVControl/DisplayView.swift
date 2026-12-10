import NVControlCore
import SwiftUI

struct DisplayView: View {
    @Bindable var viewModel: AppViewModel
    private var l: L10n { viewModel.l10n }

    private var hdrSettings: [SettingDescriptor] {
        ["hdr", "10bit", "vrr"].compactMap { DriverCatalog.byId[$0] }
    }

    private var colorSettings: [SettingDescriptor] {
        ["bpc", "format", "range"].compactMap { DriverCatalog.byId[$0] }
    }

    private var scalingSettings: [SettingDescriptor] {
        ["hidpi", "dsr", "rotscale", "surround", "edp-backlight"].compactMap { DriverCatalog.byId[$0] }
    }

    private var vibranceValue: Int {
        Int(viewModel.value(for: "vibrance") ?? "") ?? 100
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                connectedDisplaysSection
                vibranceInteractiveCard

                ProGroupCard(title: l.t("HDR & Tần số quét", "HDR & Refresh Rate"), icon: "sparkles.tv.fill", accent: NVTheme.emeraldBright) {
                    settingsList(hdrSettings)
                }

                ProGroupCard(title: l.t("Tín hiệu & Không gian màu", "Color Output Signal"), icon: "paintpalette.fill", accent: NVTheme.cyan) {
                    settingsList(colorSettings)
                }

                ProGroupCard(title: l.t("Độ phân giải, HiDPI & Laptop", "Scaling, HiDPI & Laptop Panel"), icon: "aspectratio.fill", accent: NVTheme.violet) {
                    settingsList(scalingSettings)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, viewModel.hasPendingChanges ? 84 : 24)
        }
    }

    // MARK: - Visual Connected Displays

    private var connectedDisplaysSection: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(viewModel.displays) { d in
                ProCard(padding: 16) {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [NVTheme.emerald.opacity(0.28), NVTheme.cyan.opacity(0.20), NVTheme.canvasBg],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 68, height: 46)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1.5)
                                )
                            Text("\(d.refreshHz)Hz")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(NVTheme.textPrimary)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(d.name)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(NVTheme.textPrimary)
                            Text("\(d.pixelWidth) × \(d.pixelHeight) px  ·  \(l.t("Hiển thị", "Looks like")) \(d.logicalResolution)")
                                .font(.system(size: 11))
                                .foregroundStyle(NVTheme.textSecondary)
                            HStack(spacing: 6) {
                                if d.scaleFactor >= 2.0 {
                                    StatusPill(text: "HiDPI \(Int(d.scaleFactor))×", color: NVTheme.emeraldBright)
                                }
                                if d.supportsEDR {
                                    StatusPill(text: String(format: "HDR %.1f×", d.maxEDRHeadroom), color: NVTheme.amber)
                                } else {
                                    StatusPill(text: "SDR", color: NVTheme.textSecondary)
                                }
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    // MARK: - Live Digital Vibrance Studio Card

    private var vibranceInteractiveCard: some View {
        ProCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(l.t("Độ rực màu (Digital Vibrance)", "Digital Vibrance"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(NVTheme.textPrimary)
                            EffectTag(effect: .reboot, l10n: l)
                        }
                        Text(l.t("Kéo thanh trượt để xem trước mức độ bão hòa màu (100% là trung tính).", "Drag to preview color saturation boost (100% is neutral)."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer()
                    Text("\(vibranceValue)%")
                        .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(vibranceValue == 100 ? NVTheme.textPrimary : NVTheme.emeraldBright)
                }

                // Live saturation preview strip
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.90, green: 0.25, blue: 0.28),
                                    Color(red: 0.96, green: 0.62, blue: 0.16),
                                    Color(red: 0.46, green: 0.78, blue: 0.14),
                                    Color(red: 0.14, green: 0.72, blue: 0.86),
                                    Color(red: 0.36, green: 0.44, blue: 0.94),
                                    Color(red: 0.78, green: 0.30, blue: 0.86)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .saturation(Double(vibranceValue) / 100.0)
                        .frame(height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                        )

                    HStack {
                        Text(l.t("Xem trước bão hòa", "Saturation Preview"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 3)
                        Spacer()
                        Text(vibranceValue == 100 ? l.t("Trung tính", "Neutral") : (vibranceValue > 100 ? "+\(vibranceValue - 100)%" : "\(vibranceValue - 100)%"))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.35), in: Capsule())
                    }
                    .padding(.horizontal, 12)
                }

                HStack(spacing: 12) {
                    Slider(
                        value: Binding(
                            get: { Double(vibranceValue) },
                            set: { v in
                                let rounded = Int(v.rounded())
                                viewModel.setValue(rounded == 100 ? nil : "\(rounded)", for: "vibrance")
                            }
                        ),
                        in: 0...200,
                        step: 5
                    )
                    .tint(NVTheme.emeraldBright)

                    HStack(spacing: 5) {
                        ForEach([100, 125, 150], id: \.self) { snap in
                            Button {
                                viewModel.setValue(snap == 100 ? nil : "\(snap)", for: "vibrance")
                            } label: {
                                Text("\(snap)%")
                                    .font(.system(size: 11, weight: vibranceValue == snap ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(vibranceValue == snap ? Color.black : NVTheme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(vibranceValue == snap ? NVTheme.emeraldBright : NVTheme.surfaceElevated)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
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
                    HStack(spacing: 4) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 10))
                        Text(note)
                            .font(.system(size: 10.5))
                    }
                    .foregroundStyle(NVTheme.amber.opacity(0.9))
                    .padding(.top, 1)
                }
            }

            Spacer(minLength: 16)

            controlView
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(hovered ? Color.white.opacity(0.025) : Color.clear)
        .onHover { hovered = $0 }
    }

    @ViewBuilder
    private var controlView: some View {
        switch descriptor.kind {
        case .toggle:
            ProPillSelector(
                options: [
                    ("__default__", l.t("Mặc định", "Auto")),
                    ("0", l.t("Tắt", "Off")),
                    ("1", l.t("Bật", "On"))
                ],
                selection: Binding(
                    get: { currentValue ?? "__default__" },
                    set: { viewModel.setValue($0 == "__default__" ? nil : $0, for: descriptor.id) }
                )
            )

        case let .choice(options):
            if options.count <= 3 {
                let items: [(id: String, label: String)] = options.map { opt in
                    let short: String
                    if opt.value == "apps" { short = l.t("Ứng dụng", "Apps") }
                    else if opt.value == "0" && (descriptor.id == "shared-vram" || descriptor.id == "hazard" || descriptor.id == "pretranslate") { short = l.t("Tắt", "Off") }
                    else if opt.value == "1" && descriptor.id == "local-map-sysmem" { short = "RAM" }
                    else if opt.value == "0" && descriptor.id == "local-map-sysmem" { short = l.t("Tất cả", "All") }
                    else if opt.value == "1" && (descriptor.id == "shared-vram" || descriptor.id == "hazard" || descriptor.id == "pretranslate") { short = l.t("Tất cả", "All") }
                    else { short = l.optionLabel(descriptor, opt) }
                    return (opt.value, short)
                }
                HStack(spacing: 6) {
                    ProPillSelector(
                        options: [("__default__", l.t("Mặc định", "Auto"))] + items,
                        selection: Binding(
                            get: { currentValue ?? "__default__" },
                            set: { viewModel.setValue($0 == "__default__" ? nil : $0, for: descriptor.id) }
                        )
                    )
                }
            } else {
                Picker("", selection: Binding(
                    get: { currentValue ?? "__default__" },
                    set: { viewModel.setValue($0 == "__default__" ? nil : $0, for: descriptor.id) }
                )) {
                    Text(l.t("Mặc định (\(l.defaultDesc(descriptor)))", "Default (\(l.defaultDesc(descriptor)))")).tag("__default__")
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
                        Text("\(num) \(unit)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(NVTheme.emeraldBright)
                            .frame(minWidth: 74, alignment: .trailing)
                    }
                    Button {
                        viewModel.setValue(nil, for: descriptor.id)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help(l.t("Về mặc định", "Reset to default"))
                } else {
                    Text(l.defaultDesc(descriptor))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textTertiary)
                    Button {
                        let initial: Int
                        switch descriptor.id {
                        case "shared-vram-budget": initial = 512
                        case "queue-depth": initial = 8
                        case "shader-cache-mb": initial = 2048
                        case "wired-cap": initial = 8192
                        case "pipeline-threads": initial = 8
                        case "pretranslate-threads": initial = 4
                        default: initial = max(minVal, 1)
                        }
                        viewModel.setValue("\(initial)", for: descriptor.id)
                    } label: {
                        Text(l.t("Tùy chỉnh", "Custom"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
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
