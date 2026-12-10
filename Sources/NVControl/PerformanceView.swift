import NVControlCore
import SwiftUI

struct PerformanceView: View {
    @Bindable var viewModel: AppViewModel
    private var l: L10n { viewModel.l10n }

    private var vramSettings: [SettingDescriptor] {
        ["color-compression", "local-map-sysmem", "shared-vram", "shared-vram-budget", "private-pool", "image-pool"]
            .compactMap { DriverCatalog.byId[$0] }
    }

    private var pipelineSettings: [SettingDescriptor] {
        ["hazard", "hazard-dispatch", "image-layout-general", "gdq-dq", "pretranslate", "pretranslate-threads", "pipeline-threads"]
            .compactMap { DriverCatalog.byId[$0] }
    }

    private var latencySettings: [SettingDescriptor] {
        ["queue-depth", "shader-cache-mb", "app-profiles", "gpu-accounting"]
            .compactMap { DriverCatalog.byId[$0] }
    }

    private var kernelSettings: [SettingDescriptor] {
        DriverCatalog.all.filter { $0.group == .kernel }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                shaderCacheBar

                ProGroupCard(title: l.t("VRAM, Nén màu & Bộ nhớ Shared", "VRAM, Compression & Shared Memory"), icon: "memorychip.fill", accent: NVTheme.emeraldBright) {
                    settingsList(vramSettings)
                }

                ProGroupCard(title: l.t("Pipeline Metal, Hazard & Compute GDQ", "Metal Pipeline, Hazard & Compute GDQ"), icon: "cpu.fill", accent: NVTheme.cyan) {
                    settingsList(pipelineSettings)
                }

                ProGroupCard(title: l.t("Độ trễ, Shader Cache & Tiện ích", "Latency, Shader Cache & Profiles"), icon: "bolt.fill", accent: NVTheme.violet) {
                    settingsList(latencySettings)
                }

                ProGroupCard(title: l.t("Kernel NVRM & Nguồn (Cần khởi động lại)", "NVRM Kernel & Power (Reboot Required)"), icon: "gearshape.2.fill", accent: NVTheme.amber) {
                    settingsList(kernelSettings)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, viewModel.hasPendingChanges ? 84 : 24)
        }
    }

    private var shaderCacheBar: some View {
        ProCard(padding: 16) {
            HStack(spacing: 14) {
                Image(systemName: "internaldrive.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(NVTheme.cyan)
                    .frame(width: 38, height: 38)
                    .background(NVTheme.cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(l.t("Bộ nhớ đệm Shader (SPIR-V & AIR)", "Shader Cache Storage (SPIR-V & AIR)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(l.t(
                        "Đang chiếm \(ByteCountFormatter.string(fromByteCount: viewModel.shaderCacheBytes, countStyle: .file)) trong thư mục cache hệ thống & người dùng.",
                        "Using \(ByteCountFormatter.string(fromByteCount: viewModel.shaderCacheBytes, countStyle: .file)) across system and user shader caches."
                    ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer()
                Button {
                    Task { await viewModel.clearShaderCaches() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                        Text(l.t("Dọn Shader Cache", "Clear Cache"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(NVTheme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isApplying)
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
