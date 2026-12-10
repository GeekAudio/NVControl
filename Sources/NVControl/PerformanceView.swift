import NVControlCore
import SwiftUI

struct PerformanceView: View {
    @Bindable var viewModel: AppViewModel
    private var l: L10n { viewModel.l10n }

    private var vramSettings: [SettingDescriptor] {
        filter(["color-compression", "local-map-sysmem", "shared-vram", "shared-vram-budget", "vram-headroom", "vram-spill", "private-pool", "image-pool"])
    }

    private var engineSettings: [SettingDescriptor] {
        filter(["gpu-boost", "nvk-zcull", "nvk-depth-compr", "nvk-transfer-queue", "game-priority"])
    }

    private var dlssRtSettings: [SettingDescriptor] {
        filter(["dlss", "dlss-preset", "dlss-rr", "dlss-fg", "hwrt", "ws-rt-gate"])
    }

    private var pipelineSettings: [SettingDescriptor] {
        filter(["hazard", "hazard-dispatch", "image-layout-general", "gdq-dq", "pretranslate", "pretranslate-threads", "pipeline-threads"])
    }

    private var latencySettings: [SettingDescriptor] {
        filter(["queue-depth", "shader-cache-mb", "app-profiles", "gpu-accounting"])
    }

    private var kernelSettings: [SettingDescriptor] {
        filter(DriverCatalog.all.filter { $0.group == .kernel }.map(\.id))
    }

    private func filter(_ ids: [String]) -> [SettingDescriptor] {
        let items = ids.compactMap { DriverCatalog.byId[$0] }
        let q = viewModel.performanceSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter { d in
            d.key.lowercased().contains(q)
                || d.title.lowercased().contains(q)
                || d.subtitle.lowercased().contains(q)
                || l.settingTitle(d).lowercased().contains(q)
                || l.settingSubtitle(d).lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                searchAndCacheRow

                if viewModel.performanceSearchText.isEmpty {
                    liveKernelTogglesCard
                }

                if !vramSettings.isEmpty {
                    ProGroupCard(title: l.t("VRAM, Nén màu & Bộ nhớ Shared", "VRAM, Compression & Shared Memory"), icon: "memorychip") {
                        settingsList(vramSettings)
                    }
                }

                if !engineSettings.isEmpty {
                    ProGroupCard(title: l.t("NVK Engine & Tăng xung GPU", "NVK Engine & GPU Boost"), icon: "flame") {
                        settingsList(engineSettings)
                    }
                }

                if !dlssRtSettings.isEmpty {
                    ProGroupCard(title: l.t("DLSS / MetalFX & Ray Tracing", "DLSS / MetalFX & Ray Tracing"), icon: "sparkles") {
                        VStack(spacing: 0) {
                            dlssRtLiveTestBanner
                            Rectangle().fill(NVTheme.hairline).frame(height: 1)
                            settingsList(dlssRtSettings)
                        }
                    }
                }

                if !pipelineSettings.isEmpty {
                    ProGroupCard(title: l.t("Pipeline Metal, Hazard & Compute GDQ", "Metal Pipeline, Hazard & Compute GDQ"), icon: "cpu") {
                        settingsList(pipelineSettings)
                    }
                }

                if !latencySettings.isEmpty {
                    ProGroupCard(title: l.t("Độ trễ, Shader Cache & Tiện ích", "Latency, Shader Cache & Profiles"), icon: "bolt") {
                        settingsList(latencySettings)
                    }
                }

                if !kernelSettings.isEmpty {
                    ProGroupCard(title: l.t("Kernel NVRM & Nguồn Laptop (Cần khởi động lại)", "NVRM Kernel & Laptop Power (Reboot Required)"), icon: "gearshape.2") {
                        settingsList(kernelSettings)
                    }
                }

                if vramSettings.isEmpty && engineSettings.isEmpty && dlssRtSettings.isEmpty && pipelineSettings.isEmpty && latencySettings.isEmpty && kernelSettings.isEmpty {
                    ProCard(padding: 20) {
                        Text(l.t("Không tìm thấy tùy chọn nào khớp \"\(viewModel.performanceSearchText)\".", "No settings match \"\(viewModel.performanceSearchText)\"."))
                            .font(.system(size: 12.5))
                            .foregroundStyle(NVTheme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, viewModel.hasPendingChanges ? 84 : 24)
        }
    }

    private var searchAndCacheRow: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(NVTheme.textTertiary)
                TextField(
                    l.t("Tìm nhanh tùy chọn hoặc tên cờ (vd: DLSS, ZCULL, BAR1, GDQ, Boost, RTD3…)",
                        "Filter settings or flag names (e.g. DLSS, ZCULL, BAR1, GDQ, Boost, RTD3…)"),
                    text: $viewModel.performanceSearchText
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                if !viewModel.performanceSearchText.isEmpty {
                    Button {
                        viewModel.performanceSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(NVTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))

            if viewModel.performanceSearchText.isEmpty {
                ProCard(padding: 15) {
                    HStack(spacing: 14) {
                        Image(systemName: "internaldrive")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(NVTheme.textSecondary)
                            .frame(width: 34, height: 34)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.t("Bộ nhớ đệm Shader (SPIR-V & AIR)", "Shader Cache Storage (SPIR-V & AIR)"))
                                .font(.system(size: 13, weight: .medium))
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
                            HStack(spacing: 5) {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                Text(l.t("Dọn Shader Cache", "Clear Cache"))
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(NVTheme.textPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.isApplying)
                    }
                }
            }
        }
    }

    private var liveKernelTogglesCard: some View {
        let lc = viewModel.liveControls
        let hasAny = lc.tgpEnable != nil || lc.flipInterval != nil || lc.iopAsync != nil || lc.surfaceGpuOn != nil || lc.vramPrezero != nil
        return Group {
            if hasAny {
                ProGroupCard(title: l.t("Điều khiển Kernel trực tiếp (Áp dụng ngay · Không reboot)", "Live Kernel Controls (Instant · No Reboot)"), icon: "bolt.horizontal") {
                    VStack(spacing: 0) {
                        if let tgp = lc.tgpEnable {
                            liveSysctlRow(
                                title: l.t("TGP Boost động Laptop (debug.nvrm_tgp_enable)", "Live Laptop TGP Boost (debug.nvrm_tgp_enable)"),
                                subtitle: l.t("Bật = tăng trần công suất tối đa khi cắm sạc; Tắt = hạ về công suất nền VBIOS mát máy ngay lập tức.", "On = full AC TGP boost; Off = immediate cool VBIOS base power limit."),
                                isOn: tgp != 0,
                                sysctlName: "debug.nvrm_tgp_enable"
                            )
                            Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                        if let flip = lc.flipInterval {
                            liveSysctlRow(
                                title: l.t("Zero-Copy Flip VSync (debug.nvrmfb_flip_interval)", "Zero-Copy Flip VSync (debug.nvrmfb_flip_interval)"),
                                subtitle: l.t("Bật (1) = đồng bộ VSync mượt desktop; Tắt (0) = lật khung hình tức thì giảm độ trễ.", "On (1) = VSync-paced desktop; Off (0) = immediate low-latency flip."),
                                isOn: flip != 0,
                                sysctlName: "debug.nvrmfb_flip_interval"
                            )
                            Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                        if let asyncFlip = lc.iopAsync {
                            liveSysctlRow(
                                title: l.t("Async Compositor Present (debug.nvaccel_iop_async)", "Async Compositor Present (debug.nvaccel_iop_async)"),
                                subtitle: l.t("Bật (1) = WindowServer đẩy khung hình bất đồng bộ mượt hơn; Tắt (0) = đồng bộ cũ.", "On (1) = asynchronous Apple-style swap; Off (0) = legacy synchronous flip."),
                                isOn: asyncFlip != 0,
                                sysctlName: "debug.nvaccel_iop_async"
                            )
                            if lc.surfaceGpuOn != nil || lc.vramPrezero != nil {
                                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                            }
                        }
                        if let sg = lc.surfaceGpuOn {
                            liveSysctlRow(
                                title: l.t("Surface GPU Tracking (debug.nvaccel_surface_gpu_on)", "Surface GPU Tracking (debug.nvaccel_surface_gpu_on)"),
                                subtitle: l.t("Bật (1) = đồng bộ IOSurface bằng dấu GPU giảm khựng kéo/thu nhỏ cửa sổ.", "On (1) = GPU-tracked IOSurface completion for smoother window compositing."),
                                isOn: sg != 0,
                                sysctlName: "debug.nvaccel_surface_gpu_on"
                            )
                            if lc.vramPrezero != nil {
                                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                            }
                        }
                        if let pz = lc.vramPrezero {
                            let k = viewModel.kernel
                            let statsText = (k.vramPrezeroHits + k.vramPrezeroMisses) > 0
                                ? String(format: " (%.1f%% hit · %.0f MB pool)", k.vramPrezeroHitRatePct, k.vramPrezeroPoolMiB)
                                : ""
                            liveSysctlRow(
                                title: l.t("Pool Pre-Zero VRAM (debug.nvrmfb_vram_prezero)", "VRAM Pre-Zero Pool (debug.nvrmfb_vram_prezero)"),
                                subtitle: l.t("Bật (1) = xóa trắng sẵn bề mặt VRAM chạy ngầm (v3.4+) giúp cấp phát surface tức thì\(statsText).", "On (1) = background VRAM surface pre-zeroing (v3.4+) for instant allocations\(statsText)."),
                                isOn: pz != 0,
                                sysctlName: "debug.nvrmfb_vram_prezero"
                            )
                        }
                    }
                }
            }
        }
    }

    private func liveSysctlRow(title: String, subtitle: String, isOn: Bool, sysctlName: String) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(NVTheme.textPrimary)
                    StatusPill(text: l.t("Áp dụng ngay", "Instant"), tone: .positive)
                }
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(NVTheme.textSecondary)
            }
            Spacer(minLength: 16)
            Toggle("", isOn: Binding(
                get: { isOn },
                set: { next in
                    Task { await viewModel.toggleLiveSysctl(name: sysctlName, enabled: next) }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(NVTheme.accent)
            .disabled(viewModel.isApplying)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var dlssCapabilityLabel: String {
        let ver = viewModel.gpuInfo.dlssVersion.map { "v\($0)" } ?? "NGX"
        var caps = ["SR"]
        if viewModel.gpuInfo.dlssHasRayReconstruction { caps.append("RR") }
        if viewModel.gpuInfo.dlssHasFrameGen { caps.append("FG") }
        return "DLSS 4 \(ver) · \(caps.joined(separator: "+"))"
    }

    private var dlssRtLiveTestBanner: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if viewModel.gpuInfo.dlssInstalled {
                        StatusPill(text: dlssCapabilityLabel, tone: .positive)
                    } else {
                        StatusPill(text: l.t("Chưa cài /Library/NullMoth/dlss", "/Library/NullMoth/dlss missing"), tone: .warning)
                    }
                    StatusPill(
                        text: viewModel.gpuInfo.supportsRaytracing
                            ? l.t("Metal BVH RT: Sẵn sàng", "Metal BVH RT: Ready")
                            : l.t("Metal RT: Không hỗ trợ", "Metal RT: Unavailable"),
                        tone: viewModel.gpuInfo.supportsRaytracing ? .neutral : .warning
                    )
                }
                Text(l.t(
                    "Mở cảnh 3D thời gian thực kiểm chứng trực tiếp NVIDIA DLSS 4 (chia đôi màn hình) và phản chiếu/bóng đổ Metal BVH Ray Tracing.",
                    "Launch live 3D showcase to verify NVIDIA DLSS 4 split-screen upscaling and real Metal BVH Ray Tracing reflections & shadows."
                ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(NVTheme.textSecondary)
            }

            Spacer(minLength: 10)

            HStack(spacing: 8) {
                Button {
                    viewModel.openGPUDemo(mode: .dlssSplit)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                        Text(l.t("Test DLSS 4", "Test DLSS 4"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(NVTheme.accent)
                    .padding(.horizontal, 11)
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
                    HStack(spacing: 5) {
                        Image(systemName: "rays")
                            .font(.system(size: 11, weight: .medium))
                        Text(l.t("Test Ray Tracing", "Test Ray Tracing"))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(NVTheme.textPrimary)
                    .padding(.horizontal, 11)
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
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(NVTheme.canvasBg.opacity(0.45))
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
