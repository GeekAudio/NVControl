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
            return t("HDR, màu sắc, VRR / G-Sync, Digital Vibrance và độ phân giải HiDPI", "HDR, color output, VRR / G-Sync, Digital Vibrance, and HiDPI scaling")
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

    func presetSubtitle(_ preset: PerformancePreset, arch: GpuArchitecture) -> String {
        switch preset.id {
        case "balanced-apps":
            return t("Bật nén màu DCC, BAR1 VRAM, Shared VRAM & Hazard cho ứng dụng; giữ WindowServer nguyên bản.",
                     "DCC, BAR1 VRAM, Shared VRAM & Hazard for apps while keeping WindowServer untouched.")
        case "max-gaming":
            return arch.supportsGDQ
                ? t("Đầy đủ tối ưu Balanced + bật nối chuỗi compute phần cứng GDQ cho \(archLabel(arch)).",
                    "All Balanced tuning plus hardware Dependent-QMD chaining (GDQ) for \(archLabel(arch)).")
                : t("Đầy đủ tối ưu đồ họa & giảm độ trễ khung hình tối đa.",
                    "Full graphics optimizations tuned for lowest frame latency.")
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
        case "vibrance": return "Độ rực màu (Digital Vibrance)"
        case "hidpi": return "Chế độ HiDPI Retina"
        case "dsr": return "Siêu phân giải động (DSR)"
        case "rotscale": return "Độ phân giải scale khi xoay màn"
        case "surround": return "Ghép nhiều màn hình (Surround)"
        case "edp-backlight": return "Điều chỉnh độ sáng màn laptop (eDP AUX)"
        case "color-compression": return "Nén màu & độ sâu VRAM (DCC)"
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
        case "gpu-accounting": return "Báo % GPU lên Activity Monitor"
        case "card": return "Chọn GPU cho từng ứng dụng"
        case "nvencvt": return "Mã hóa video phần cứng NVENC (VideoToolbox)"
        case "webkit-nvdec": return "Giải mã video WebKit / Safari (NVDEC)"
        case "sandbox-nvdec": return "Danh sách app Sandbox dùng NVDEC"
        case "wired-cap": return "Giới hạn RAM Wired của Kernel"
        case "notebook-tgp": return "Tăng công suất động TGP cho Laptop"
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
        case "vibrance": return "Độ bão hòa màu hiển thị (100% là trung tính, trên 100% rực rỡ hơn)."
        case "hidpi": return "Tạo các mức phân giải sắc nét kiểu Retina gấp đôi mật độ điểm ảnh."
        case "dsr": return "Render độ phân giải cao hơn màn hình thật rồi thu nhỏ cho sắc nét hơn."
        case "rotscale": return "Mở thêm mức phân giải khi xoay dọc màn hình 90° / 270°."
        case "surround": return "Bitmask gộp nhiều màn thành một màn lớn (ví dụ 3 = màn 0 + màn 1)."
        case "edp-backlight": return "Mặc định bật; tắt nếu bị xung đột thanh chỉnh sáng trên laptop."
        case "color-compression": return "Bật nén không mất dữ liệu cho render target, MSAA và depth (WindowServer tự bỏ qua an toàn)."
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
        case "gpu-accounting": return "Hiển thị mức dùng GPU % theo từng app trong Activity Monitor (tốn nhẹ CPU)."
        case "card": return "Chỉ định card chạy cho app trên máy nhiều GPU (0 = card chính, 1..7 = card phụ)."
        case "nvencvt": return "Bật bộ mã hóa video phần cứng NVIDIA cho VideoToolbox."
        case "webkit-nvdec": return "Bật giải mã video phần cứng trên Safari / WebKit qua NVWebKitFixup."
        case "sandbox-nvdec": return "Tên tiến trình các app chạy trong Sandbox được phép giải mã video GPU."
        case "wired-cap": return "Chặn trần RAM wired GPU tính bằng MiB (0 = không giới hạn, mặc định = 1/3 RAM máy)."
        case "notebook-tgp": return "Tự động mở trần công suất GPU laptop khi cắm nguồn sạc (nvrmtgp=1)."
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
        default: return d.defaultDescription
        }
    }
}
