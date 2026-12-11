import Foundation
import NVControlCore

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case vi = "vi"
    case en = "en"

    var id: String { rawValue }
    var shortLabel: String { rawValue.uppercased() }
    var displayName: String { self == .vi ? "Tiếng Việt" : "English" }
}

struct L10n: Sendable {
    let lang: AppLanguage

    var isVI: Bool { lang == .vi }

    func t(_ vi: String, _ en: String) -> String {
        isVI ? vi : en
    }

    func tabTitle(_ tab: SidebarTab) -> String {
        switch tab {
        case .dashboard: return t("Tổng quan", "Overview")
        case .display: return t("Màn hình", "Display")
        case .performance: return t("3D & Hiệu năng", "3D & Performance")
        case .programs: return t("Theo ứng dụng", "Programs")
        case .system: return t("Hệ thống", "System")
        }
    }

    func tabSubtitle(_ tab: SidebarTab) -> String {
        switch tab {
        case .dashboard:
            return t("Giám sát GPU thời gian thực, xung nhịp, điện năng và cấu hình nhanh", "Real-time GPU telemetry, clocks, power, and quick profiles")
        case .display:
            return t("HDR, màu sắc, VRR / G-Sync, ColorSync LUT và độ phân giải HiDPI", "HDR, color output, VRR / G-Sync, ColorSync LUT, and HiDPI scaling")
        case .performance:
            return t("Tinh chỉnh nén VRAM, BAR1, Metal Hazard, GDQ, Shader Cache và Kernel", "VRAM compression, BAR1, Metal Hazard, GDQ, Shader Cache, and Kernel")
        case .programs:
            return t("Giới hạn FPS riêng từng game/app, giải mã video NVDEC và Multi-GPU", "Per-app FPS caps, NVDEC video decode allowlist, and Multi-GPU routing")
        case .system:
            return t("Kext đang nạp, kiểm tra binary, sao lưu/khôi phục và xuất báo cáo lỗi sạch", "Loaded kexts, driver binaries, backups, rollback, and sanitized diagnostics")
        }
    }

    func effectLabel(_ effect: SettingEffect) -> String {
        switch effect {
        case .relaunchApp: return t("Mở lại app", "Relaunch App")
        case .relogin: return t("Đăng xuất lại", "Log Out")
        case .reboot: return t("Cần khởi động lại", "Reboot")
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
        case "balanced-apps": return t("Cân bằng (Khuyên dùng)", "Balanced Apps")
        case "max-gaming": return t("Tối đa chơi game", "Max Gaming")
        case "low-latency": return t("Độ trễ siêu thấp", "Low Latency")
        case "safe-stock": return t("Mặc định an toàn", "Stock Safe")
        default: return preset.name
        }
    }

    func presetSubtitle(_ preset: PerformancePreset, arch: GpuArchitecture, isSmallBar: Bool = false) -> String {
        switch preset.id {
        case "balanced-apps":
            return isSmallBar
                ? t("Tối ưu an toàn Small-BAR: nén màu DCC, giữ descriptor trên RAM, bật VRAM spill & Hazard cho ứng dụng.",
                    "Small-BAR safe profile: DCC, System-RAM descriptors, VRAM spill & Hazard for apps; WindowServer untouched.")
                : t("Bật nén màu DCC, BAR1 VRAM, Shared VRAM & Hazard cho ứng dụng; giữ WindowServer nguyên bản.",
                    "DCC, BAR1 VRAM, Shared VRAM & Hazard for apps while keeping WindowServer untouched.")
        case "max-gaming":
            return arch.supportsGDQ
                ? t("Đầy đủ tối ưu Balanced + bật nối chuỗi compute phần cứng GDQ cho \(archLabel(arch)).",
                    "All Balanced tuning plus hardware Dependent-QMD chaining (GDQ) for \(archLabel(arch)).")
                : t("Đầy đủ tối ưu đồ họa & giảm độ trễ khung hình tối đa cho \(archLabel(arch)).",
                    "Full graphics optimizations tuned for lowest frame latency on \(archLabel(arch)).")
        case "low-latency":
            return t("Cân bằng + hạ hàng đợi GPU xuống 4 khung hình để phản hồi chuột/phím nhạy nhất.",
                     "Balanced tuning plus reduced GPU queue depth (4 frames) for snappier input.")
        case "safe-stock":
            return t("Gỡ toàn bộ cờ tối ưu trong block cá nhân để về hành vi mặc định khi cần kiểm lỗi.",
                     "Clears custom performance overrides in nvrm610.conf to restore baseline behavior.")
        default:
            return preset.subtitle
        }
    }

    func settingTitle(_ d: SettingDescriptor) -> String {
        guard isVI else { return d.title }
        switch d.id {
        case "hdr": return "Xuất hình HDR10"
        case "10bit": return "Màu 10-bit (Scanout 30-bit)"
        case "vrr": return "Tần số quét biến thiên (VRR / G-Sync)"
        case "bpc": return "Độ sâu màu đầu ra"
        case "format": return "Định dạng điểm ảnh"
        case "range": return "Dải động màu (Dynamic Range)"
        case "hidpi": return "Chế độ HiDPI Retina"
        case "surround": return "Ghép nhiều màn hình (Surround)"
        case "edp-backlight": return "Điều chỉnh độ sáng màn laptop (eDP AUX)"
        case "startup-hz": return "Tần số quét ưu tiên khi khởi động"
        case "color-compression": return "Nén màu & độ sâu VRAM (DCC)"
        case "gpu-boost": return "Chính sách tăng xung GPU (NVRM_610_BOOST)"
        case "vram-headroom": return "VRAM dự phòng cho WindowServer"
        case "surfin-stage-batch": return "Gom batch tải lên IOSurface (v3.4+)"
        case "vram-spill": return "Tràn VRAM sang System RAM (NVK_VRAM_SPILL)"
        case "nvk-bar-vram": return "Đặt Buffer Host-Visible lên BAR1 VRAM"
        case "maxpower-mw": return "Giới hạn công suất GPU Desktop (mW)"
        case "event-wait": return "Chờ đồng bộ sự kiện GPU (NVRM_EVENT_WAIT)"
        case "nvk-zcull": return "Loại bỏ chiều sâu phần cứng ZCULL"
        case "nvk-depth-compr": return "Nén Depth / Stencil trên VRAM"
        case "nvk-transfer-queue": return "Hàng đợi Copy Engine bất đồng bộ"
        case "game-priority": return "Ưu tiên lịch GPU cho game nền trước"
        case "game-lower-bg": return "Hạ ưu tiên GPU các app chạy nền (Game Mode)"
        case "dlss": return "NVIDIA DLSS Super Resolution (MetalFX)"
        case "dlss-preset": return "Mô hình DLSS (Transformer / CNN)"
        case "dlss-rr": return "DLSS Ray Reconstruction"
        case "dlss-fg": return "DLSS Frame Generation"
        case "hwrt": return "Ray Tracing phần cứng (RT Cores)"
        case "nvk-hwrt-query": return "Truy vấn Ray Tracing phần cứng NVK (v3.4+)"
        case "nvk-curves": return "Ray Tracing tóc & đường cong (NVK_CURVES)"
        case "nvconv": return "Tăng tốc tích chập MPS / CoreML (NVConv)"
        case "nvconv-tc64": return "Nhân FP32 vector & Tensor-Core 64×64 (PR #56)"
        case "nvconv-mma": return "Nhánh Tensor-Core HMMA trong NVConv"
        case "nvconv-tf32": return "Độ chính xác Tensor-Core AI / CoreML (TF32)"
        case "ws-rt-gate": return "Ngưỡng VRAM mở khóa menu Ray Tracing"
        case "local-map-sysmem": return "Đặt Shader & Descriptor lên BAR1 VRAM"
        case "shared-vram": return "Đệm bộ nhớ Shared trên VRAM"
        case "shared-vram-budget": return "Giới hạn VRAM cho Shared Buffer"
        case "hazard": return "Metal Hazard Tracking & Dynamic Rendering"
        case "hazard-dispatch": return "Chồng lấp Compute trong cùng Encoder"
        case "image-layout-general": return "Thống nhất Image Layout GENERAL"
        case "gdq-dq": return "Nối chuỗi Compute phần cứng (GDQ)"
        case "pretranslate": return "Dịch sẵn Shader chạy nền"
        case "pretranslate-threads": return "Số luồng dịch Shader nền"
        case "pipeline-threads": return "Số luồng biên dịch Pipeline"
        case "private-pool": return "Pool cấp phát Private Buffer"
        case "image-pool": return "Pool cấp phát Texture / Image"
        case "queue-depth": return "Chế độ độ trễ thấp (Hàng đợi GPU)"
        case "shader-cache-mb": return "Giới hạn dung lượng Shader Cache"
        case "fps-limit": return "Giới hạn khung hình (FPS)"
        case "app-profiles": return "Profile tối ưu tích hợp sẵn theo game"
        case "angle-metal": return "Tăng tốc trình duyệt Chrome/Electron ANGLE Metal"
        case "metal4": return "Lớp API Metal 4 trên macOS 26 Tahoe"
        case "gpu-accounting": return "Báo % GPU lên Activity Monitor"
        case "card": return "Chọn GPU cho từng ứng dụng"
        case "nvencvt": return "Mã hóa video phần cứng NVENC (VideoToolbox)"
        case "webkit-nvdec": return "Giải mã video WebKit / Safari (NVDEC)"
        case "sandbox-nvdec": return "Danh sách app Sandbox dùng NVDEC"
        case "wired-cap": return "Giới hạn RAM Wired của Kernel"
        case "notebook-tgp": return "Tăng công suất động TGP cho Laptop"
        case "rtd3": return "Tiết kiệm điện Runtime D3 khi GPU nhàn rỗi"
        case "acpi-backlight": return "Điều chỉnh sáng màn hình qua ACPI"
        case "aspm": return "Tiết kiệm điện liên kết PCIe ASPM L1"
        case "nvrm-noflip": return "Xuất hình Copy-Path an toàn (-nvrmnoflip)"
        case "nvrm-settle": return "Độ trễ khởi tạo Firmware Turing (nvrmsettle)"
        case "nvrm-s3-fix": return "Phục hồi màn hình sau Sleep S3 (nvrms3fix=1)"
        case "nvrm-nopm": return "Tắt móc Sleep / Power Management (-nvrmnopm)"
        case "multigpu": return "Hỗ trợ đa GPU NVIDIA (Thử nghiệm)"
        default: return d.title
        }
    }

    func settingSubtitle(_ d: SettingDescriptor) -> String {
        guard isVI else { return d.subtitle }
        switch d.id {
        case "hdr": return "Bật tín hiệu HDR10 cho màn hình hỗ trợ PQ trong EDID."
        case "10bit": return "Hiển thị bề mặt 30-bit và mở chế độ màu 10-bit trên màn hình tương thích."
        case "vrr": return "Cho phép WindowServer bật Adaptive-Sync / G-Sync Compatible."
        case "bpc": return "Số bit mỗi kênh màu truyền qua cáp DisplayPort / HDMI."
        case "format": return "Chuẩn mã hóa màu truyền ra màn hình (RGB hoặc YCbCr)."
        case "range": return "Full (0–255) cho màn máy tính hoặc Limited (16–235) cho TV."
        case "hidpi": return "Tạo các mức phân giải sắc nét kiểu Retina gấp đôi mật độ điểm ảnh."
        case "surround": return "Bitmask gộp nhiều màn thành một màn lớn (ví dụ 3 = màn 0 + màn 1)."
        case "edp-backlight": return "Bật điều khiển độ sáng màn laptop qua DisplayPort AUX (nvfbedpbl=1) nếu ACPI không hoạt động."
        case "startup-hz": return "Đặt tần số quét mong muốn (24–360 Hz) ngay khi WindowServer khởi tạo màn hình."
        case "color-compression": return "Bật nén không mất dữ liệu cho render target, MSAA và depth (WindowServer tự bỏ qua an toàn)."
        case "gpu-boost": return "Chọn chế độ đẩy xung GPU: 'Chỉ ứng dụng' giúp WindowServer không giữ xung cao gây nóng máy."
        case "vram-headroom": return "Dung lượng VRAM giữ trống cho macOS WindowServer & xuất hình khi game dùng gần đầy VRAM."
        case "surfin-stage-batch": return "Gom các lượt tải lên IOSurface theo batch để tăng tốc WindowServer, video và ứng dụng Metal (v3.4+)."
        case "vram-spill": return "Cho phép đẩy bớt dữ liệu VRAM sang RAM hệ thống thay vì báo hết bộ nhớ (hữu ích cho card 6–8 GB)."
        case "nvk-bar-vram": return "Đặt buffer Vulkan host-visible lên BAR1 VRAM; tắt (0) để ép về GART System RAM trên card Small-BAR 256 MB."
        case "maxpower-mw": return "Yêu cầu trần công suất GPU theo milliwatt cho card desktop RTX 30/40/50 (vd 250000 = 250 W; 0 = mặc định VBIOS)."
        case "event-wait": return "Dùng ngắt sự kiện kernel khi chờ GPU; tắt (0) để chuyển sang polling giảm độ trễ (tối ưu cho Blackwell/Ada/Ampere)."
        case "nvk-zcull": return "Dùng khối ZCULL loại bỏ sớm pixel bị che khuất từ thông số NVRM."
        case "nvk-depth-compr": return "Bật nén không mất dữ liệu cho depth/stencil (D32F, D24S8, D16, S8) trong NVK."
        case "nvk-transfer-queue": return "Mở hàng đợi DMA Copy Engine riêng để tải texture/buffer song song với đồ họa."
        case "game-priority": return "Nâng mức ưu tiên lịch GPU cho game; tắt (0) để ép tắt ngay cả khi máy có cài NullMoth Game Mode."
        case "game-lower-bg": return "Hạ mức ưu tiên GPU của các ứng dụng Metal chạy nền khi có game toàn màn hình; đặt Tắt (0) để vô hiệu hóa."
        case "dlss": return "Chuyển MetalFX Temporal Upscaling sang NVIDIA DLSS khi đã cài thư viện NGX."
        case "dlss-preset": return "Ghim cố định phiên bản mô hình DLSS (Preset K / J dùng mô hình Transformer mới nhất)."
        case "dlss-rr": return "Bật khử nhiễu AI cho cảnh dò tia Ray Tracing khi game và NGX hỗ trợ."
        case "dlss-fg": return "Bật tạo khung hình bằng Optical Flow (DLSS Frame Generation)."
        case "hwrt": return "Bật tăng tốc Ray Tracing bằng nhân RT phần cứng cho các profile hỗ trợ (vd: Cyberpunk 2077)."
        case "nvk-hwrt-query": return "Bật tăng tốc phần cứng cho ray query ngay trong driver Vulkan NVK (v3.4+)."
        case "nvk-curves": return "Bật tăng tốc phần cứng cho hình học dạng đường cong / tóc trong Ray Tracing NVK."
        case "nvconv": return "Tăng tốc lớp tích chập 2D của Metal Performance Shaders (CoreML) bằng nhân NVIDIA tự xác minh độ chính xác."
        case "nvconv-tc64": return "Bật bộ nhân FP32 float4 (bv128/bv64/c4k1) và Tensor-Core 64×64 (s64v/f64vf) từ PR #56."
        case "nvconv-mma": return "Dùng nhân Tensor Core HMMA trong NVConv; tắt (0) trên GTX 16xx để chỉ chạy nhánh FP32 float4."
        case "nvconv-tf32": return "Tuỳ chọn nạp FP16 / tích luỹ FP32 trên Tensor Core (vẫn khóa epilogue theo FP32) giúp tăng mạnh tốc độ ML & Geekbench."
        case "ws-rt-gate": return "Mức working-set tối thiểu báo về cho game để mở khóa tùy chọn Ray Tracing trong menu game."
        case "local-map-sysmem": return "Đặt shader heap & descriptor lên BAR1 VRAM cho ứng dụng; máy Small-BAR tự rơi về RAM an toàn."
        case "shared-vram": return "Giữ Metal Shared buffer nóng trên VRAM, bỏ qua copyback chỉ đọc và gộp batch chuyển dữ liệu."
        case "shared-vram-budget": return "Mức VRAM tối đa mỗi tiến trình được dùng cho bộ nhớ Shared."
        case "hazard": return "Dùng Vulkan 1.3 dynamic rendering và rào chắn chính xác thay cho barrier thô."
        case "hazard-dispatch": return "Theo dõi phụ thuộc từng lệnh dispatch trong compute encoder để bỏ barrier thừa."
        case "image-layout-general": return "Giảm chuyển đổi layout giữa render pass và compute shader."
        case "gdq-dq": return "Nối chuỗi các lệnh compute liên tiếp trực tiếp trên phần cứng GPU."
        case "pretranslate": return "Biên dịch Metal shader sang SPIR-V trước khi vẽ để giảm khựng khung hình."
        case "pretranslate-threads": return "Số luồng CPU chạy nền để dịch sẵn shader."
        case "pipeline-threads": return "Số luồng song song khi dựng Vulkan graphics/compute pipeline."
        case "private-pool": return "Tái sử dụng vùng nhớ Private buffer nhỏ để giảm tải gọi kernel RM."
        case "image-pool": return "Tái sử dụng texture tạm thời (hữu ích cho cả WindowServer)."
        case "queue-depth": return "Số lệnh GPU tối đa được xếp hàng trước (thấp hơn giảm input lag, mặc định 16)."
        case "shader-cache-mb": return "Tự dọn bộ nhớ đệm SPIR-V / AIR khi vượt ngưỡng này (0 = không tự cắt)."
        case "fps-limit": return "Giới hạn FPS chung hoặc riêng từng app (10–1000; 0 = không giới hạn)."
        case "app-profiles": return "Bật bộ tinh chỉnh tương thích sẵn theo từng game phổ biến."
        case "angle-metal": return "Cho phép Chrome, Edge, Discord, Electron dùng ANGLE Metal phần cứng; tắt (0) khi cần khoanh vùng lỗi trình duyệt."
        case "metal4": return "Bật hỗ trợ Metal 4 family & command queue trên macOS 26; tắt (0) nếu có app bị lỗi riêng với Metal 4."
        case "gpu-accounting": return "Hiển thị mức dùng GPU % theo từng app trong Activity Monitor (tốn nhẹ CPU)."
        case "card": return "Chỉ định card chạy cho app trên máy nhiều GPU (0 = card chính, 1..7 = card phụ)."
        case "nvencvt": return "Bật bộ mã hóa video phần cứng NVIDIA cho VideoToolbox."
        case "webkit-nvdec": return "Bật giải mã video phần cứng trên Safari / WebKit qua NVWebKitFixup."
        case "sandbox-nvdec": return "Tên tiến trình các app chạy trong Sandbox được phép giải mã video GPU."
        case "wired-cap": return "Chặn trần RAM wired GPU tính bằng MiB (0 = không giới hạn, mặc định = 1/3 RAM máy)."
        case "notebook-tgp": return "Tự động mở trần công suất GPU laptop khi cắm nguồn sạc (nvrmtgp=1)."
        case "rtd3": return "Đưa GPU laptop vào trạng thái ngủ sâu D3 khi không sử dụng để mát máy & tiết kiệm pin."
        case "acpi-backlight": return "Điều khiển độ sáng màn hình laptop thông qua ACPI (nvrmacpibl=1)."
        case "aspm": return "Bật PCIe ASPM L1 trên cổng gắn card (máy bàn nên giữ Mặc định tránh rơi card khi idle)."
        case "nvrm-noflip": return "Giữ WindowServer ở đường copy an toàn thay vì zero-copy flip để sửa nháy con trỏ hoặc màn đen sau 60 giây."
        case "nvrm-settle": return "Tăng độ trễ chờ firmware (ms) trước khi bật màn hình — đặt 10000 ms để sửa lỗi lặp AppleKeyStore trên Turing."
        case "nvrm-s3-fix": return "Bật PCIe D0 settle, khôi phục ACPI eDP MUX động và EDID/hotplug màn hình khi wake từ Sleep S3 (cần NVRM đã vá S3-eDP-Wake-Fix)."
        case "nvrm-nopm": return "Tách NVRM khỏi cây quản lý nguồn ngủ của macOS trên máy bàn bị mất màn hình sau khi sleep/wake."
        case "multigpu": return "Khởi tạo tăng tốc phần cứng cho nhiều card NVIDIA cùng lúc."
        default: return d.subtitle
        }
    }

    func settingArchNote(_ d: SettingDescriptor) -> String? {
        guard let note = d.archNote else { return nil }
        guard isVI else { return note }
        switch d.id {
        case "local-map-sysmem":
            return "Cần Resizable BAR (BAR1 ≥ VRAM); máy Small-BAR sẽ tự động giữ trên System RAM an toàn."
        case "gdq-dq":
            return "Hoạt động trên Ampere, Ada và Blackwell; tự động bỏ qua an toàn trên Turing và Hopper."
        case "dlss-fg":
            return "Chỉ hoạt động trên GPU Ada (RTX 40) và Blackwell (RTX 50) có phần cứng Optical Flow."
        case "nvk-hwrt-query":
            return "Dùng nhân TTU phần cứng trên Ada / Blackwell trong NVK (v3.4+); tự động bỏ qua an toàn trên driver cũ."
        case "nvk-bar-vram":
            return "Nên tắt (0) khi xử lý sự cố card Turing/Ampere Small-BAR 256 MB không có Resizable BAR."
        case "maxpower-mw":
            return "Dành cho card máy bàn Ampere / Ada / Blackwell (laptop dùng boot-arg nvrmtgp=1)."
        case "event-wait":
            return "Tinh chỉnh cho Blackwell (RTX 50), Ada, Ampere và Turing; tắt (0) giúp giảm độ trễ dispatch."
        case "nvk-curves":
            return "Thiết kế cho pipeline Ray Tracing trên Ada (RTX 40) và Blackwell (RTX 50)."
        case "nvconv-tc64":
            return "Tương thích mọi đời từ Turing SM75 đến Blackwell SM120 (<= 27.1 KB shared mem); cần driver có PR #56."
        case "nvconv-mma":
            return "Tắt (0) trên GTX 16xx / Turing dòng T (không có Tensor Core) để chạy thuần FP32 float4 ổn định."
        case "nvconv-tf32":
            return "Cần Tensor Core (RTX 20 / 30 / 40 / 50); tự động bỏ qua an toàn trên GTX 16xx hoặc driver chưa có PR #56."
        case "nvrm-noflip":
            return "Giải pháp chính thức cho máy Turing, Small-BAR (256 MB) hoặc laptop hybrid bị chớp màn."
        case "nvrm-settle":
            return "Rất quan trọng cho dòng GTX 16 / RTX 20 (Turing) bị kẹt AppleKeyStore khi khởi động."
        case "nvrm-s3-fix":
            return "Hỗ trợ đa máy: laptop Intel/AMD có ACPI MUX, laptop dGPU-only không iGPU và máy bàn dùng màn hình DP/HDMI."
        case "nvrm-nopm":
            return "Hữu ích cho PC dùng Turing / Ampere / Blackwell bị lỗi đánh thức sau khi ngủ (sleep/wake)."
        default:
            return note
        }
    }

    func optionLabel(_ d: SettingDescriptor, _ opt: EnumOption) -> String {
        guard isVI else { return opt.label }
        switch (d.id, opt.value) {
        case ("range", "1"): return "Đầy đủ (0–255)"
        case ("range", "2"): return "Giới hạn (16–235)"
        case ("local-map-sysmem", "1"): return "System RAM (An toàn)"
        case ("local-map-sysmem", "apps"): return "Ứng dụng lên BAR1"
        case ("local-map-sysmem", "0"): return "Tất cả lên BAR1"
        case ("shared-vram", "0"), ("hazard", "0"), ("pretranslate", "0"): return "Tắt"
        case ("shared-vram", "apps"), ("hazard", "apps"), ("pretranslate", "apps"): return "Chỉ ứng dụng (Khuyên dùng)"
        case ("shared-vram", "1"), ("hazard", "1"), ("pretranslate", "1"): return "Tất cả tiến trình"
        case ("gpu-boost", "0"): return "Tắt (Mặc định idle)"
        case ("gpu-boost", "apps"): return "Chỉ ứng dụng (Khuyên dùng)"
        case ("gpu-boost", "1"): return "Theo đợt (Burst)"
        case ("gpu-boost", "hold"): return "Giữ xung tối đa (Hold)"
        case ("nvconv-tf32", "0"): return "FP32 chặt (Mặc định)"
        case ("nvconv-tf32", "1"): return "TF32 Chính xác cao (1)"
        case ("nvconv-tf32", "2"): return "TF32 Cân bằng (2)"
        case ("nvconv-tf32", "3"): return "TF32 Nhanh nhất · Max ML (3)"
        default: return opt.label
        }
    }

    func defaultDesc(_ d: SettingDescriptor) -> String {
        guard isVI else { return d.defaultDescription }
        switch d.defaultDescription {
        case "Driver Default": return "Mặc định"
        case "Auto": return "Tự động"
        case "Off": return "Tắt"
        case "On": return "Bật"
        case "System RAM": return "System RAM"
        case "Unlimited": return "Không giới hạn"
        case "Primary (0)": return "GPU chính (0)"
        case "None": return "Trống"
        case "Auto (1/3 RAM)": return "Tự động (1/3 RAM)"
        case "EDID Preferred": return "Theo EDID màn hình"
        case "Burst": return "Theo đợt (Burst)"
        case "Auto (On if installed)": return "Tự động (Bật nếu có NGX)"
        case "Firmware Default": return "Theo BIOS/Firmware"
        default: return d.defaultDescription
        }
    }
}
