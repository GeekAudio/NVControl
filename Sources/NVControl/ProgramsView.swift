import NVControlCore
import SwiftUI

struct ProgramsView: View {
    @Bindable var viewModel: AppViewModel
    @State private var newFpsApp: String = ""
    @State private var newFpsValue: Int = 60
    @State private var newNvdecApp: String = ""
    @State private var newCardApp: String = ""
    @State private var newCardIndex: Int = 0

    private var parsedFps: (globalLimit: Int, appRules: [FpsRule]) {
        ConfigEngine.parseFpsRules(viewModel.value(for: "fps-limit"))
    }

    private var parsedCards: (globalCard: Int?, appRules: [CardRule]) {
        ConfigEngine.parseCardRules(viewModel.value(for: "card"))
    }

    private var sandboxNvdecList: [String] {
        (viewModel.value(for: "sandbox-nvdec") ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var videoToggles: [SettingDescriptor] {
        DriverCatalog.all.filter { $0.group == .video && $0.kind == .toggle }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                fpsSection
                nvdecSection
                videoCodecSection
                multiGpuSection
            }
            .padding(20)
        }
    }

    // MARK: - Per-App FPS Limit

    private var fpsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Per-Application Frame Rate Limit (NVMTL_FPS_LIMIT)",
                subtitle: "Cap frame rates globally or per executable name (10–1000 FPS; 0 = unlimited; WindowServer never capped)",
                icon: "speedometer"
            )

            NVCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Default Global FPS Cap")
                                .font(.callout.weight(.medium))
                            Text("Applies to all apps not listed below (0 = Unlimited).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Stepper(
                            value: Binding(
                                get: { parsedFps.globalLimit },
                                set: { next in
                                    let clamped = next < 10 ? 0 : min(next, 1000)
                                    let encoded = ConfigEngine.encodeFpsRules(globalLimit: clamped, appRules: parsedFps.appRules)
                                    viewModel.setValue(encoded, for: "fps-limit")
                                }
                            ),
                            in: 0...1000,
                            step: 10
                        ) {
                            Text(parsedFps.globalLimit == 0 ? "Unlimited" : "\(parsedFps.globalLimit) FPS")
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .frame(minWidth: 85, alignment: .trailing)
                        }
                    }

                    Divider()

                    HStack(spacing: 8) {
                        TextField("Process name (e.g. Minecraft, java)", text: $newFpsApp)
                            .textFieldStyle(.roundedBorder)
                        Button("Pick .app…") {
                            if let exec = viewModel.pickExecutableNameFromAppBundle() {
                                newFpsApp = exec
                            }
                        }
                        Stepper("\(newFpsValue) FPS", value: $newFpsValue, in: 10...1000, step: 10)
                            .frame(width: 135)
                        Button("Add Rule") {
                            addFpsRule()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(NVTheme.accent)
                        .disabled(newFpsApp.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if parsedFps.appRules.isEmpty {
                        Text("No per-app FPS overrides configured.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(parsedFps.appRules) { rule in
                            HStack {
                                Image(systemName: "app.fill")
                                    .foregroundStyle(NVTheme.accent)
                                Text(rule.appName)
                                    .font(.callout.monospaced())
                                Spacer()
                                Text(rule.limit == 0 ? "Unlimited" : "\(rule.limit) FPS")
                                    .font(.callout.monospacedDigit().weight(.semibold))
                                Button(role: .destructive) {
                                    var next = parsedFps.appRules
                                    next.removeAll { $0.appName == rule.appName }
                                    let encoded = ConfigEngine.encodeFpsRules(globalLimit: parsedFps.globalLimit, appRules: next)
                                    viewModel.setValue(encoded, for: "fps-limit")
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
    }

    private func addFpsRule() {
        let name = newFpsApp.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var rules = parsedFps.appRules.filter { $0.appName != name }
        rules.append(FpsRule(appName: name, limit: newFpsValue))
        let encoded = ConfigEngine.encodeFpsRules(globalLimit: parsedFps.globalLimit, appRules: rules)
        viewModel.setValue(encoded, for: "fps-limit")
        newFpsApp = ""
    }

    // MARK: - Sandboxed NVDEC Allowlist

    private var nvdecSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Hardware Video Decode Allowlist (NVMTL_SANDBOX_NVDEC)",
                subtitle: "Sandboxed apps permitted to use NVIDIA NVDEC hardware video decoding in-process",
                icon: "film.fill"
            )

            NVCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("Process name (e.g. Stremio, IINA)", text: $newNvdecApp)
                            .textFieldStyle(.roundedBorder)
                        Button("Pick .app…") {
                            if let exec = viewModel.pickExecutableNameFromAppBundle() {
                                newNvdecApp = exec
                            }
                        }
                        Button("Add App") {
                            let name = newNvdecApp.trimmingCharacters(in: .whitespaces)
                            guard !name.isEmpty else { return }
                            var next = sandboxNvdecList
                            if !next.contains(name) { next.append(name) }
                            viewModel.setValue(next.joined(separator: ","), for: "sandbox-nvdec")
                            newNvdecApp = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(NVTheme.accent)
                        .disabled(newNvdecApp.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if sandboxNvdecList.isEmpty {
                        Text("No sandboxed apps currently allowlisted.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        FlowChipRow(items: sandboxNvdecList) { item in
                            let next = sandboxNvdecList.filter { $0 != item }
                            viewModel.setValue(next.isEmpty ? nil : next.joined(separator: ","), for: "sandbox-nvdec")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Video Codecs

    private var videoCodecSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Video Hardware Acceleration",
                subtitle: "Bundled VideoToolbox NVENC & WebKit NVDEC settings in nvrm610.conf",
                icon: "play.rectangle.fill"
            )

            NVCard {
                VStack(spacing: 0) {
                    ForEach(Array(videoToggles.enumerated()), id: \.element.id) { idx, desc in
                        SettingRowView(descriptor: desc, viewModel: viewModel)
                        if idx < videoToggles.count - 1 {
                            Divider().padding(.vertical, 8)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Multi-GPU Card Assignment

    private var multiGpuSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Multi-GPU Assignment (NVMTL_CARD)",
                subtitle: "Route specific apps to a secondary NVIDIA GPU (0 = primary, 1..7 = secondary)",
                icon: "square.stack.3d.up.fill"
            )

            NVCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("Process name (e.g. Blender)", text: $newCardApp)
                            .textFieldStyle(.roundedBorder)
                        Button("Pick .app…") {
                            if let exec = viewModel.pickExecutableNameFromAppBundle() {
                                newCardApp = exec
                            }
                        }
                        Picker("GPU", selection: $newCardIndex) {
                            ForEach(0..<8, id: \.self) { idx in
                                Text("GPU \(idx)").tag(idx)
                            }
                        }
                        .frame(width: 110)
                        Button("Assign") {
                            let name = newCardApp.trimmingCharacters(in: .whitespaces)
                            guard !name.isEmpty else { return }
                            var next = parsedCards.appRules.filter { $0.appName != name }
                            next.append(CardRule(appName: name, gpuIndex: newCardIndex))
                            let encoded = ConfigEngine.encodeCardRules(globalCard: parsedCards.globalCard, appRules: next)
                            viewModel.setValue(encoded, for: "card")
                            newCardApp = ""
                        }
                        .buttonStyle(.bordered)
                        .disabled(newCardApp.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if parsedCards.appRules.isEmpty {
                        Text("All apps use the primary GPU (0).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(parsedCards.appRules) { rule in
                            HStack {
                                Text(rule.appName)
                                    .font(.callout.monospaced())
                                Spacer()
                                StatusPill(text: "GPU \(rule.gpuIndex)", color: NVTheme.cyan)
                                Button {
                                    let next = parsedCards.appRules.filter { $0.appName != rule.appName }
                                    let encoded = ConfigEngine.encodeCardRules(globalCard: parsedCards.globalCard, appRules: next)
                                    viewModel.setValue(encoded, for: "card")
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct FlowChipRow: View {
    let items: [String]
    let onRemove: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.self) { item in
                HStack(spacing: 6) {
                    Text(item)
                        .font(.caption.monospaced())
                    Button {
                        onRemove(item)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(NVTheme.accentSoft, in: Capsule())
                .foregroundStyle(NVTheme.accent)
            }
            Spacer()
        }
    }
}
