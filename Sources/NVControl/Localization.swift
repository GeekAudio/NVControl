import Foundation
import NVControlCore

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case zh = "zh"
    case en = "en"

    static let preferenceKey = "NVControl.language"

    static var preferred: Self {
        if let saved = UserDefaults.standard.string(forKey: preferenceKey),
           let language = Self(rawValue: saved) {
            return language
        }
        let systemLanguage = Locale.preferredLanguages.first?.lowercased() ?? ""
        return systemLanguage.hasPrefix("en") ? .en : .zh
    }

    var id: String { rawValue }
    var shortLabel: String { self == .zh ? "中文" : "EN" }
    var displayName: String { self == .zh ? "简体中文" : "English" }
}

struct L10n: Sendable {
    let lang: AppLanguage

    var isZH: Bool { lang == .zh }

    func t(_ zh: String, _ en: String) -> String {
        isZH ? zh : en
    }

    var testDLSS: String { t("测试 DLSS 4", "Test DLSS 4") }
    var testRayTracing: String { t("测试光线追踪", "Test Ray Tracing") }

    func throttleLabel(_ reason: ThrottleReason) -> String {
        guard isZH else { return reason.label }
        switch reason.label {
        case "GPU Idle": return "GPU 空闲"
        case "App Clocks": return "应用锁频"
        case "SW Power Cap": return "软件功耗限制"
        case "HW Slowdown": return "硬件降频"
        case "Sync Boost": return "同步升频"
        case "SW Thermal": return "软件温控"
        case "HW Thermal": return "硬件温控"
        case "HW Power Brake": return "硬件功耗保护"
        case "Display Clock": return "显示时钟限制"
        default: return reason.label
        }
    }

    func scalerLabel(_ name: String) -> String {
        switch name {
        case "Native RT": return t("原生光线追踪", name)
        case "Unavailable": return t("升采样器不可用", name)
        case "Unsupported": return t("不支持升采样", name)
        default: return name
        }
    }

    func tabTitle(_ tab: SidebarTab) -> String {
        switch tab {
        case .dashboard: return t("概览", "Overview")
        case .display: return t("显示", "Display")
        case .performance: return t("3D 与性能", "3D & Performance")
        case .programs: return t("应用配置", "Programs")
        case .system: return t("系统", "System")
        }
    }

    func tabSubtitle(_ tab: SidebarTab) -> String {
        switch tab {
        case .dashboard:
            return t("实时 GPU 遥测、频率、功耗与快速配置", "Real-time GPU telemetry, clocks, power, and quick profiles")
        case .display:
            return t("HDR、色彩输出、VRR / G-Sync、ColorSync LUT 与 HiDPI 缩放", "HDR, color output, VRR / G-Sync, ColorSync LUT, and HiDPI scaling")
        case .performance:
            return t("显存压缩、BAR1、Metal Hazard、GDQ、着色器缓存与内核调优", "VRAM compression, BAR1, Metal Hazard, GDQ, Shader Cache, and Kernel")
        case .programs:
            return t("按游戏/应用限制帧率、NVDEC 硬解白名单与多 GPU 分配", "Per-app FPS caps, NVDEC video decode allowlist, and Multi-GPU routing")
        case .system:
            return t("已加载 Kext、驱动文件、备份/回滚与脱敏诊断报告", "Loaded kexts, driver binaries, backups, rollback, and sanitized diagnostics")
        }
    }

    func effectLabel(_ effect: SettingEffect) -> String {
        switch effect {
        case .relaunchApp: return t("重新打开应用", "Relaunch App")
        case .relogin: return t("重新登录", "Log Out")
        case .reboot: return t("需要重启", "Reboot")
        }
    }

    func archLabel(_ arch: GpuArchitecture) -> String {
        switch arch {
        case .turing: return "Turing · RTX 20 / GTX 16"
        case .ampere: return "Ampere · RTX 30"
        case .ada: return "Ada Lovelace · RTX 40"
        case .hopper: return "Hopper"
        case .blackwell: return "Blackwell · RTX 50"
        case .unknown: return "NVIDIA GPU"
        }
    }

    func presetName(_ preset: PerformancePreset) -> String {
        switch preset.id {
        case "balanced-apps": return t("均衡（推荐）", "Balanced Apps")
        case "max-gaming": return t("游戏最大化", "Max Gaming")
        case "low-latency": return t("超低延迟", "Low Latency")
        case "safe-stock": return t("安全默认", "Stock Safe")
        default: return preset.name
        }
    }

    func presetSubtitle(_ preset: PerformancePreset, arch: GpuArchitecture, isSmallBar: Bool = false) -> String {
        switch preset.id {
        case "balanced-apps":
            return isSmallBar
                ? t("Small-BAR 安全方案：启用 DCC、系统内存描述符、VRAM Spill 与 Hazard；WindowServer 保持原生。",
                    "Small-BAR safe profile: DCC, System-RAM descriptors, VRAM spill & Hazard for apps; WindowServer untouched.")
                : t("为应用启用 DCC、BAR1 VRAM、Shared VRAM 与 Hazard，同时保持 WindowServer 原生行为。",
                    "DCC, BAR1 VRAM, Shared VRAM & Hazard for apps while keeping WindowServer untouched.")
        case "max-gaming":
            return arch.supportsGDQ
                ? t("包含全部均衡优化，并为 \(archLabel(arch)) 启用硬件 GDQ 命令链接。",
                    "All Balanced tuning plus hardware Dependent-QMD chaining (GDQ) for \(archLabel(arch)).")
                : t("针对 \(archLabel(arch)) 启用完整图形优化，尽量降低帧延迟。",
                    "Full graphics optimizations tuned for lowest frame latency on \(archLabel(arch)).")
        case "low-latency":
            return t("在均衡优化基础上把 GPU 队列降到 4 帧，让键鼠响应更灵敏。",
                     "Balanced tuning plus reduced GPU queue depth (4 frames) for snappier input.")
        case "safe-stock":
            return t("清空用户配置块中的全部优化标志，恢复默认行为以便排查问题。",
                     "Clears custom performance overrides in nvrm610.conf to restore baseline behavior.")
        default:
            return preset.subtitle
        }
    }

    func settingTitle(_ d: SettingDescriptor) -> String {
        guard isZH else { return d.title }
        switch d.id {
        case "hdr": return "HDR10 输出"
        case "10bit": return "10 位色彩（30 位扫描输出）"
        case "vrr": return "可变刷新率（VRR / G-Sync）"
        case "bpc": return "输出色深"
        case "format": return "像素格式"
        case "range": return "动态范围"
        case "hidpi": return "HiDPI Retina 模式"
        case "surround": return "多显示器拼接（Surround）"
        case "edp-backlight": return "笔记本屏幕亮度（eDP AUX）"
        case "startup-hz": return "启动时优先刷新率"
        case "color-compression": return "颜色与显存压缩（DCC）"
        case "gpu-boost": return "GPU 升频策略（NVRM_610_BOOST）"
        case "vram-headroom": return "为 WindowServer 预留 VRAM"
        case "surfin-stage-batch": return "批量上传 IOSurface（v3.4+）"
        case "vram-spill": return "VRAM 溢出到系统内存（NVK_VRAM_SPILL）"
        case "nvk-bar-vram": return "将 Host-Visible 缓冲区放入 BAR1 VRAM"
        case "maxpower-mw": return "桌面 GPU 功耗上限（mW）"
        case "event-wait": return "GPU 事件同步等待（NVRM_EVENT_WAIT）"
        case "nvk-zcull": return "硬件 ZCULL 深度剔除"
        case "nvk-depth-compr": return "VRAM 深度/模板压缩"
        case "nvk-transfer-queue": return "异步 Copy Engine 队列"
        case "game-priority": return "前台游戏 GPU 调度优先"
        case "game-lower-bg": return "降低后台应用 GPU 优先级（游戏模式）"
        case "dlss": return "NVIDIA DLSS 超分辨率（MetalFX）"
        case "dlss-preset": return "DLSS 模型（Transformer / CNN）"
        case "dlss-rr": return "DLSS 光线重建"
        case "dlss-fg": return "DLSS 帧生成"
        case "hwrt": return "硬件光线追踪（RT 核心）"
        case "nvk-hwrt-query": return "NVK 硬件光线追踪查询（v3.4+）"
        case "nvk-curves": return "毛发与曲线光线追踪（NVK_CURVES）"
        case "nvconv": return "MPS / CoreML 卷积加速（NVConv）"
        case "nvconv-tc64": return "FP32 向量与 Tensor Core 64×64（PR #56）"
        case "nvconv-mma": return "NVConv 中的 Tensor Core HMMA 分支"
        case "nvconv-tf32": return "AI / CoreML Tensor Core 精度（TF32）"
        case "ws-rt-gate": return "光线追踪菜单 VRAM 解锁阈值"
        case "local-map-sysmem": return "将 Shader 与 Descriptor 放入 BAR1 VRAM"
        case "shared-vram": return "VRAM 上的 Shared 缓冲"
        case "shared-vram-budget": return "Shared 缓冲区 VRAM 上限"
        case "hazard": return "Metal Hazard Tracking 与动态渲染"
        case "hazard-dispatch": return "同一 Encoder 内的 Compute 重叠"
        case "image-layout-general": return "统一 Image Layout GENERAL"
        case "gdq-dq": return "硬件 Compute 链接（GDQ）"
        case "pretranslate": return "后台着色器预翻译"
        case "pretranslate-threads": return "后台着色器翻译线程数"
        case "pipeline-threads": return "Pipeline 编译线程数"
        case "private-pool": return "Private Buffer 分配池"
        case "image-pool": return "Texture / Image 分配池"
        case "queue-depth": return "低延迟模式（GPU 队列）"
        case "shader-cache-mb": return "着色器缓存大小上限"
        case "fps-limit": return "帧率限制（FPS）"
        case "app-profiles": return "内置游戏优化配置"
        case "angle-metal": return "加速 Chrome/Electron ANGLE Metal"
        case "metal4": return "macOS 26 Tahoe 的 Metal 4 API"
        case "gpu-accounting": return "在活动监视器显示 GPU %"
        case "card": return "为每个应用选择 GPU"
        case "nvencvt": return "硬件视频编码 NVENC（VideoToolbox）"
        case "webkit-nvdec": return "WebKit / Safari 视频解码（NVDEC）"
        case "sandbox-nvdec": return "使用 NVDEC 的沙盒应用白名单"
        case "wired-cap": return "内核 Wired 内存上限"
        case "notebook-tgp": return "笔记本动态 TGP 功耗提升"
        case "rtd3": return "GPU 空闲时 Runtime D3 节能"
        case "acpi-backlight": return "通过 ACPI 调节屏幕亮度"
        case "aspm": return "PCIe ASPM L1 链路节能"
        case "nvrm-noflip": return "安全 Copy-Path 扫描输出（-nvrmnoflip）"
        case "nvrm-settle": return "Turing 固件初始化延迟（nvrmsettle）"
        case "nvrm-s3-fix": return "S3 唤醒后恢复显示（nvrms3fix=1）"
        case "nvrm-nopm": return "关闭睡眠/电源管理挂钩（-nvrmnopm）"
        case "multigpu": return "多 NVIDIA GPU 支持（实验性）"
        default: return d.title
        }
    }

    func settingSubtitle(_ d: SettingDescriptor) -> String {
        guard isZH else { return d.subtitle }
        switch d.id {
        case "hdr": return "为 EDID 支持 PQ 的显示器启用 HDR10 信号。"
        case "10bit": return "显示 30 位表面，并在兼容显示器上启用 10 位色彩。"
        case "vrr": return "允许 WindowServer 启用 Adaptive-Sync / G-Sync Compatible。"
        case "bpc": return "通过 DisplayPort / HDMI 传输的每通道色深。"
        case "format": return "输出到显示器的色彩编码格式（RGB 或 YCbCr）。"
        case "range": return "电脑显示器用 Full（0–255），电视用 Limited（16–235）。"
        case "hidpi": return "创建像素密度翻倍的 Retina 清晰分辨率档位。"
        case "surround": return "把多台显示器合并为一个大桌面（例如 3 = 显示器 0 + 显示器 1）。"
        case "edp-backlight": return "当 ACPI 调光不可用时，通过 DisplayPort AUX 控制笔记本亮度（nvfbedpbl=1）。"
        case "startup-hz": return "WindowServer 初始化显示器时使用的目标刷新率（24–360 Hz）。"
        case "color-compression": return "为渲染目标、MSAA 和深度启用无损压缩（WindowServer 会自动安全回退）。"
        case "gpu-boost": return "选择 GPU 升频模式；“仅应用”可避免 WindowServer 长时间高频发热。"
        case "vram-headroom": return "当游戏接近占满 VRAM 时，为 macOS WindowServer 和扫描输出预留的显存。"
        case "surfin-stage-batch": return "批量执行 IOSurface 上传，提升 WindowServer、视频和 Metal 应用性能（v3.4+）。"
        case "vram-spill": return "把部分 VRAM 数据溢出到系统内存，而不是直接报显存不足（适合 6–8 GB 显卡）。"
        case "nvk-bar-vram": return "把 Vulkan host-visible 缓冲区放入 BAR1 VRAM；设为 0 可强制回到 GART 系统内存，适合 256 MB Small-BAR 显卡。"
        case "maxpower-mw": return "为桌面 RTX 30/40/50 显卡设置毫瓦功耗上限（例如 250000 = 250 W；0 = VBIOS 默认）。"
        case "event-wait": return "等待 GPU 时使用内核事件中断；设为 0 改为轮询以降低延迟（适合 Blackwell/Ada/Ampere）。"
        case "nvk-zcull": return "使用 NVRM 参数提供的硬件 ZCULL 早期遮挡剔除。"
        case "nvk-depth-compr": return "在 NVK 中为 depth/stencil（D32F、D24S8、D16、S8）启用无损压缩。"
        case "nvk-transfer-queue": return "启用独立 DMA Copy Engine 队列，并行上传纹理/缓冲区与图形命令。"
        case "game-priority": return "提高游戏的 GPU 调度优先级；设为 0 可在安装 NullMoth Game Mode 时仍强制关闭。"
        case "game-lower-bg": return "全屏游戏运行时降低后台 Metal 应用的 GPU 优先级；设为 0 可禁用。"
        case "dlss": return "安装 NGX 运行库后，把 MetalFX 时域升采样切换到 NVIDIA DLSS。"
        case "dlss-preset": return "固定 DLSS 模型版本（Preset K / J 使用最新 Transformer 模型）。"
        case "dlss-rr": return "当游戏和 NGX 支持时，为光线追踪场景启用 AI 降噪。"
        case "dlss-fg": return "使用光流生成插帧（DLSS Frame Generation）。"
        case "hwrt": return "为支持的配置启用硬件 RT 核心光线追踪（例如 Cyberpunk 2077）。"
        case "nvk-hwrt-query": return "直接在 Vulkan NVK 驱动中启用硬件 ray query（v3.4+）。"
        case "nvk-curves": return "在 NVK 光线追踪中为曲线几何和毛发启用硬件加速。"
        case "nvconv": return "使用 NVIDIA 精度验证过的核心加速 Metal Performance Shaders（CoreML）二维卷积。"
        case "nvconv-tc64": return "启用 PR #56 的 FP32 float4（bv128/bv64/c4k1）和 Tensor Core 64×64（s64v/f64vf）核心。"
        case "nvconv-mma": return "在 NVConv 中使用 Tensor Core HMMA 核心；GTX 16xx 请设为 0，仅运行 FP32 float4 分支。"
        case "nvconv-tf32": return "在 Tensor Core 上使用 FP16 输入 / FP32 累加（结尾仍锁定 FP32），大幅提升 ML 与 Geekbench 性能。"
        case "ws-rt-gate": return "向游戏报告的最低 working-set，用于解锁游戏菜单中的光线追踪选项。"
        case "local-map-sysmem": return "把 Shader heap 与 Descriptor 放入应用的 BAR1 VRAM；Small-BAR 机器会自动安全回退到系统内存。"
        case "shared-vram": return "让 Metal Shared buffer 保持在 VRAM，省略只读回拷并合并传输批次。"
        case "shared-vram-budget": return "每个进程可用于 Shared 缓冲区的 VRAM 上限。"
        case "hazard": return "使用 Vulkan 1.3 动态渲染和精确依赖屏障替代粗粒度 barrier。"
        case "hazard-dispatch": return "跟踪 compute encoder 中每次 dispatch 的依赖，移除多余 barrier。"
        case "image-layout-general": return "减少 render pass 与 compute shader 之间的布局切换。"
        case "gdq-dq": return "直接在 GPU 硬件上链接连续的 compute 命令。"
        case "pretranslate": return "绘制前把 Metal shader 预先编译为 SPIR-V，减少卡顿。"
        case "pretranslate-threads": return "后台预翻译 shader 使用的 CPU 线程数。"
        case "pipeline-threads": return "并行构建 Vulkan graphics/compute pipeline 的线程数。"
        case "private-pool": return "复用小型 Private buffer 内存，减少 RM 内核调用。"
        case "image-pool": return "复用临时纹理（对 WindowServer 也有帮助）。"
        case "queue-depth": return "最多可排队的 GPU 命令数（越低输入延迟越小，默认 16）。"
        case "shader-cache-mb": return "SPIR-V / AIR 缓存超过此上限时自动清理（0 = 不自动裁剪）。"
        case "fps-limit": return "设置全局或按应用帧率限制（10–1000；0 = 不限制）。"
        case "app-profiles": return "为常见游戏启用内置兼容优化配置。"
        case "angle-metal": return "允许 Chrome、Edge、Discord 和 Electron 使用硬件 ANGLE Metal；排查浏览器问题时可设为 0。"
        case "metal4": return "在 macOS 26 上启用 Metal 4 family 与 command queue；个别应用异常时可设为 0。"
        case "gpu-accounting": return "在活动监视器中按应用显示 GPU 使用率（会少量占用 CPU）。"
        case "card": return "在多 GPU 机器上为应用指定显卡（0 = 主卡，1..7 = 副卡）。"
        case "nvencvt": return "为 VideoToolbox 启用 NVIDIA 硬件视频编码器。"
        case "webkit-nvdec": return "通过 NVWebKitFixup 在 Safari / WebKit 中启用硬件视频解码。"
        case "sandbox-nvdec": return "允许使用 GPU 视频解码的沙盒应用进程名。"
        case "wired-cap": return "限制 GPU wired 内存上限（MiB；0 = 不限制，默认为内存的 1/3）。"
        case "notebook-tgp": return "接通电源时自动解除笔记本 GPU 功耗上限（nvrmtgp=1）。"
        case "rtd3": return "笔记本 GPU 空闲时进入 D3 深度睡眠以降温并省电。"
        case "acpi-backlight": return "通过 ACPI 控制笔记本屏幕亮度（nvrmacpibl=1）。"
        case "aspm": return "在显卡插槽上启用 PCIe ASPM L1（台式机建议保持默认，避免空闲掉卡）。"
        case "nvrm-noflip": return "让 WindowServer 保持安全 copy 路径而非 zero-copy flip，用于修复光标闪烁或 60 秒后黑屏。"
        case "nvrm-settle": return "增加点亮屏幕前的固件等待时间（ms）；Turing 反复出现 AppleKeyStore 错误时可设为 10000 ms。"
        case "nvrm-s3-fix": return "从 S3 唤醒时等待 PCIe D0 稳定，并恢复 ACPI eDP MUX 和显示器的 EDID 与热插拔状态。需要已应用 S3-eDP-Wake-Fix 补丁的 NVRM。"
        case "nvrm-nopm": return "在睡眠/唤醒后丢失显示的台式机上，将 NVRM 移出 macOS 电源管理树。"
        case "multigpu": return "同时为多张 NVIDIA 显卡初始化硬件加速。"
        default: return d.subtitle
        }
    }

    func settingArchNote(_ d: SettingDescriptor) -> String? {
        guard let note = d.archNote else { return nil }
        guard isZH else { return note }
        switch d.id {
        case "local-map-sysmem":
            return "需要 Resizable BAR（BAR1 ≥ VRAM）；Small-BAR 机器会自动保持在系统内存。"
        case "gdq-dq":
            return "支持 Ampere、Ada 和 Blackwell；在 Turing 与 Hopper 上会自动安全跳过。"
        case "dlss-fg":
            return "仅适用于配备硬件光流加速器的 Ada（RTX 40）和 Blackwell（RTX 50）。"
        case "nvk-hwrt-query":
            return "在 NVK 中使用 Ada / Blackwell 的硬件 TTU 核心（v3.4+）；旧驱动会自动安全跳过。"
        case "nvk-bar-vram":
            return "没有 Resizable BAR 的 Turing/Ampere 256 MB Small-BAR 显卡排障时，建议设为 0。"
        case "maxpower-mw":
            return "适用于桌面 Ampere / Ada / Blackwell 显卡（笔记本使用 boot-arg nvrmtgp=1）。"
        case "event-wait":
            return "针对 Blackwell（RTX 50）、Ada、Ampere 和 Turing 调优；设为 0 可降低 dispatch 延迟。"
        case "nvk-curves":
            return "专为 Ada（RTX 40）和 Blackwell（RTX 50）的光线追踪管线设计。"
        case "nvconv-tc64":
            return "兼容 Turing SM75 至 Blackwell SM120（≤ 27.1 KB shared mem）；需要包含 PR #56 的驱动。"
        case "nvconv-mma":
            return "GTX 16xx / Turing T 系列没有 Tensor Core，请设为 0，仅运行稳定的 FP32 float4。"
        case "nvconv-tf32":
            return "需要 Tensor Core（RTX 20 / 30 / 40 / 50）；GTX 16xx 或未包含 PR #56 的驱动会自动安全跳过。"
        case "nvrm-noflip":
            return "适用于 Turing、256 MB Small-BAR 或混合显卡笔记本闪屏问题的官方方案。"
        case "nvrm-settle":
            return "对启动时卡在 AppleKeyStore 的 GTX 16 / RTX 20（Turing）尤为重要。"
        case "nvrm-s3-fix":
            return "适用于带 ACPI MUX 或仅配独显的笔记本，以及使用 DP/HDMI 外接显示器的台式机。"
        case "nvrm-nopm":
            return "适合使用 Turing / Ampere / Blackwell 且睡眠唤醒异常的台式机。"
        default:
            return note
        }
    }

    func optionLabel(_ d: SettingDescriptor, _ opt: EnumOption) -> String {
        guard isZH else { return opt.label }
        switch (d.id, opt.value) {
        case ("bpc", _): return "每通道 \(opt.value) 位"
        case ("range", "1"): return "完整（0–255）"
        case ("range", "2"): return "有限（16–235）"
        case ("local-map-sysmem", "1"): return "系统内存（安全）"
        case ("local-map-sysmem", "apps"): return "应用使用 BAR1"
        case ("local-map-sysmem", "0"): return "全部使用 BAR1"
        case ("shared-vram", "0"), ("hazard", "0"), ("pretranslate", "0"): return "关闭"
        case ("shared-vram", "apps"), ("hazard", "apps"), ("pretranslate", "apps"): return "仅应用（推荐）"
        case ("shared-vram", "1"), ("hazard", "1"), ("pretranslate", "1"): return "所有进程"
        case ("gpu-boost", "0"): return "关闭（默认空闲）"
        case ("gpu-boost", "apps"): return "仅应用（推荐）"
        case ("gpu-boost", "1"): return "突发（Burst）"
        case ("gpu-boost", "hold"): return "保持最高频率（Hold）"
        case ("dlss-preset", "5"): return "预设 E（CNN）"
        case ("dlss-preset", "6"): return "预设 F（CNN）"
        case ("dlss-preset", "10"): return "预设 J（Transformer）"
        case ("dlss-preset", "11"): return "预设 K（Transformer）"
        case ("nvconv-tf32", "0"): return "严格 FP32（默认）"
        case ("nvconv-tf32", "1"): return "TF32 高精度（1）"
        case ("nvconv-tf32", "2"): return "TF32 均衡（2）"
        case ("nvconv-tf32", "3"): return "TF32 最快 · Max ML（3）"
        default: return opt.label
        }
    }

    func defaultDesc(_ d: SettingDescriptor) -> String {
        guard isZH else { return d.defaultDescription }
        switch d.defaultDescription {
        case "Driver Default": return "驱动默认"
        case "Auto": return "自动"
        case "Off": return "关闭"
        case "On": return "开启"
        case "System RAM": return "系统内存"
        case "Unlimited": return "不限制"
        case "Primary (0)": return "主 GPU（0）"
        case "None": return "空"
        case "Auto (1/3 RAM)": return "自动（1/3 内存）"
        case "EDID Preferred": return "显示器 EDID 首选"
        case "Burst": return "突发（Burst）"
        case "Auto (On if installed)": return "自动（已安装 NGX 时开启）"
        case "Auto (On if Game Mode installed)": return "自动（已安装游戏模式时开启）"
        case "Auto (v3.4+)": return "自动（v3.4+）"
        case "VBIOS Default": return "VBIOS 默认"
        case "Strict FP32 (0)": return "严格 FP32（0）"
        case "Firmware Default": return "BIOS/固件默认"
        default: return d.defaultDescription
        }
    }

    func settingUnit(_ unit: String) -> String {
        guard isZH else { return unit }
        switch unit {
        case "mask": return "位掩码"
        case "threads": return "线程"
        case "frames": return "帧"
        default: return unit
        }
    }

    func errorDetail(_ error: Error) -> String {
        guard isZH else { return error.localizedDescription }
        if let installError = error as? S3KextInstallError {
            return s3ErrorDetail(installError)
        }
        guard let validation = error as? ConfigValidationError else {
            return error.localizedDescription
        }

        let setting: String
        let detail: String
        switch validation {
        case let .unsafeCharacter(name):
            setting = name
            detail = "包含不允许使用的字符"
        case let .invalidValue(name, reason):
            setting = name
            switch reason {
            case "Expected on, off, or default": detail = "应为开启、关闭或默认"
            case "FPS limit must be 0 or 10–1000": detail = "帧率上限须为 0 或 10–1000"
            case "Empty FPS rule list": detail = "帧率规则列表为空"
            case "Expected App=FPS format": detail = "应使用 App=FPS（应用名=帧率）格式"
            case "GPU index must be 0–7": detail = "GPU 编号须为 0–7"
            case "Expected App=Index format": detail = "应使用 App=Index（应用名=GPU 编号）格式"
            case _ where reason.hasPrefix("Allowed values: "):
                detail = "可用值：\(reason.dropFirst("Allowed values: ".count))"
            case _ where reason.hasPrefix("Invalid entry "):
                detail = "无效条目：\(reason.dropFirst("Invalid entry ".count))"
            default:
                if let descriptor = DriverCatalog.all.first(where: { $0.title == name }),
                   case let .integer(min, max, _, _) = descriptor.kind {
                    detail = "须在 \(min) 至 \(max) 之间"
                } else {
                    detail = reason
                }
            }
        }

        let title = DriverCatalog.all.first { $0.title == setting }.map(settingTitle) ?? setting
        return "\(title)：\(detail)"
    }

    func s3InstallStatus(_ stage: S3KextInstallStage, version: String, progress: Double?) -> String {
        switch stage {
        case .checkingRelease:
            let suffix = version.isEmpty ? "" : " (v\(version))"
            return t("第 1/6 步 · 正在查找匹配的 S3 版本\(suffix)…",
                     "Step 1/6: Checking matching S3 release\(suffix)…")
        case let .downloading(received, total, bytesPerSec):
            let receivedMiB = Double(received) / 1_048_576
            let speed = bytesPerSec / 1_048_576
            if let progress {
                return String(
                    format: t("第 2/6 步 · 正在下载 %.1f / %.1f MiB（%d%% · %.1f MiB/s）",
                              "Step 2/6: Downloading %.1f / %.1f MiB (%d%% · %.1f MiB/s)"),
                    receivedMiB, Double(total) / 1_048_576, Int((progress * 100).rounded()), speed
                )
            }
            return String(
                format: t("第 2/6 步 · 正在下载 %.1f MiB（%.1f MiB/s）",
                          "Step 2/6: Downloading %.1f MiB (%.1f MiB/s)"),
                receivedMiB, speed
            )
        case .verifyingChecksum:
            return t("第 3/6 步 · 正在校验压缩包的 SHA-256…", "Step 3/6: Verifying archive SHA-256…")
        case .extracting:
            return t("第 4/6 步 · 正在解压并验证 Kext 签名…", "Step 4/6: Extracting and verifying kext signatures…")
        case .preflightCheck:
            return t("第 5/6 步 · 正在检查 AuxKC 和驱动兼容性…", "Step 5/6: Checking AuxKC and driver compatibility…")
        case .installingPrivileged:
            return t("第 6/6 步 · 等待管理员授权并重建 AuxKC（约需 15–45 秒）…",
                     "Step 6/6: Authorizing and rebuilding AuxKC (about 15–45 seconds)…")
        }
    }

    private func s3ErrorDetail(_ error: S3KextInstallError) -> String {
        switch error {
        case let .unsupportedDriverVersion(version):
            let label = version.isEmpty ? "未知" : "v\(version)"
            return "找不到适用于当前驱动（\(label)）的 S3-eDP-Wake-Fix 安装包。"
        case .invalidReleaseData:
            return "无法解析 GitHub 上的 S3-eDP-Wake-Fix 发布信息。"
        case let .downloadFailed(detail):
            return "下载失败：\(detail)"
        case let .checksumMismatch(expected, actual):
            return "S3 Kext 压缩包的 SHA-256 校验失败（预期 \(expected.prefix(12))…，实际 \(actual.prefix(12))…）。"
        case .missingInstallerInArchive:
            return "S3-eDP-Wake-Fix 压缩包缺少 kit.json 或所需的 Kext。"
        case let .preflightFailed(output):
            return "安装前检查未通过：\n\(output)"
        case let .installFailed(detail):
            return "S3 Kext 安装失败：\(detail)"
        }
    }
}
