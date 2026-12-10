import NVControlCore
import SwiftUI

struct DisplayView: View {
    @Bindable var viewModel: AppViewModel

    private var displaySettings: [SettingDescriptor] {
        DriverCatalog.all.filter { $0.group == .display }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeaderView(
                    title: "Connected Displays",
                    subtitle: "Live display modes reported by WindowServer / NSScreen",
                    icon: "display.2"
                )

                if viewModel.displays.isEmpty {
                    NVCard {
                        Text("No active displays reported.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(viewModel.displays) { d in
                            NVCard {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Image(systemName: "display")
                                            .foregroundStyle(NVTheme.accent)
                                        Text(d.name)
                                            .font(.callout.weight(.semibold))
                                        Spacer()
                                        StatusPill(text: "\(d.refreshHz) Hz", color: NVTheme.cyan)
                                    }
                                    HStack(spacing: 10) {
                                        Text("\(d.pixelWidth) × \(d.pixelHeight) px")
                                        Text("·")
                                        Text("Looks like \(d.logicalResolution)")
                                        if d.scaleFactor >= 2.0 {
                                            StatusPill(text: "HiDPI \(Int(d.scaleFactor))x", color: NVTheme.accent)
                                        }
                                        if d.supportsEDR {
                                            StatusPill(text: String(format: "HDR %.1fx", d.maxEDRHeadroom), color: .orange)
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                SectionHeaderView(
                    title: "Display & Color Settings",
                    subtitle: "Stored safely as individual NVRAM boot-args (all other OpenCore boot-args remain untouched)",
                    icon: "sun.max.fill"
                )

                NVCard {
                    VStack(spacing: 0) {
                        ForEach(Array(displaySettings.enumerated()), id: \.element.id) { idx, desc in
                            SettingRowView(descriptor: desc, viewModel: viewModel)
                            if idx < displaySettings.count - 1 {
                                Divider().padding(.vertical, 8)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

struct SettingRowView: View {
    let descriptor: SettingDescriptor
    @Bindable var viewModel: AppViewModel

    var currentValue: String? {
        viewModel.value(for: descriptor.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(descriptor.title)
                            .font(.callout.weight(.medium))
                        EffectBadge(effect: descriptor.effect)
                    }
                    Text(descriptor.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let note = descriptor.archNote {
                        Text(note)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }

                Spacer(minLength: 16)

                controlView
            }
        }
    }

    @ViewBuilder
    private var controlView: some View {
        switch descriptor.kind {
        case .toggle:
            HStack(spacing: 6) {
                Picker("", selection: Binding(
                    get: { currentValue ?? "__default__" },
                    set: { viewModel.setValue($0 == "__default__" ? nil : $0, for: descriptor.id) }
                )) {
                    Text("Default").tag("__default__")
                    Text("Off").tag("0")
                    Text("On").tag("1")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 175)
            }

        case let .choice(options):
            Picker("", selection: Binding(
                get: { currentValue ?? "__default__" },
                set: { viewModel.setValue($0 == "__default__" ? nil : $0, for: descriptor.id) }
            )) {
                Text("Default (\(descriptor.defaultDescription))").tag("__default__")
                ForEach(options) { opt in
                    Text(opt.label).tag(opt.value)
                }
            }
            .labelsHidden()
            .frame(width: 215)

        case let .integer(minVal, maxVal, step, unit):
            HStack(spacing: 8) {
                if let str = currentValue, let num = Int(str) {
                    if maxVal - minVal <= 200 {
                        Slider(
                            value: Binding(
                                get: { Double(num) },
                                set: { viewModel.setValue("\(Int($0.rounded()))", for: descriptor.id) }
                            ),
                            in: Double(minVal)...Double(maxVal),
                            step: Double(step)
                        )
                        .frame(width: 115)
                        .tint(NVTheme.accent)
                    }
                    Stepper(
                        value: Binding(
                            get: { num },
                            set: { viewModel.setValue("\($0)", for: descriptor.id) }
                        ),
                        in: minVal...maxVal,
                        step: step
                    ) {
                        Text("\(num) \(unit)")
                            .font(.caption.monospacedDigit())
                            .frame(minWidth: 68, alignment: .trailing)
                    }
                    Button {
                        viewModel.setValue(nil, for: descriptor.id)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                    }
                    .buttonStyle(.plain)
                    .help("Reset to default (\(descriptor.defaultDescription))")
                } else {
                    Text("Default (\(descriptor.defaultDescription))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Customize") {
                        let initial: Int
                        if descriptor.id == "vibrance" { initial = 120 }
                        else if descriptor.id == "shared-vram-budget" { initial = 512 }
                        else if descriptor.id == "queue-depth" { initial = 8 }
                        else if descriptor.id == "shader-cache-mb" { initial = 2048 }
                        else if descriptor.id == "wired-cap" { initial = 8192 }
                        else { initial = max(minVal, 1) }
                        viewModel.setValue("\(initial)", for: descriptor.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

        case .fpsMap, .cardMap, .csvList:
            Text(currentValue ?? descriptor.defaultDescription)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
    }
}
