import NVControlCore
import SwiftUI

struct PerformanceView: View {
    @Bindable var viewModel: AppViewModel

    private var perfSettings: [SettingDescriptor] {
        DriverCatalog.all.filter {
            $0.group == .performance && $0.id != "fps-limit" && $0.id != "card"
        }
    }

    private var kernelSettings: [SettingDescriptor] {
        DriverCatalog.all.filter { $0.group == .kernel }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeaderView(
                    title: "3D, Metal & Vulkan Performance",
                    subtitle: "Written strictly inside `# --- my settings, kept on update ---` in nvrm610.conf",
                    icon: "cpu.fill"
                )

                shaderCacheBar

                NVCard {
                    VStack(spacing: 0) {
                        ForEach(Array(perfSettings.enumerated()), id: \.element.id) { idx, desc in
                            SettingRowView(descriptor: desc, viewModel: viewModel)
                            if idx < perfSettings.count - 1 {
                                Divider().padding(.vertical, 8)
                            }
                        }
                    }
                }

                SectionHeaderView(
                    title: "Kernel & Power Management",
                    subtitle: "NVRM.kext boot arguments (changes take effect after reboot)",
                    icon: "memorychip.fill"
                )

                NVCard {
                    VStack(spacing: 0) {
                        ForEach(Array(kernelSettings.enumerated()), id: \.element.id) { idx, desc in
                            SettingRowView(descriptor: desc, viewModel: viewModel)
                            if idx < kernelSettings.count - 1 {
                                Divider().padding(.vertical, 8)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private var shaderCacheBar: some View {
        NVCard {
            HStack(spacing: 14) {
                Image(systemName: "internaldrive.fill")
                    .font(.title3)
                    .foregroundStyle(NVTheme.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shader Cache Storage (SPIR-V & AIR)")
                        .font(.callout.weight(.semibold))
                    Text("Currently using \(ByteCountFormatter.string(fromByteCount: viewModel.shaderCacheBytes, countStyle: .file)) across system and user shader caches.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Clear Shader Cache") {
                    Task { await viewModel.clearShaderCaches() }
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isApplying)
            }
        }
    }
}
