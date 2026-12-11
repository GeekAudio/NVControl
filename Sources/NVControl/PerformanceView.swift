import NVControlCore
import SwiftUI

struct PerformanceView: View {
    @Bindable var viewModel: AppViewModel
    private var l: L10n { viewModel.l10n }

    private var vramSettings: [SettingDescriptor] {
        filter(["color-compression", "local-map-sysmem", "nvk-bar-vram", "shared-vram", "shared-vram-budget", "vram-headroom", "surfin-stage-batch", "vram-spill", "private-pool", "image-pool"])
    }

    private var engineSettings: [SettingDescriptor] {
        filter(["gpu-boost", "maxpower-mw", "event-wait", "nvk-zcull", "nvk-depth-compr", "nvk-transfer-queue", "game-priority", "game-lower-bg"])
    }

    private var dlssRtSettings: [SettingDescriptor] {
        filter(["dlss", "dlss-preset", "dlss-rr", "dlss-fg", "hwrt", "nvk-hwrt-query", "nvk-curves", "ws-rt-gate"])
    }

    private var aiMlSettings: [SettingDescriptor] {
        filter(["nvconv", "nvconv-tc64", "nvconv-mma", "nvconv-tf32"])
    }

    private var pipelineSettings: [SettingDescriptor] {
        filter(["hazard", "hazard-dispatch", "image-layout-general", "gdq-dq", "pretranslate", "pretranslate-threads", "pipeline-threads"])
    }

    private var latencySettings: [SettingDescriptor] {
        filter(["queue-depth", "shader-cache-mb", "app-profiles", "angle-metal", "metal4", "gpu-accounting"])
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
            LazyVStack(alignment: .leading, spacing: 18) {
                searchAndCacheRow

                if viewModel.performanceSearchText.isEmpty {
                    liveKernelTogglesCard
                    liveZinkControlsCard
                    nullMothGameModeCard
                    s3SleepControlCard
                    macOSSmoothnessCard
                }

                if !vramSettings.isEmpty {
                    ProGroupCard(title: l.t("VRAM、颜色压缩、BAR1 与共享内存", "VRAM, Compression, BAR1 & Shared Memory"), icon: "memorychip") {
                        settingsList(vramSettings)
                    }
                }

                if !engineSettings.isEmpty {
                    ProGroupCard(title: l.t("NVK 引擎、桌面功耗与 GPU 升频", "NVK Engine, Desktop Power & GPU Boost"), icon: "flame") {
                        settingsList(engineSettings)
                    }
                }

                if !dlssRtSettings.isEmpty {
                    ProGroupCard(title: l.t("DLSS / MetalFX 与光线追踪", "DLSS / MetalFX & Ray Tracing"), icon: "sparkles") {
                        VStack(spacing: 0) {
                            dlssRtLiveTestBanner
                            Rectangle().fill(NVTheme.hairline).frame(height: 1)
                            settingsList(dlssRtSettings)
                        }
                    }
                }

                if !aiMlSettings.isEmpty {
                    ProGroupCard(title: l.t("AI / CoreML 与 Tensor Core 加速（NVConv）", "AI / CoreML & Tensor-Core Acceleration (NVConv)"), icon: "brain.head.profile") {
                        settingsList(aiMlSettings)
                    }
                }

                if !pipelineSettings.isEmpty {
                    ProGroupCard(title: l.t("Metal 管线、资源依赖跟踪与 GDQ 计算", "Metal Pipeline, Hazard & Compute GDQ"), icon: "cpu") {
                        settingsList(pipelineSettings)
                    }
                }

                if !latencySettings.isEmpty {
                    ProGroupCard(title: l.t("延迟、着色器缓存与配置", "Latency, Shader Cache & Profiles"), icon: "bolt") {
                        settingsList(latencySettings)
                    }
                }

                if !kernelSettings.isEmpty {
                    ProGroupCard(title: l.t("NVRM 内核、Turing / Small-BAR 与电源（需要重启）", "NVRM Kernel, Turing / Small-BAR & Power (Reboot Required)"), icon: "gearshape.2") {
                        settingsList(kernelSettings)
                    }
                }

                if vramSettings.isEmpty && engineSettings.isEmpty && dlssRtSettings.isEmpty && aiMlSettings.isEmpty && pipelineSettings.isEmpty && latencySettings.isEmpty && kernelSettings.isEmpty {
                    ProCard(padding: 20) {
                        Text(l.t("未找到匹配“\(viewModel.performanceSearchText)”的设置。", "No settings match \"\(viewModel.performanceSearchText)\"."))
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
                    l.t("快速筛选设置或参数名（例如：DLSS、Small-BAR、Turing、NVConv、TF32、MaxPower、noflip…）",
                        "Filter settings or flag names (e.g. DLSS, Small-BAR, Turing, NVConv, TF32, MaxPower, noflip…)"),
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
                            Text(l.t("着色器缓存（SPIR-V 与 AIR）", "Shader Cache Storage (SPIR-V & AIR)"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(NVTheme.textPrimary)
                            Text(l.t(
                                "系统与用户着色器缓存共占用 \(ByteCountFormatter.string(fromByteCount: viewModel.shaderCacheBytes, countStyle: .file))。",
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
                                Text(l.t("清理着色器缓存", "Clear Cache"))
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
        let hasAny = lc.tgpEnable != nil || lc.flipInterval != nil || lc.iopFlip != nil || lc.iopAsync != nil || lc.surfaceGpuOn != nil || lc.vramPrezero != nil
        return Group {
            if hasAny {
                ProGroupCard(title: l.t("实时内核控制（立即生效 · 无需重启）", "Live Kernel Controls (Instant · No Reboot)"), icon: "bolt.horizontal") {
                    VStack(spacing: 0) {
                        if let tgp = lc.tgpEnable {
                            liveSysctlRow(
                                title: l.t("笔记本动态 TGP Boost（debug.nvrm_tgp_enable）", "Live Laptop TGP Boost (debug.nvrm_tgp_enable)"),
                                subtitle: l.t("开启 = 接通电源时使用最高功耗上限；关闭 = 立即回到 VBIOS 基础功耗，降低温度。", "On = full AC TGP boost; Off = immediate cool VBIOS base power limit."),
                                isOn: tgp != 0,
                                sysctlName: "debug.nvrm_tgp_enable"
                            )
                            Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                        if let iopFlip = lc.iopFlip {
                            liveSysctlRow(
                                title: l.t("零拷贝扫描输出（debug.nvaccel_iop_flip）", "Zero-Copy Scanout Flip (debug.nvaccel_iop_flip)"),
                                subtitle: l.t("开启（1）= 直接从 VRAM 扫描输出，速度更快；关闭（0）= 立即切换到 copy-path，可在不重启的情况下测试 Turing / Small-BAR 闪烁。", "On (1) = fast direct VRAM scanout; Off (0) = instant copy-path fallback to test Turing / Small-BAR flicker without rebooting."),
                                isOn: iopFlip != 0,
                                sysctlName: "debug.nvaccel_iop_flip"
                            )
                            Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                        if let flip = lc.flipInterval {
                            liveSysctlRow(
                                title: l.t("零拷贝翻转垂直同步（debug.nvrmfb_flip_interval）", "Zero-Copy Flip VSync (debug.nvrmfb_flip_interval)"),
                                subtitle: l.t("开启（1）= 按 VSync 同步桌面；关闭（0）= 立即翻转，降低延迟。", "On (1) = VSync-paced desktop; Off (0) = immediate low-latency flip."),
                                isOn: flip != 0,
                                sysctlName: "debug.nvrmfb_flip_interval"
                            )
                            Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                        if let asyncFlip = lc.iopAsync {
                            liveSysctlRow(
                                title: l.t("合成器异步提交帧（debug.nvaccel_iop_async）", "Async Compositor Present (debug.nvaccel_iop_async)"),
                                subtitle: l.t("开启（1）= WindowServer 异步提交帧，更流畅；关闭（0）= 使用旧版同步翻转。", "On (1) = asynchronous Apple-style swap; Off (0) = legacy synchronous flip."),
                                isOn: asyncFlip != 0,
                                sysctlName: "debug.nvaccel_iop_async"
                            )
                            if lc.surfaceGpuOn != nil || lc.vramPrezero != nil {
                                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                            }
                        }
                        if let sg = lc.surfaceGpuOn {
                            liveSysctlRow(
                                title: l.t("跟踪 IOSurface 的 GPU 完成状态（debug.nvaccel_surface_gpu_on）", "Surface GPU Tracking (debug.nvaccel_surface_gpu_on)"),
                                subtitle: l.t("开启（1）= 使用 GPU 标记同步 IOSurface，减少拖动/缩放窗口时的卡顿。", "On (1) = GPU-tracked IOSurface completion for smoother window compositing."),
                                isOn: sg != 0,
                                sysctlName: "debug.nvaccel_surface_gpu_on"
                            )
                            if lc.vramPrezero != nil {
                                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                            }
                        }
                        if let pz = lc.vramPrezero {
                            LivePrezeroSysctlRow(viewModel: viewModel, isOn: pz != 0)
                        }
                    }
                }
            }
        }
    }

    private var nullMothGameModeCard: some View {
        let gm = viewModel.gameModeStatus
        let visible = gm.serviceInstalled || gm.daemonPlistExists || gm.indicatorPlistExists
        let gpOff = viewModel.savedValues["game-priority"] == "0"
        let bgOff = viewModel.savedValues["game-lower-bg"] == "0"
        let isEnabled = gm.isAnyServiceRunning || !(gpOff && bgOff && !gm.serviceInstalled)
        let activeRunning = gm.isAnyServiceRunning

        return Group {
            if visible {
                ProGroupCard(
                    title: l.t("NullMoth Game Mode（立即生效 · 无需重启）", "NullMoth Game Mode (Live Control · No Reboot)"),
                    icon: "gamecontroller"
                ) {
                    VStack(spacing: 0) {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 7) {
                                    Text(l.t("游戏时自动优化 CPU 与 GPU（NullMoth Game Mode）", "Automatic Game Mode Service & GPU Scheduling"))
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(NVTheme.textPrimary)

                                    if activeRunning {
                                        StatusPill(
                                            text: gm.gameCurrentlyActive
                                                ? l.t("游戏运行中已激活", "Game Active Now")
                                                : l.t("已启用", "Enabled"),
                                            tone: .positive,
                                            icon: "bolt.fill"
                                        )
                                    } else if gpOff && bgOff {
                                        StatusPill(text: l.t("已完全关闭", "Fully Disabled"), tone: .neutral)
                                    } else {
                                        StatusPill(
                                            text: l.t("服务已停止（GPU 覆盖尚未关闭）", "Service Stopped"),
                                            tone: .warning
                                        )
                                    }
                                }
                                Text(l.t(
                                    "关闭此开关会停止 com.nullmoth.gamemode daemon 与菜单栏指示器，恢复进程优先级，并将 NVMTL_GAME_GPU_PRIORITY=0 与 NVMTL_GAME_LOWER_BACKGROUND=0 写入 nvrm610.conf。",
                                    "Turning this off stops com.nullmoth.gamemode daemon + Menu Bar indicator, restores running processes, and writes NVMTL_GAME_GPU_PRIORITY=0 + NVMTL_GAME_LOWER_BACKGROUND=0 in nvrm610.conf."
                                ))
                                .font(.system(size: 11.5))
                                .foregroundStyle(NVTheme.textSecondary)
                            }
                            Spacer(minLength: 16)
                            if viewModel.isTogglingGameMode {
                                ProgressView().controlSize(.small)
                            } else {
                                Toggle("", isOn: Binding(
                                    get: { activeRunning || !gpOff || !bgOff },
                                    set: { next in
                                        Task { await viewModel.setNullMothGameModeEnabled(next) }
                                    }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(NVTheme.accent)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if activeRunning || !(gpOff && bgOff) {
                            Rectangle().fill(NVTheme.hairline).frame(height: 1)
                            HStack(spacing: 10) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(NVTheme.textTertiary)
                                Text(l.t(
                                    "状态：Daemon \(gm.daemonLoaded ? "运行中" : "已停止") · Indicator \(gm.indicatorLoaded ? "运行中" : "已停止") · GPU Priority=\(viewModel.savedValues["game-priority"] ?? "auto(1)") · Lower BG=\(viewModel.savedValues["game-lower-bg"] ?? "auto(1)")。",
                                    "State: Daemon \(gm.daemonLoaded ? "running" : "stopped") · Indicator \(gm.indicatorLoaded ? "running" : "stopped") · GPU Priority=\(viewModel.savedValues["game-priority"] ?? "auto(1)") · Lower BG=\(viewModel.savedValues["game-lower-bg"] ?? "auto(1)")."
                                ))
                                .font(.system(size: 11))
                                .foregroundStyle(NVTheme.textTertiary)
                                Spacer()
                                Button {
                                    Task { await viewModel.setNullMothGameModeEnabled(false) }
                                } label: {
                                    Text(l.t("立即关闭 Game Mode", "Disable Game Mode"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(NVTheme.warning)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(NVTheme.warning.opacity(0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.warning.opacity(0.35), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .disabled(viewModel.isTogglingGameMode || isEnabled == false)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                        }
                    }
                }
            }
        }
    }

    private var s3SleepControlCard: some View {
        let s3 = viewModel.s3Status
        let s3FixDraftOn = viewModel.value(for: "nvrm-s3-fix") == "1"
        let s3FixChanged = (viewModel.savedValues["nvrm-s3-fix"] == "1") != s3FixDraftOn
        let nopmConflict = viewModel.value(for: "nvrm-nopm") == "1"

        let profileLabel: String = switch s3.profileKind {
        case .laptopMux:
            l.t("笔记本独显 + ACPI eDP MUX", "Laptop dGPU + ACPI eDP MUX")
        case .laptopDgpuOnly:
            l.t("笔记本仅独显（无核显）", "Laptop dGPU-only (no iGPU)")
        case .desktopExternal:
            l.t("台式机或外接显示器 + 核显", "Desktop / External Monitor + iGPU")
        case .unknown:
            l.t("ACPI 显卡拓扑未知", "ACPI GPU Topology Unknown")
        }

        return ProGroupCard(
            title: l.t("S3 睡眠与显示唤醒", "S3 Sleep & Display Wake Control (Universal)"),
            icon: "moon.stars"
        ) {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text(profileLabel)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(NVTheme.textPrimary)

                            if !s3.driverReleaseKey.isEmpty {
                                StatusPill(text: "NVRM v\(s3.driverReleaseKey)", tone: .neutral)
                            }

                            if s3.deepIdleSupported == true {
                                StatusPill(
                                    text: l.t("深度空闲（S0ix）已开启", "Deep Idle (S0ix): Active"),
                                    tone: .warning
                                )
                            } else {
                                StatusPill(
                                    text: l.t("ACPI S3 已就绪", "ACPI S3: Ready"),
                                    tone: .positive
                                )
                            }
                        }
                        if !s3.gpuAcpiPath.isEmpty {
                            Text(s3.gpuAcpiPath)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(NVTheme.textSecondary)
                                .textSelection(.enabled)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider().overlay(NVTheme.hairline)

                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            Text(l.t("S3 唤醒后恢复显示（nvrms3fix=1）", "Universal S3 Wake Recovery (nvrms3fix=1)"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(NVTheme.textPrimary)
                            if !s3.nvrmKextSupportsS3Fix {
                                StatusPill(text: l.t("NVRM.kext 尚未应用 S3 补丁", "NVRM.kext Unpatched"), tone: .warning, icon: "exclamationmark.triangle.fill")
                            } else if s3.anyS3FixBootArgActive {
                                StatusPill(text: l.t("已开启（Kext 已修补）", "Active (Patched Kext)"), tone: .positive, icon: "checkmark.circle.fill")
                            } else {
                                StatusPill(text: l.t("Kext 已修补 · 已关闭", "Patched Kext · Off"), tone: .neutral)
                            }
                            if s3FixChanged {
                                StatusPill(text: l.t("待应用并重启", "Pending Apply + Reboot"), tone: .warning)
                            }
                        }
                        Text(l.t(
                            "使用已修补的 NVRM，在 S3 唤醒时等待 PCIe D0 稳定，并恢复 ACPI eDP MUX（MXDM/MXDS/LRST）及 DP/HDMI 的 EDID 和热插拔状态。",
                            "Enables PCIe D0 settle, dynamic ACPI eDP MUX recovery (MXDM/MXDS/LRST), and DP/HDMI EDID/hotplug restore on patched NVRM."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textSecondary)

                        if !s3.nvrmKextSupportsS3Fix {
                            Text(l.t(
                                "当前 NVRM.kext 尚未包含 S3 补丁。点击下方按钮可下载与驱动匹配的 NVRM.kext 和 NVRMFB.kext，校验 SHA-256，备份 AuxKC 后安装。",
                                "Installed NVRM.kext is unpatched. Click below to auto-download the matching NVRM.kext + NVRMFB.kext pair, verify SHA-256, back up AuxKC, and install."
                            ))
                            .font(.system(size: 11))
                            .foregroundStyle(NVTheme.warning)

                            VStack(alignment: .leading, spacing: 6) {
                                if viewModel.isInstallingS3Kexts {
                                    HStack(spacing: 10) {
                                        if let progress = viewModel.s3InstallProgress {
                                            ProgressView(value: progress)
                                                .progressViewStyle(.linear)
                                                .tint(NVTheme.accent)
                                                .frame(maxWidth: 260)
                                        } else {
                                            ProgressView()
                                                .progressViewStyle(.linear)
                                                .tint(NVTheme.accent)
                                                .frame(maxWidth: 260)
                                        }
                                        Button {
                                            viewModel.cancelS3KextInstall()
                                        } label: {
                                            Text(l.t("取消", "Cancel"))
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(NVTheme.textSecondary)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Text(viewModel.s3InstallStageText ?? l.t("正在处理…", "Working..."))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(NVTheme.textSecondary)
                                        .monospacedDigit()
                                } else {
                                    let verSuffix = s3.driverReleaseKey.isEmpty ? "" : " (v\(s3.driverReleaseKey))"
                                    Button {
                                        Task { await viewModel.installMatchingS3Kexts() }
                                    } label: {
                                        Label(
                                            l.t("下载并安装两个 S3 Kext\(verSuffix)", "Auto-Install 2 S3 Kexts\(verSuffix)"),
                                            systemImage: "arrow.down.circle.fill"
                                        )
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(NVTheme.accent)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(NVTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.accent.opacity(0.38), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)

                                    if let errDetail = viewModel.s3InstallErrorDetail, !errDetail.isEmpty {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 8) {
                                                Text(l.t("S3 Kext 安装错误", "S3 Kext Install Error:"))
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(NVTheme.danger)
                                                Spacer()
                                                Button {
                                                    viewModel.copyS3InstallError()
                                                } label: {
                                                    Label(l.t("复制错误", "Copy Error"), systemImage: "doc.on.doc")
                                                        .font(.system(size: 10.5, weight: .medium))
                                                        .foregroundStyle(NVTheme.textPrimary)
                                                }
                                                .buttonStyle(.plain)
                                                Button {
                                                    viewModel.s3InstallError = nil
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 10, weight: .semibold))
                                                        .foregroundStyle(NVTheme.textSecondary)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            Text(errDetail)
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(NVTheme.textSecondary)
                                                .textSelection(.enabled)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .padding(10)
                                        .background(NVTheme.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.danger.opacity(0.28), lineWidth: 1))
                                    }
                                }
                            }
                            .padding(.top, 2)
                        }

                        if nopmConflict && s3FixDraftOn {
                            Text(l.t(
                                "当前启用了 -nvrmnopm，NVRM 的睡眠与唤醒钩子已禁用。测试完整 S3 流程前需移除该启动参数。",
                                "Warning: -nvrmnopm is active and bypasses NVRM sleep/wake hooks. Disable -nvrmnopm to use full S3 wake recovery."
                            ))
                            .font(.system(size: 11))
                            .foregroundStyle(NVTheme.warning)
                        }

                        if let url = URL(string: "https://github.com/xnpty/S3-eDP-Wake-Fix") {
                            Link(destination: url) {
                                Label(
                                    l.t("查看 S3-eDP-Wake-Fix 项目", "Open S3-eDP-Wake-Fix repo (Universal)"),
                                    systemImage: "arrow.up.right.square"
                                )
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(NVTheme.accent)
                            }
                        }
                    }
                    Spacer(minLength: 16)
                    Toggle("", isOn: Binding(
                        get: { s3FixDraftOn },
                        set: { next in
                            viewModel.setValue(next ? "1" : nil, for: "nvrm-s3-fix")
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider().overlay(NVTheme.hairline)

                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text(l.t("macOS 电源设置（pmset -g）", "macOS Power Management (pmset -g)"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(NVTheme.textPrimary)
                            StatusPill(
                                text: s3.isPmsetS3Optimized
                                    ? l.t("已针对 S3 优化", "S3 Optimized")
                                    : l.t("尚未针对 S3 优化", "Default / Unoptimized"),
                                tone: s3.isPmsetS3Optimized ? .positive : .neutral
                            )
                        }
                        Text(
                            "hibernatemode=\(s3.hibernatemode.map(String.init) ?? "-") · "
                            + "standby=\(s3.standby.map(String.init) ?? "-") · "
                            + "autopoweroff=\(s3.autopoweroff.map(String.init) ?? "-") · "
                            + "powernap=\(s3.powernap.map(String.init) ?? "-")"
                        )
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer(minLength: 12)

                    if viewModel.isUpdatingS3Pmset {
                        ProgressView().controlSize(.small)
                    } else {
                        HStack(spacing: 8) {
                            Button {
                                Task { await viewModel.applySafeS3Pmset() }
                            } label: {
                                Text(l.t("优化 S3 睡眠", "Optimize S3"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(s3.isPmsetS3Optimized ? NVTheme.textSecondary : NVTheme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background((s3.isPmsetS3Optimized ? NVTheme.textSecondary : NVTheme.accent).opacity(0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder((s3.isPmsetS3Optimized ? NVTheme.textSecondary : NVTheme.accent).opacity(0.35), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(s3.isPmsetS3Optimized)

                            Button {
                                Task { await viewModel.restoreDefaultPmset() }
                            } label: {
                                Text(l.t("恢复默认", "Defaults"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(NVTheme.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private var macOSSmoothnessCard: some View {
        let ui = viewModel.macOSSmoothness
        let pillText: String
        let pillTone: PillTone
        if ui.isFullyOptimized {
            pillText = l.t("已优化（9/9）", "Optimized (9/9)")
            pillTone = .positive
        } else if ui.hasAnyApplied {
            pillText = l.t("部分已应用（\(ui.appliedCount)/9）", "Partial (\(ui.appliedCount)/9)")
            pillTone = .warning
        } else {
            pillText = l.t("macOS 默认", "macOS Defaults")
            pillTone = .neutral
        }

        return ProGroupCard(
            title: l.t("macOS 界面流畅度（Dock、访达与窗口 · 无需密码）", "macOS UI Smoothness Boost (Dock, Finder & Windows · No Password)"),
            icon: "wand.and.stars"
        ) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(l.t("缩短 Dock、调度中心、访达和窗口动画的等待时间", "Snappier Dock, Mission Control, Finder & Window Animations"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                        StatusPill(text: pillText, tone: pillTone)
                    }
                    Text(l.t(
                        "调整 9 项系统偏好，包括 Dock 自动隐藏、调度中心、启动台、访达与窗口动画、窗口缩放和快速查看。应用后会重新启动 Dock 和访达。",
                        "Applies 9 macOS defaults tweaks (Dock autohide 0s / 0.15s, Exposé 0.12s, Launchpad 0.1s, disable Finder/window animations, resize 0.001s, QuickLook 0s) and restarts Dock + Finder."
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer(minLength: 12)

                if viewModel.isUpdatingMacOSSmoothness {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 8) {
                        Button {
                            Task { await viewModel.applyMacOSUISmoothness() }
                        } label: {
                            Text(l.t("优化 macOS 界面", "Optimize macOS UI"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(ui.isFullyOptimized ? NVTheme.textSecondary : NVTheme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background((ui.isFullyOptimized ? NVTheme.textSecondary : NVTheme.accent).opacity(0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder((ui.isFullyOptimized ? NVTheme.textSecondary : NVTheme.accent).opacity(0.35), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(ui.isFullyOptimized)

                        if ui.hasAnyApplied {
                            Button {
                                Task { await viewModel.restoreMacOSUIDefaults() }
                            } label: {
                                Text(l.t("恢复默认", "Defaults"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(NVTheme.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var liveZinkControlsCard: some View {
        let z = viewModel.liveZink
        let zd = viewModel.zinkDefaults
        let turingAuto = zd.turingAutoActive
        return ProGroupCard(
            title: l.t("实时 OpenGL / Zink 控制（Turing / Small-BAR 防闪烁 · 无需密码）", "Live OpenGL / Zink Controls (Turing / Small-BAR Anti-Flicker · No Password)"),
            icon: "cube.transparent"
        ) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(l.t("快捷操作：", "Quick Actions:"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NVTheme.textSecondary)

                    if turingAuto {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 11))
                            Text(l.t("Turing 驱动已自动防闪烁", "Turing: driver auto anti-flicker"))
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(NVTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(NVTheme.accentSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .help(l.t("Turing 驱动默认使用 ASYNC_PRESENT=0 和 SKIP_FLUSH_EVERY=1。",
                                  "The driver already defaults to ASYNC_PRESENT=0 and SKIP_FLUSH_EVERY=1 on Turing; no override needed."))
                    } else {
                        Button {
                            Task { await viewModel.applyZinkTuringAntiFlicker() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "shield.lefthalf.filled")
                                    .font(.system(size: 11))
                                Text(l.t("修复 Turing 闪烁（一键）", "Turing Anti-Flicker (1-click)"))
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(NVTheme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(NVTheme.accentSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.accent.opacity(0.35), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Task { await viewModel.applyZinkBoostFPS() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "hare")
                                .font(.system(size: 11))
                            Text(l.t("优化 OpenGL 帧率", "Boost OpenGL FPS"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(NVTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if z.hasAnyOverride {
                        Button {
                            Task { await viewModel.resetLiveZinkDefaults() }
                        } label: {
                            Text(l.t("恢复默认", "Reset"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(NVTheme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Rectangle().fill(NVTheme.hairline).frame(height: 1)

                VStack(alignment: .leading, spacing: 3) {
                    let gen = zd.gpuGeneration.isEmpty ? l.t("未知", "unknown") : zd.gpuGeneration
                    let asyncSrc = z.asyncPresent == nil ? l.t("驱动默认", "driver default") : l.t("手动覆盖", "override")
                    let flushSrc = z.skipFlushEvery == nil ? l.t("驱动默认", "driver default") : l.t("手动覆盖", "override")
                    Text(l.t("实际生效的驱动设置（GPU \(gen)）", "Driver effective settings (GPU \(gen)):"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text("NVKZINK_ASYNC_PRESENT=\(zd.effectiveAsyncPresent(z.asyncPresent)) (\(asyncSrc)) · NVKZINK_SKIP_FLUSH_EVERY=\(zd.effectiveSkipFlushEvery(z.skipFlushEvery)) (\(flushSrc))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(NVTheme.textSecondary)
                        .textSelection(.enabled)
                    if zd.isTuring && !zd.driverHasTuringAuto {
                        Text(l.t("当前 libnvk_cgl.dylib 缺少 HighDelay ae20c80 提供的 Turing 默认防闪烁。可使用一键修复或更新驱动。",
                               "Installed libnvk_cgl.dylib predates HighDelay's Turing auto-defaults (ae20c80) — use Turing Anti-Flicker or update the driver."))
                            .font(.system(size: 11))
                            .foregroundStyle(NVTheme.warning)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                Rectangle().fill(NVTheme.hairline).frame(height: 1)

                zinkChoiceRow(
                    title: l.t("异步提交帧（NVKZINK_ASYNC_PRESENT）", "Async Present Thread (NVKZINK_ASYNC_PRESENT)"),
                    subtitle: l.t("设为关闭（0）可修复 Turing / 256 MB Small-BAR 的 OpenGL 闪烁；对新打开的 OpenGL 应用立即生效。", "Set Off (0) to fix OpenGL flicker on Turing / Small-BAR 256 MB; applies instantly to new OpenGL launches."),
                    current: z.asyncPresent,
                    key: "NVKZINK_ASYNC_PRESENT",
                    options: [
                        (nil, turingAuto ? l.t("默认（关闭 · Turing 自动）", "Default (Off · Turing auto)") : l.t("默认（开启）", "Default (On)")),
                        ("1", l.t("开启（1）", "On (1)")),
                        ("0", l.t("关闭 · 防闪烁（0）", "Off · Anti-Flicker (0)"))
                    ]
                )
                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                zinkChoiceRow(
                    title: l.t("Mailbox 呈现模式（NULLMOTH_PRESENT_MAILBOX）", "Mailbox Present Mode (NULLMOTH_PRESENT_MAILBOX)"),
                    subtitle: l.t("当 OpenGL 游戏/应用撕裂或闪烁时，设为关闭（0）以启用严格的 FIFO 同步。", "Set Off (0) for strict FIFO pacing if an OpenGL app tears or flickers."),
                    current: z.presentMailbox,
                    key: "NULLMOTH_PRESENT_MAILBOX",
                    options: [
                        (nil, l.t("默认（开启）", "Default (On)")),
                        ("1", l.t("开启（1）", "On (1)")),
                        ("0", l.t("关闭 · FIFO（0）", "Off · FIFO (0)"))
                    ]
                )
                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                zinkChoiceRow(
                    title: l.t("跳帧 Flush 周期（NVKZINK_SKIP_FLUSH_EVERY）", "Skipped-Frame Flush Interval (NVKZINK_SKIP_FLUSH_EVERY)"),
                    subtitle: l.t("默认 16；设为 1 可每帧 flush，修复 Turing / Small-BAR 关闭 VSync 时的闪烁和卡顿（0 = 仅在 present 时提交）。", "Default 16; set 1 to flush every skipped frame (fixes Turing / Small-BAR VSync-off flicker; 0 = only on present)."),
                    current: z.skipFlushEvery,
                    key: "NVKZINK_SKIP_FLUSH_EVERY",
                    options: [
                        (nil, turingAuto ? l.t("默认（1 · Turing 自动）", "Default (1 · Turing auto)") : l.t("默认（16）", "Default (16)")),
                        ("1", l.t("1 · Turing 防闪烁", "1 · Turing Anti-Flicker")),
                        ("4", "4"),
                        ("8", "8"),
                        ("16", l.t("16 · 批量提交", "16 · Batched")),
                        ("0", l.t("0 · 仅在呈现时提交", "0 · On Present Only"))
                    ]
                )
                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                zinkChoiceRow(
                    title: l.t("Mesa OpenGL 多线程（NVKZINK_GLTHREAD）", "Mesa OpenGL glthread (NVKZINK_GLTHREAD)"),
                    subtitle: l.t("开启（1）可将 OpenGL 命令提交移到工作线程，提高 Minecraft 等 OpenGL 游戏帧率。", "On (1) offloads OpenGL command dispatch to a worker thread for higher Minecraft/GL FPS."),
                    current: z.glthread,
                    key: "NVKZINK_GLTHREAD",
                    options: [
                        (nil, l.t("默认（关闭）", "Default (Off)")),
                        ("1", l.t("开启（1）", "On (1)")),
                        ("0", l.t("关闭（0）", "Off (0)"))
                    ]
                )
                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                zinkChoiceRow(
                    title: l.t("Mesa GL 无错误上下文（NVKZINK_NO_ERROR）", "Mesa GL No-Error Context (NVKZINK_NO_ERROR)"),
                    subtitle: l.t("开启（1）会创建 Mesa no-error OpenGL 上下文，降低游戏和模拟器的 CPU 校验开销。", "On (1) creates Mesa no-error OpenGL contexts to cut CPU validation overhead in games."),
                    current: z.noError,
                    key: "NVKZINK_NO_ERROR",
                    options: [
                        (nil, l.t("默认（关闭）", "Default (Off)")),
                        ("1", l.t("开启（1）", "On (1)")),
                        ("0", l.t("关闭（0）", "Off (0)"))
                    ]
                )
                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                zinkChoiceRow(
                    title: l.t("Zink 呈现路径（NVKZINK_PRESENT）", "Zink Present Path (NVKZINK_PRESENT)"),
                    subtitle: l.t("auto = 自动选择最快的原生 CAMetalLayer 路径；cpu = Small-BAR 显卡上最安全的回退路径。", "auto = native CAMetalLayer VRAM copies; cpu = safest fallback on Small-BAR cards."),
                    current: z.presentMode,
                    key: "NVKZINK_PRESENT",
                    options: [
                        (nil, l.t("默认（auto）", "Default (auto)")),
                        ("native", l.t("原生（native）", "native")),
                        ("gpu", l.t("GPU 路径（gpu）", "gpu")),
                        ("cpu", l.t("CPU 路径（cpu）", "cpu"))
                    ]
                )
                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                zinkChoiceRow(
                    title: l.t("OBS 与 Blackwell 采集兼容（NVKZINK_OBS_COMPAT）", "OBS & Blackwell Capture Compat (NVKZINK_OBS_COMPAT)"),
                    subtitle: l.t("在向 OBS 等外部程序发布帧之前等待 GPU 完成（兼容 RTX 50 Blackwell）。", "Waits for GPU completion before external frame publication (OBS & Blackwell compatibility)."),
                    current: z.obsCompat,
                    key: "NVKZINK_OBS_COMPAT",
                    options: [
                        (nil, l.t("默认（Auto）", "Default (Auto)")),
                        ("1", l.t("开启（1）", "On (1)")),
                        ("0", l.t("关闭（0）", "Off (0)"))
                    ]
                )
                Rectangle().fill(NVTheme.hairline).frame(height: 1)
                HStack(alignment: .center, spacing: 10) {
                    Text(l.t("覆盖项（launchctl setenv）对新打开的应用生效。请完全退出并重新打开 Minecraft 启动器，或将变量粘贴到 Prism、MultiMC 或 ATLauncher 的环境变量设置中。",
                           "Overrides (launchctl setenv) reach only NEWLY launched apps. Minecraft: fully quit and reopen the launcher, or paste the env into Prism / MultiMC / ATLauncher Environment Variables."))
                        .font(.system(size: 11))
                        .foregroundStyle(NVTheme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button {
                        viewModel.copyZinkEnvForLaunchers()
                    } label: {
                        Label(l.t("复制启动器环境变量", "Copy env for launcher"), systemImage: "doc.on.doc")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    if z.hasAnyOverride {
                        Button {
                            Task { await viewModel.resetLiveZinkDefaults() }
                        } label: {
                            Text(l.t("恢复 Zink 默认值", "Reset Zink Defaults"))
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
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func zinkChoiceRow(
        title: String,
        subtitle: String,
        current: String?,
        key: String,
        options: [(String?, String)]
    ) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(NVTheme.textPrimary)
                    StatusPill(text: l.t("立即生效", "Instant"), tone: current == nil ? .neutral : .positive)
                }
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(NVTheme.textSecondary)
            }
            Spacer(minLength: 16)
            Picker("", selection: Binding<String>(
                get: { current ?? "__default__" },
                set: { next in
                    let val: String? = (next == "__default__") ? nil : next
                    Task { await viewModel.setLiveZinkEnv(key: key, value: val) }
                }
            )) {
                ForEach(options, id: \.1) { item in
                    Text(item.1).tag(item.0 ?? "__default__")
                }
            }
            .labelsHidden()
            .frame(width: 175)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func liveSysctlRow(title: String, subtitle: String, isOn: Bool, sysctlName: String) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(NVTheme.textPrimary)
                    StatusPill(text: l.t("立即生效", "Instant"), tone: .positive)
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
                    if !viewModel.gpuInfo.hasTensorCores {
                        StatusPill(text: l.t("GTX · 无 Tensor/RT 核心", "GTX · No Tensor/RT Cores"), tone: .neutral)
                    } else if viewModel.gpuInfo.dlssInstalled {
                        StatusPill(text: dlssCapabilityLabel, tone: .positive)
                    } else {
                        StatusPill(
                            text: l.t("RTX 支持 DLSS · 未安装 /Library/NullMoth/dlss", "DLSS Supported · /Library/NullMoth/dlss Missing"),
                            tone: .warning
                        )
                        .help(l.t("在驱动安装目录中运行：sudo ./install.sh --dlss=yes", "Run inside your driver installer folder: sudo ./install.sh --dlss=yes"))
                    }
                    StatusPill(
                        text: viewModel.gpuInfo.supportsRaytracing
                            ? l.t("Metal BVH RT：可用", "Metal BVH RT: Ready")
                            : l.t("Metal RT：不可用", "Metal RT: Unavailable"),
                        tone: viewModel.gpuInfo.supportsRaytracing ? .neutral : .warning
                    )
                }
                Text(l.t(
                    "打开实时 3D 场景，直接验证 NVIDIA DLSS 4 分屏升采样以及 Metal BVH 光线追踪反射和阴影。",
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
                        Text(l.testDLSS)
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
                        Text(l.testRayTracing)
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
        LazyVStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, desc in
                ProSettingRow(descriptor: desc, viewModel: viewModel)
                if idx < items.count - 1 {
                    Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                }
            }
        }
    }
}

private struct LivePrezeroSysctlRow: View {
    @Bindable var viewModel: AppViewModel
    let isOn: Bool

    var body: some View {
        let l = viewModel.l10n
        let k = viewModel.kernel
        let statsText = (k.vramPrezeroHits + k.vramPrezeroMisses) > 0
            ? String(format: " (%.1f%% hit · %.0f MB pool)", k.vramPrezeroHitRatePct, k.vramPrezeroPoolMiB)
            : ""

        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(l.t("预清零显存池（debug.nvrmfb_vram_prezero）", "VRAM Pre-Zero Pool (debug.nvrmfb_vram_prezero)"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(NVTheme.textPrimary)
                    StatusPill(text: l.t("立即生效", "Instant"), tone: .positive)
                }
                Text(l.t("开启（1）= 后台预先清零 VRAM 表面（v3.4+），让 surface 分配立即完成\(statsText)。", "On (1) = background VRAM surface pre-zeroing (v3.4+) for instant allocations\(statsText)."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(NVTheme.textSecondary)
            }
            Spacer(minLength: 16)
            Toggle("", isOn: Binding(
                get: { isOn },
                set: { next in
                    Task { await viewModel.toggleLiveSysctl(name: "debug.nvrmfb_vram_prezero", enabled: next) }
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
}
