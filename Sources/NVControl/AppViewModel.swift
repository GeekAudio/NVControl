import AppKit
import Foundation
import NVControlCore
import Observation
import ServiceManagement
import UniformTypeIdentifiers

enum SidebarTab: String, CaseIterable, Identifiable {
    case dashboard
    case display
    case performance
    case programs
    case system

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .display: return "display"
        case .performance: return "slider.horizontal.3"
        case .programs: return "square.grid.2x2.fill"
        case .system: return "wrench.and.screwdriver.fill"
        }
    }
}

enum ChartMetric: String, CaseIterable, Identifiable {
    case temp
    case power
    case util
    case wired

    var id: String { rawValue }
}

enum MenuBarDisplayMode: String, CaseIterable, Identifiable {
    case tempAndUtil
    case tempAndPower
    case tempOnly
    case iconOnly

    var id: String { rawValue }
}

enum TelemetryPollMode: String, CaseIterable, Identifiable {
    case fast
    case balanced
    case eco
    case onDemand

    var id: String { rawValue }

    var activeSysctlSeconds: Double {
        switch self {
        case .fast: return 1.5
        case .balanced: return 2.5
        case .eco: return 5.0
        case .onDemand: return 2.5
        }
    }

    var activeSmiSeconds: Double {
        switch self {
        case .fast: return 2.0
        case .balanced: return 4.0
        case .eco: return 8.0
        case .onDemand: return 4.0
        }
    }
}

@MainActor
@Observable
final class AppViewModel {
    private static let langKey = "NVControl.language"
    private static let menuModeKey = "NVControl.menuBarMode"
    private static let pollModeKey = "NVControl.pollMode"
    private static let autoUpdateKey = "NVControl.autoCheckUpdates"
    private static let lastUpdateCheckKey = "NVControl.lastUpdateCheckTimestamp"
    private static let autoUpdateIntervalSec: TimeInterval = 12 * 3600

    var selectedTab: SidebarTab = .dashboard {
        didSet {
            guard selectedTab != oldValue else { return }
            if selectedTab == .performance {
                Task { await loadShaderCacheSizeIfNeeded() }
            } else if selectedTab == .system {
                Task { await loadSystemDiagnosticsIfNeeded() }
            }
        }
    }
    var selectedChart: ChartMetric = .temp
    var performanceSearchText: String = ""

    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.langKey)
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("io.github.xnpty.NVControl.prefsChanged"),
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    var menuBarMode: MenuBarDisplayMode {
        didSet {
            UserDefaults.standard.set(menuBarMode.rawValue, forKey: Self.menuModeKey)
            pushMenuBarUpdateIfNeeded()
            updatePollingActivity()
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("io.github.xnpty.NVControl.prefsChanged"),
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    var pollMode: TelemetryPollMode {
        didSet {
            UserDefaults.standard.set(pollMode.rawValue, forKey: Self.pollModeKey)
            pushMenuBarUpdateIfNeeded()
            if shouldPollTelemetry {
                startPolling()
            } else {
                stop()
            }
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("io.github.xnpty.NVControl.prefsChanged"),
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    var isMainWindowVisible: Bool = true {
        didSet {
            guard isMainWindowVisible != oldValue else { return }
            pushMenuBarUpdateIfNeeded()
            updatePollingActivity()
        }
    }

    var isPopoverVisible: Bool = false {
        didSet {
            guard isPopoverVisible != oldValue else { return }
            pushMenuBarUpdateIfNeeded()
            updatePollingActivity()
        }
    }

    var showMenuBarTemp: Bool {
        get { menuBarMode != .iconOnly }
        set { menuBarMode = newValue ? .tempAndUtil : .iconOnly }
    }

    var launchAtLoginEnabled: Bool = false

    // Software Update state (zero idle network spam — auto-checks at most once every 12h)
    var autoCheckUpdates: Bool {
        didSet { UserDefaults.standard.set(autoCheckUpdates, forKey: Self.autoUpdateKey) }
    }
    var isCheckingUpdates: Bool = false
    var availableUpdate: ReleaseInfo? = nil
    var updateStatusMessage: String? = nil
    var updateBannerDismissed: Bool = false

    var currentVersionString: String {
        UpdateChecker.currentBundleVersion().description
    }

    var l10n: L10n { L10n(lang: language) }

    // Hardware & static snapshots
    var gpuInfo: GpuHardwareInfo = GpuHardwareInfo()
    var displays: [DisplayInfo] = []
    var loadedKexts: [LoadedKextInfo] = []
    var binaries: [DriverBinaryInfo] = []
    var backups: [BackupEntry] = []
    var shaderCacheBytes: Int64 = 0
    var smiPath: String? = nil

    // Live telemetry
    var smi: SmiSnapshot = SmiSnapshot()
    var kernel: KernelTelemetry = KernelTelemetry()
    var liveControls: LiveKernelControls = LiveKernelControls()
    var liveZink: LiveZinkControls = LiveZinkControls()
    var zinkDefaults: ZinkDriverDefaults = ZinkDriverDefaults()
    var gameModeStatus: NullMothGameModeStatus = NullMothGameModeStatus()
    var isTogglingGameMode: Bool = false
    var s3Status: S3SleepStatus = S3SleepStatus()
    var isUpdatingS3Pmset: Bool = false
    var isInstallingS3Kexts: Bool = false
    var s3InstallStageText: String?
    var s3InstallProgress: Double?
    var s3InstallErrorDetail: String?
    private var s3InstallTask: Task<Void, Never>?
    var macOSSmoothness: MacOSUISmoothnessStatus = MacOSUISmoothnessStatus()
    var isUpdatingMacOSSmoothness: Bool = false
    var liveColorTone: LiveColorTone = LiveColorTone()
    var history: [TelemetrySample] = []

    // Config state
    var rawConfText: String = ""
    var rawBootArgs: String = ""
    var savedValues: [String: String] = [:]
    var draftValues: [String: String?] = [:]
    private(set) var cachedPlan: ApplyPlan? = nil

    // UI state
    var showReviewSheet: Bool = false
    var isApplying: Bool = false
    var hasLoadedSystemDiagnostics: Bool = false
    var hasLoadedShaderCacheSize: Bool = false
    var bannerMessage: String? = nil
    var bannerIsError: Bool = false

    private var telemetryTask: Task<Void, Never>?
    private var smiTask: Task<Void, Never>?
    private var latestRusdSnap: SmiSnapshot?
    private var rusdConsecutiveFailures: Int = 0
    private var demoProcess: Process?
    private var demoProcessMode: GPUDemoMode?
    private var appIconCache: [String: NSImage?] = [:]
    private var lastMenuBarLabel: String?
    var onMenuBarUpdate: ((String) -> Void)?

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.langKey),
           let parsed = AppLanguage(rawValue: saved) {
            self.language = parsed
        } else {
            self.language = .vi
        }

        if let savedMenu = UserDefaults.standard.string(forKey: Self.menuModeKey),
           let parsedMenu = MenuBarDisplayMode(rawValue: savedMenu) {
            self.menuBarMode = parsedMenu
        } else {
            self.menuBarMode = .tempAndUtil
        }

        if let savedPoll = UserDefaults.standard.string(forKey: Self.pollModeKey),
           let parsedPoll = TelemetryPollMode(rawValue: savedPoll) {
            self.pollMode = parsedPoll
        } else {
            self.pollMode = .balanced
        }

        if UserDefaults.standard.object(forKey: Self.autoUpdateKey) != nil {
            self.autoCheckUpdates = UserDefaults.standard.bool(forKey: Self.autoUpdateKey)
        } else {
            self.autoCheckUpdates = true
        }

        self.launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }

    var isRunningFromApplications: Bool {
        Bundle.main.bundlePath.hasPrefix("/Applications/")
    }

    var isActivelyDisplayed: Bool {
        isMainWindowVisible || isPopoverVisible
    }

    var shouldPollTelemetry: Bool {
        if isActivelyDisplayed { return true }
        return menuBarMode != .iconOnly && pollMode != .onDemand
    }

    var presets: [PerformancePreset] {
        DriverPresets.all(
            for: gpuInfo.architecture,
            isSmallBar: gpuInfo.isSmallBar,
            hasTensorCores: gpuInfo.hasTensorCores
        )
    }

    var currentPlan: ApplyPlan? {
        cachedPlan
    }

    var pendingChanges: [PendingChange] {
        cachedPlan?.changes ?? []
    }

    var hasPendingChanges: Bool {
        !(cachedPlan?.isEmpty ?? true)
    }

    private func rebuildPlanCache() {
        cachedPlan = try? ConfigEngine.buildPlan(
            desiredValues: draftValues,
            currentConfText: rawConfText,
            currentBootArgs: rawBootArgs
        )
    }

    private func pushMenuBarUpdateIfNeeded() {
        let label = menuBarLabel
        if label != lastMenuBarLabel {
            lastMenuBarLabel = label
            onMenuBarUpdate?(label)
        }
    }

    var menuBarLabel: String {
        if !shouldPollTelemetry {
            return ""
        }
        switch menuBarMode {
        case .iconOnly:
            return ""
        case .tempOnly:
            return smi.temperatureC.map { String(format: "%.0f°", $0) } ?? "GPU"
        case .tempAndPower:
            if let temp = smi.temperatureC, let power = smi.powerW {
                return String(format: "%.0f° %.0fW", temp, power)
            }
            return smi.temperatureC.map { String(format: "%.0f°", $0) } ?? "GPU"
        case .tempAndUtil:
            if let temp = smi.temperatureC {
                if let util = smi.gpuUtilPct {
                    return String(format: "%.0f° %d%%", temp, util)
                }
                return String(format: "%.0f°", temp)
            }
            if kernel.wiredPages > 0 {
                return String(format: "%.0fM", kernel.wiredMiB)
            }
            return "GPU"
        }
    }

    func start() {
        gpuInfo = SystemAccess.readGpuHardwareInfo()
        smiPath = SystemAccess.locateSmiBinary()
        let initialIokit = SystemAccess.readIOKitGpuTelemetry()
        if initialIokit.available {
            smi = initialIokit
        }
        refreshDisplays()
        Task {
            await reloadConfigAndSystem()
        }
        updatePollingActivity()
        scheduleAutoUpdateCheckIfDue()
    }

    private func scheduleAutoUpdateCheckIfDue() {
        guard autoCheckUpdates else { return }
        let lastTs = UserDefaults.standard.double(forKey: Self.lastUpdateCheckKey)
        let nowTs = Date().timeIntervalSince1970
        guard lastTs <= 0 || (nowTs - lastTs) >= Self.autoUpdateIntervalSec else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            await self?.checkForUpdates(manual: false)
        }
    }

    func checkForUpdates(manual: Bool) async {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }

        let result = await UpdateChecker.checkLatestRelease()
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastUpdateCheckKey)

        switch result {
        case let .updateAvailable(_, release):
            availableUpdate = release
            updateBannerDismissed = false
            updateStatusMessage = l10n.t(
                "Có bản cập nhật mới v\(release.version.description)",
                "Update v\(release.version.description) is available"
            )
            if manual {
                showToast(
                    l10n.t("Đã tìm thấy NVControl v\(release.version.description)! Bấm tải bộ cài .dmg ngay.",
                           "Found NVControl v\(release.version.description)! Click to download the .dmg installer."),
                    isError: false
                )
            }
        case let .upToDate(current, _):
            availableUpdate = nil
            updateStatusMessage = l10n.t(
                "Bạn đang dùng bản mới nhất (v\(current.description))",
                "Up to date (v\(current.description))"
            )
            if manual {
                showToast(
                    l10n.t("NVControl v\(current.description) đã là phiên bản mới nhất.",
                           "NVControl v\(current.description) is already up to date."),
                    isError: false
                )
            }
        case let .failed(reason):
            if manual {
                updateStatusMessage = l10n.t("Không kiểm tra được cập nhật", "Update check failed")
                showToast(
                    l10n.t("Không kiểm tra được bản cập nhật: \(reason)",
                           "Unable to check for updates: \(reason)"),
                    isError: true
                )
            }
        }
    }

    func openUpdateDownload() {
        guard let release = availableUpdate else { return }
        NSWorkspace.shared.open(release.preferredDownloadURL)
    }

    func openUpdateReleaseNotes() {
        guard let release = availableUpdate else { return }
        NSWorkspace.shared.open(release.htmlURL)
    }

    func stop() {
        telemetryTask?.cancel()
        smiTask?.cancel()
        telemetryTask = nil
        smiTask = nil
    }

    private var shouldPollRusdSmi: Bool {
        guard smiPath != nil else { return false }
        if isActivelyDisplayed { return true }
        return menuBarMode == .tempAndPower && pollMode != .onDemand
    }

    private func updatePollingActivity() {
        if !shouldPollTelemetry {
            stop()
            return
        }
        if !shouldPollRusdSmi, smiTask != nil {
            smiTask?.cancel()
            smiTask = nil
        }
        if telemetryTask == nil || (shouldPollRusdSmi && smiTask == nil) {
            startPolling()
        }
    }

    private func startPolling() {
        telemetryTask?.cancel()
        smiTask?.cancel()

        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let (k, iokit) = await Task.detached(priority: .utility) {
                    (SystemAccess.readKernelTelemetry(), SystemAccess.readIOKitGpuTelemetry())
                }.value
                if self.kernel != k {
                    self.kernel = k
                }
                if self.shouldPollRusdSmi, let rusd = self.latestRusdSnap, rusd.available {
                    let merged = rusd.merged(withFallback: iokit)
                    if self.smi != merged {
                        self.smi = merged
                    }
                } else if iokit.available, self.smi != iokit {
                    self.smi = iokit
                }
                if self.isMainWindowVisible {
                    self.appendHistorySample()
                }
                self.pushMenuBarUpdateIfNeeded()
                let interval = self.isActivelyDisplayed
                    ? self.pollMode.activeSysctlSeconds
                    : max(self.pollMode.activeSysctlSeconds * 2.5, 5.0)
                try? await Task.sleep(for: .seconds(interval))
            }
        }

        if shouldPollRusdSmi {
            smiTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    let snap = await SystemAccess.pollSmi(smiPath: self.smiPath, gpuIndex: 0)
                    if snap.source == .rusd {
                        self.rusdConsecutiveFailures = 0
                        self.latestRusdSnap = snap
                        if self.smi != snap {
                            self.smi = snap
                        }
                    } else {
                        self.rusdConsecutiveFailures += 1
                        self.latestRusdSnap = nil
                        if snap.available, self.smi != snap {
                            self.smi = snap
                        }
                    }
                    self.pushMenuBarUpdateIfNeeded()
                    let baseInterval = self.isActivelyDisplayed
                        ? self.pollMode.activeSmiSeconds
                        : max(self.pollMode.activeSmiSeconds * 2.0, 6.0)
                    let interval = self.rusdConsecutiveFailures >= 3 ? max(baseInterval, 30.0) : baseInterval
                    try? await Task.sleep(for: .seconds(interval))
                }
            }
        } else {
            smiTask = nil
        }
    }

    private func appendHistorySample() {
        let sample = TelemetrySample(
            tempC: smi.temperatureC ?? 0,
            powerW: smi.powerW ?? 0,
            gpuUtilPct: Double(smi.gpuUtilPct ?? 0),
            wiredMiB: kernel.wiredMiB
        )
        history.append(sample)
        if history.count > 60 {
            history.removeFirst(history.count - 60)
        }
    }

    func refreshDisplays() {
        displays = NSScreen.screens.enumerated().map { idx, screen in
            let scale = Double(screen.backingScaleFactor)
            let pxW = Int((screen.frame.width * screen.backingScaleFactor).rounded())
            let pxH = Int((screen.frame.height * screen.backingScaleFactor).rounded())
            let edr = Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
            let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            let did = num?.uint32Value ?? 0
            let modes = did != 0 ? LiveDisplayControl.availableModes(for: did) : []
            return DisplayInfo(
                id: "\(idx)-\(screen.localizedName)",
                displayID: did,
                name: screen.localizedName,
                pixelWidth: pxW,
                pixelHeight: pxH,
                scaleFactor: scale,
                refreshHz: screen.maximumFramesPerSecond,
                supportsEDR: edr > 1.05,
                maxEDRHeadroom: edr,
                availableModes: modes
            )
        }
    }

    func applyLiveDisplayMode(displayID: UInt32, option: DisplayModeOption) {
        guard displayID != 0 else { return }
        if LiveDisplayControl.applyDisplayMode(displayID: displayID, option: option) {
            refreshDisplays()
            showToast(
                l10n.t("Đã chuyển ngay sang \(option.resolutionLabel) · \(option.refreshHz) Hz (không cần reboot).",
                       "Switched live to \(option.resolutionLabel) · \(option.refreshHz) Hz (no reboot)."),
                isError: false
            )
        } else {
            showToast(l10n.t("Không thể chuyển chế độ hiển thị này.", "Failed to switch display mode."), isError: true)
        }
    }

    func updateLiveColorTone(_ tone: LiveColorTone) {
        liveColorTone = tone
        LiveDisplayControl.applyLiveColorTone(tone)
    }

    func resetLiveColorTone() {
        liveColorTone = LiveColorTone()
        LiveDisplayControl.resetColorTone()
        showToast(l10n.t("Đã khôi phục LUT màu mặc định của màn hình.", "Restored default display ColorSync LUT."), isError: false)
    }

    func toggleLiveSysctl(name: String, enabled: Bool) async {
        isApplying = true
        defer { isApplying = false }
        do {
            try await SystemAccess.setLiveSysctl(name: name, value: enabled ? 1 : 0)
            liveControls = SystemAccess.readLiveKernelControls()
            kernel = SystemAccess.readKernelTelemetry()
            showToast(
                l10n.t("Đã áp dụng ngay \(name)=\(enabled ? 1 : 0) (không cần reboot).",
                       "Applied \(name)=\(enabled ? 1 : 0) live (no reboot)."),
                isError: false
            )
        } catch let err as SystemCommandError where err == .cancelledByUser {
            liveControls = SystemAccess.readLiveKernelControls()
            showToast(l10n.t("Đã hủy thay đổi sysctl trực tiếp.", "Cancelled live sysctl change."), isError: false)
        } catch {
            liveControls = SystemAccess.readLiveKernelControls()
            showToast(error.localizedDescription, isError: true)
        }
    }

    func setLiveZinkEnv(key: String, value: String?) async {
        do {
            try await SystemAccess.setLiveZinkEnv(key: key, value: value)
            liveZink = await SystemAccess.readLiveZinkControls()
            let desc = value.map { "\(key)=\($0)" } ?? "\(key) (Default)"
            showToast(
                l10n.t("Đã áp dụng ngay \(desc) cho các app OpenGL/Zink mở mới (không cần reboot).",
                       "Applied \(desc) live for newly launched OpenGL/Zink apps (no reboot)."),
                isError: false
            )
        } catch {
            liveZink = await SystemAccess.readLiveZinkControls()
            showToast(error.localizedDescription, isError: true)
        }
    }

    func copyZinkEnvForLaunchers() {
        let lines = liveZink.envLines
        guard !lines.isEmpty else {
            showToast(
                l10n.t("Chưa có ghi đè nào: driver đang dùng mặc định của nó, launcher không cần thêm env.",
                       "No overrides set: the driver uses its own defaults, so the launcher needs no extra env."),
                isError: false
            )
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lines.joined(separator: "\n"), forType: .string)
        showToast(
            l10n.t("Đã copy \(lines.count) biến env. Dán vào Environment Variables của Prism / MultiMC / ATLauncher (hoặc Quit hẳn launcher rồi mở lại).",
                   "Copied \(lines.count) env vars. Paste into Prism / MultiMC / ATLauncher Environment Variables (or fully quit and reopen the launcher)."),
            isError: false
        )
    }

    func resetLiveZinkDefaults() async {
        do {
            try await SystemAccess.resetAllLiveZinkEnv()
            liveZink = await SystemAccess.readLiveZinkControls()
            showToast(
                l10n.t("Đã xóa toàn bộ ghi đè OpenGL/Zink về mặc định driver.",
                       "Cleared all live OpenGL/Zink overrides back to driver defaults."),
                isError: false
            )
        } catch {
            liveZink = await SystemAccess.readLiveZinkControls()
            showToast(error.localizedDescription, isError: true)
        }
    }

    func applyZinkTuringAntiFlicker() async {
        do {
            try await SystemAccess.setLiveZinkEnvBatch([
                ("NVKZINK_SKIP_FLUSH_EVERY", "1"),
                ("NVKZINK_ASYNC_PRESENT", "0"),
                ("NULLMOTH_PRESENT_MAILBOX", "0")
            ])
            liveZink = await SystemAccess.readLiveZinkControls()
            showToast(
                l10n.t("Đã bật bộ chống nháy OpenGL cho Turing / Small-BAR (SKIP_FLUSH=1, ASYNC=0, MAILBOX=0). Mở lại game/app OpenGL để áp dụng.",
                       "Enabled Turing / Small-BAR OpenGL anti-flicker (SKIP_FLUSH=1, ASYNC=0, MAILBOX=0). Relaunch OpenGL apps to apply."),
                isError: false
            )
        } catch {
            liveZink = await SystemAccess.readLiveZinkControls()
            showToast(error.localizedDescription, isError: true)
        }
    }

    func applyZinkBoostFPS() async {
        do {
            try await SystemAccess.setLiveZinkEnvBatch([
                ("NVKZINK_SKIP_FLUSH_EVERY", nil),
                ("NVKZINK_ASYNC_PRESENT", nil),
                ("NULLMOTH_PRESENT_MAILBOX", nil),
                ("NVKZINK_GLTHREAD", "1"),
                ("NVKZINK_NO_ERROR", "1"),
                ("NVKZINK_PRESENT", "native")
            ])
            liveZink = await SystemAccess.readLiveZinkControls()
            showToast(
                l10n.t("Đã bật tối ưu FPS OpenGL (glthread=1, no_error=1, present=native). Mở lại Minecraft/app OpenGL để áp dụng.",
                       "Enabled OpenGL FPS boost (glthread=1, no_error=1, present=native). Relaunch Minecraft/OpenGL apps to apply."),
                isError: false
            )
        } catch {
            liveZink = await SystemAccess.readLiveZinkControls()
            showToast(error.localizedDescription, isError: true)
        }
    }

    func applySafeS3Pmset() async {
        guard !isUpdatingS3Pmset else { return }
        isUpdatingS3Pmset = true
        defer { isUpdatingS3Pmset = false }
        do {
            try await SystemAccess.applySafeS3Pmset()
            s3Status = await SystemAccess.readS3SleepStatus(bootArgs: rawBootArgs)
            showToast(
                l10n.t("Đã tối ưu pmset cho Sleep S3 (hibernatemode=0, standby=0, autopoweroff=0, powernap=0).",
                       "Optimized pmset for S3 Sleep (hibernatemode=0, standby=0, autopoweroff=0, powernap=0)."),
                isError: false
            )
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func restoreDefaultPmset() async {
        guard !isUpdatingS3Pmset else { return }
        isUpdatingS3Pmset = true
        defer { isUpdatingS3Pmset = false }
        do {
            try await SystemAccess.restoreDefaultPmset()
            s3Status = await SystemAccess.readS3SleepStatus(bootArgs: rawBootArgs)
            showToast(
                l10n.t("Đã khôi phục pmset về mặc định macOS (hibernatemode=3, standby=1, autopoweroff=1).",
                       "Restored macOS default pmset (hibernatemode=3, standby=1, autopoweroff=1)."),
                isError: false
            )
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func applyMacOSUISmoothness() async {
        guard !isUpdatingMacOSSmoothness else { return }
        isUpdatingMacOSSmoothness = true
        defer { isUpdatingMacOSSmoothness = false }
        do {
            try await SystemAccess.applyMacOSUISmoothness()
            macOSSmoothness = SystemAccess.readMacOSUISmoothnessStatus()
            showToast(
                l10n.t("Đã tối ưu độ mượt giao diện macOS (Dock, Finder, hiệu ứng cửa sổ & QuickLook) và khởi động lại Dock/Finder.",
                       "Applied macOS UI smoothness tweaks (Dock, Finder, window animations & QuickLook) and restarted Dock/Finder."),
                isError: false
            )
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func restoreMacOSUIDefaults() async {
        guard !isUpdatingMacOSSmoothness else { return }
        isUpdatingMacOSSmoothness = true
        defer { isUpdatingMacOSSmoothness = false }
        do {
            try await SystemAccess.restoreMacOSUIDefaults()
            macOSSmoothness = SystemAccess.readMacOSUISmoothnessStatus()
            showToast(
                l10n.t("Đã khôi phục hiệu ứng Dock, Finder và cửa sổ về mặc định macOS.",
                       "Restored Dock, Finder, and window animations to macOS defaults."),
                isError: false
            )
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func installMatchingS3Kexts() async {
        guard !isInstallingS3Kexts else { return }
        s3InstallTask?.cancel()
        s3InstallErrorDetail = nil
        isInstallingS3Kexts = true
        let ver = s3Status.driverReleaseKey
        let verLabel = ver.isEmpty ? "" : " (v\(ver))"
        s3InstallProgress = nil
        s3InstallStageText = l10n.t(
            "Bước 1/6: Đang kiểm tra bản phát hành S3 phù hợp\(verLabel)...",
            "Step 1/6: Checking matching S3 release\(verLabel)..."
        )

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isInstallingS3Kexts = false
                self.s3InstallStageText = nil
                self.s3InstallProgress = nil
                self.s3InstallTask = nil
            }
            do {
                let result = try await S3KextInstaller.downloadVerifyAndInstall(
                    driverVersion: ver,
                    currentBootArgs: self.rawBootArgs,
                    enableBootArgIfMissing: true,
                    onProgress: { [weak self] stage in
                        Task { @MainActor [weak self] in
                            guard let self, self.isInstallingS3Kexts else { return }
                            self.applyS3ProgressStage(stage, verLabel: verLabel)
                        }
                    }
                )
                await self.reloadConfigAndSystem()
                if result.alreadyPatched && !result.bootArgAdded {
                    self.showToast(
                        self.l10n.t("Bộ kext S3 (\(result.releaseTag)) đã được cài sẵn và nvrms3fix đã bật.",
                                    "S3 kexts (\(result.releaseTag)) are already installed and nvrms3fix is active."),
                        isError: false
                    )
                } else {
                    let argNoteVi = result.bootArgAdded ? " và tự bật nvrms3fix=1" : ""
                    let argNoteEn = result.bootArgAdded ? " and enabled nvrms3fix=1" : ""
                    self.showToast(
                        self.l10n.t("Đã cài xong NVRM.kext + NVRMFB.kext (\(result.releaseTag)) vào AuxKC\(argNoteVi). Khởi động lại máy để kích hoạt Sleep S3.",
                                    "Installed NVRM.kext + NVRMFB.kext (\(result.releaseTag)) into AuxKC\(argNoteEn). Reboot to activate S3 wake recovery."),
                        isError: false
                    )
                }
            } catch is CancellationError {
                self.showToast(
                    self.l10n.t("Đã hủy tải/cài Kext S3.", "Cancelled S3 kext download/installation."),
                    isError: false
                )
            } catch {
                let detail = error.localizedDescription
                self.s3InstallErrorDetail = detail
                self.showToast(detail, isError: true)
            }
        }
        s3InstallTask = task
        await task.value
    }

    @MainActor
    private func applyS3ProgressStage(_ stage: S3KextInstallStage, verLabel: String) {
        switch stage {
        case .checkingRelease:
            s3InstallProgress = nil
            s3InstallStageText = l10n.t(
                "Bước 1/6: Đang kiểm tra bản phát hành S3\(verLabel)...",
                "Step 1/6: Checking matching S3 release\(verLabel)..."
            )
        case let .downloading(received, total, bytesPerSec):
            let recMB = Double(received) / (1024.0 * 1024.0)
            let speedMB = bytesPerSec / (1024.0 * 1024.0)
            if total > 0 {
                let totMB = Double(total) / (1024.0 * 1024.0)
                let fraction = min(1.0, max(0.0, Double(received) / Double(total)))
                let pct = Int((fraction * 100.0).rounded())
                s3InstallProgress = fraction
                s3InstallStageText = l10n.t(
                    String(format: "Bước 2/6: Đang tải %.1f / %.1f MB (%d%% · %.1f MB/s)...", recMB, totMB, pct, speedMB),
                    String(format: "Step 2/6: Downloading %.1f / %.1f MB (%d%% · %.1f MB/s)...", recMB, totMB, pct, speedMB)
                )
            } else {
                s3InstallProgress = nil
                s3InstallStageText = l10n.t(
                    String(format: "Bước 2/6: Đang tải %.1f MB (%.1f MB/s)...", recMB, speedMB),
                    String(format: "Step 2/6: Downloading %.1f MB (%.1f MB/s)...", recMB, speedMB)
                )
            }
        case .verifyingChecksum:
            s3InstallProgress = 1.0
            s3InstallStageText = l10n.t(
                "Bước 3/6: Đang kiểm tra SHA-256 của gói kext...",
                "Step 3/6: Verifying archive SHA-256..."
            )
        case .extracting:
            s3InstallProgress = nil
            s3InstallStageText = l10n.t(
                "Bước 4/6: Đang giải nén & kiểm tra chữ ký kext...",
                "Step 4/6: Extracting & verifying kext signatures..."
            )
        case .preflightCheck:
            s3InstallProgress = nil
            s3InstallStageText = l10n.t(
                "Bước 5/6: Đang kiểm tra tương thích AuxKC & driver...",
                "Step 5/6: Checking AuxKC & driver compatibility..."
            )
        case .installingPrivileged:
            s3InstallProgress = nil
            s3InstallStageText = l10n.t(
                "Bước 6/6: Nhập mật khẩu Admin & đang rebuild AuxKC (có thể mất 15–45s)...",
                "Step 6/6: Enter Admin password & rebuilding AuxKC (may take 15–45s)..."
            )
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func cancelS3KextInstall() {
        s3InstallTask?.cancel()
    }

    func copyS3InstallError() {
        guard let detail = s3InstallErrorDetail, !detail.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(detail, forType: .string)
        showToast(l10n.t("Đã copy chi tiết lỗi.", "Copied error details."), isError: false)
    }

    func setNullMothGameModeEnabled(_ enabled: Bool) async {
        guard !isTogglingGameMode else { return }
        isTogglingGameMode = true
        defer { isTogglingGameMode = false }
        do {
            try await SystemAccess.setNullMothGameModeEnabled(enabled, currentConfText: rawConfText)
            await reloadConfigAndSystem()
            showToast(
                enabled
                    ? l10n.t("Đã bật lại NullMoth Game Mode (daemon + indicator) và khôi phục mặc định GPU priority trong nvrm610.conf.",
                             "Enabled NullMoth Game Mode (daemon + indicator) and restored default GPU priority in nvrm610.conf.")
                    : l10n.t("Đã tắt hoàn toàn NullMoth Game Mode (dừng daemon + indicator, khôi phục process và đặt NVMTL_GAME_GPU_PRIORITY=0 / NVMTL_GAME_LOWER_BACKGROUND=0).",
                             "Disabled NullMoth Game Mode (stopped daemon + indicator, restored processes, and set NVMTL_GAME_GPU_PRIORITY=0 / NVMTL_GAME_LOWER_BACKGROUND=0)."),
                isError: false
            )
        } catch let err as SystemCommandError where err == .cancelledByUser {
            gameModeStatus = await SystemAccess.readNullMothGameModeStatus()
            showToast(l10n.t("Đã hủy thay đổi NullMoth Game Mode.", "Cancelled NullMoth Game Mode change."), isError: false)
        } catch {
            gameModeStatus = await SystemAccess.readNullMothGameModeStatus()
            showToast(error.localizedDescription, isError: true)
        }
    }

    func reloadConfigAndSystem() async {
        // Defer heavy System-tab binary SHA-256 hashing, backup scanning, and shader cache traversal
        // until the user actually visits the Performance or System tabs.
        async let confTask: String = Task.detached(priority: .utility) { SystemAccess.readConfText() }.value
        async let bootTask = SystemAccess.readBootArgs()
        async let kextsTask = SystemAccess.readLoadedKexts()
        async let zinkTask = SystemAccess.readLiveZinkControls()
        async let gameModeTask = SystemAccess.readNullMothGameModeStatus()
        async let s3Task = SystemAccess.readS3SleepStatus()
        async let zinkDefaultsTask: ZinkDriverDefaults = Task.detached(priority: .utility) {
            SystemAccess.readZinkDriverDefaults()
        }.value

        let (confText, bootArgs, kexts, zinkState, gmState, s3State, zDefaults) = await (confTask, bootTask, kextsTask, zinkTask, gameModeTask, s3Task, zinkDefaultsTask)

        rawConfText = confText
        rawBootArgs = bootArgs
        savedValues = ConfigEngine.readAllValues(confText: rawConfText, bootArgs: rawBootArgs)
        draftValues = [:]
        for desc in DriverCatalog.all {
            draftValues.updateValue(savedValues[desc.id], forKey: desc.id)
        }
        rebuildPlanCache()

        loadedKexts = kexts
        liveControls = SystemAccess.readLiveKernelControls()
        liveZink = zinkState
        zinkDefaults = zDefaults
        gameModeStatus = gmState
        s3Status = s3State
        macOSSmoothness = SystemAccess.readMacOSUISmoothnessStatus()
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
        refreshDisplays()

        if selectedTab == .performance || hasLoadedShaderCacheSize {
            await loadShaderCacheSizeIfNeeded(force: true)
        }
        if selectedTab == .system || hasLoadedSystemDiagnostics {
            await loadSystemDiagnosticsIfNeeded(force: true)
        }
    }

    func loadSystemDiagnosticsIfNeeded(force: Bool = false) async {
        guard force || !hasLoadedSystemDiagnostics else { return }
        async let binsTask: [DriverBinaryInfo] = Task.detached(priority: .utility) { SystemAccess.readDriverBinaries() }.value
        async let backupsTask: [BackupEntry] = Task.detached(priority: .utility) { SystemAccess.listBackups() }.value
        let (bins, bks) = await (binsTask, backupsTask)
        binaries = bins
        backups = bks
        hasLoadedSystemDiagnostics = true
    }

    func loadShaderCacheSizeIfNeeded(force: Bool = false) async {
        guard force || !hasLoadedShaderCacheSize else { return }
        shaderCacheBytes = await Task.detached(priority: .utility) { SystemAccess.computeShaderCacheBytes() }.value
        hasLoadedShaderCacheSize = true
    }

    // MARK: - App Preferences & Install

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            showToast(
                launchAtLoginEnabled
                    ? l10n.t("Đã bật tự khởi động NVControl cùng macOS.", "Enabled Launch at Login.")
                    : l10n.t("Đã tắt tự khởi động NVControl cùng macOS.", "Disabled Launch at Login."),
                isError: false
            )
        } catch {
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            showToast(
                l10n.t("Cần cài NVControl vào /Applications trước khi bật tự khởi động (\(error.localizedDescription)).",
                       "Install NVControl to /Applications before enabling Launch at Login (\(error.localizedDescription))."),
                isError: true
            )
        }
    }

    func installToApplications() async {
        isApplying = true
        defer { isApplying = false }
        do {
            try await SystemAccess.installBundleToApplications(bundlePath: Bundle.main.bundlePath)
            showToast(
                l10n.t("Đã cài NVControl vào /Applications/NVControl.app!", "Installed NVControl to /Applications/NVControl.app!"),
                isError: false
            )
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast(l10n.t("Đã hủy cài vào /Applications.", "Cancelled installing to /Applications."), isError: false)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Value Accessors

    func value(for id: String) -> String? {
        if let boxed = draftValues[id] {
            return boxed
        }
        return savedValues[id]
    }

    func setValue(_ newValue: String?, for id: String) {
        draftValues.updateValue(newValue, forKey: id)
        rebuildPlanCache()
    }

    func discardChanges() {
        for desc in DriverCatalog.all {
            draftValues.updateValue(savedValues[desc.id], forKey: desc.id)
        }
        rebuildPlanCache()
        showToast(l10n.t("Đã hủy các thay đổi chưa lưu.", "Discarded unsaved edits."), isError: false)
    }

    func applyPreset(_ preset: PerformancePreset) {
        let pname = l10n.presetName(preset)
        if preset.id != "safe-stock", matchesPreset(preset) {
            // Clicking an already-active preset toggles it OFF cleanly back to default overrides.
            for id in preset.values.keys {
                draftValues.updateValue(nil, forKey: id)
            }
            rebuildPlanCache()
            showToast(
                l10n.t("Đã tắt cấu hình \"\(pname)\" (về mặc định). Bấm Áp dụng để lưu.",
                       "Turned off preset \"\(pname)\" (reverted to defaults). Click Apply to save."),
                isError: false
            )
            return
        }

        for (id, val) in preset.values {
            draftValues.updateValue(val, forKey: id)
        }
        rebuildPlanCache()
        showToast(
            l10n.t("Đã chọn cấu hình \"\(pname)\". Bấm Áp dụng để lưu.", "Staged preset \"\(pname)\". Click Apply to save."),
            isError: false
        )
    }

    func matchesPreset(_ preset: PerformancePreset) -> Bool {
        for (id, expected) in preset.values {
            if value(for: id) != expected {
                return false
            }
        }
        return true
    }

    // MARK: - Privileged Operations

    func commitPendingChanges() async {
        do {
            let plan = try ConfigEngine.buildPlan(
                desiredValues: draftValues,
                currentConfText: rawConfText,
                currentBootArgs: rawBootArgs
            )
            guard !plan.isEmpty else {
                showReviewSheet = false
                return
            }
            isApplying = true
            defer { isApplying = false }
            try await SystemAccess.applyPlan(plan)
            showReviewSheet = false
            await reloadConfigAndSystem()
            if plan.needsReboot {
                showToast(
                    l10n.t("Đã lưu! Hãy khởi động lại macOS để áp dụng boot-args mới.", "Saved! Reboot macOS to activate updated boot-args."),
                    isError: false
                )
            } else if plan.needsRelogin {
                showToast(
                    l10n.t("Đã lưu! Mở lại ứng dụng (hoặc đăng xuất lại cho WindowServer).", "Saved! Relaunch apps (or log out for WindowServer)."),
                    isError: false
                )
            } else {
                showToast(
                    l10n.t("Đã lưu! Mở lại ứng dụng để dùng cấu hình mới.", "Saved! Relaunch apps to use updated settings."),
                    isError: false
                )
            }
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast(l10n.t("Đã hủy xác thực — chưa ghi thay đổi nào.", "Authorization cancelled — no changes written."), isError: false)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func clearShaderCaches() async {
        isApplying = true
        defer { isApplying = false }
        do {
            try await SystemAccess.clearShaderCaches()
            shaderCacheBytes = await Task.detached(priority: .utility) { SystemAccess.computeShaderCacheBytes() }.value
            showToast(l10n.t("Đã dọn sạch bộ nhớ đệm Shader Cache.", "Cleared shader caches."), isError: false)
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast(l10n.t("Đã hủy dọn Shader Cache.", "Cancelled clearing shader cache."), isError: false)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func runRollback(_ entry: BackupEntry) async {
        guard let script = entry.rollbackScriptPath else { return }
        isApplying = true
        defer { isApplying = false }
        do {
            try await SystemAccess.runRollbackScript(at: script)
            await reloadConfigAndSystem()
            showToast(
                l10n.t("Đã khôi phục bản sao lưu \"\(entry.name)\". Khởi động lại nếu có khôi phục kext.", "Restored backup \"\(entry.name)\". Reboot if kext was rolled back."),
                isError: false
            )
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast(l10n.t("Đã hủy khôi phục.", "Rollback cancelled."), isError: false)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func exportProfile() {
        do {
            let data = try ConfigEngine.exportProfileJSON(values: draftValues, gpuName: gpuInfo.name)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "nvcontrol-profile.json"
            panel.title = l10n.t("Xuất hồ sơ cấu hình NVControl", "Export NVControl Profile")
            if panel.runModal() == .OK, let url = panel.url {
                try data.write(to: url, options: .atomic)
                showToast(
                    l10n.t("Đã xuất hồ sơ cấu hình ra \(url.lastPathComponent).", "Exported profile to \(url.lastPathComponent)."),
                    isError: false
                )
            }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func importProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = l10n.t("Nhập hồ sơ cấu hình NVControl (.json)", "Import NVControl Profile (.json)")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let imported = try ConfigEngine.importProfileJSON(data)
            draftValues = imported
            rebuildPlanCache()
            showToast(
                l10n.t("Đã nạp hồ sơ từ \(url.lastPathComponent). Kiểm tra thanh dưới và bấm Áp dụng để lưu.",
                       "Staged profile from \(url.lastPathComponent). Review and click Apply to save."),
                isError: false
            )
        } catch {
            showToast(
                l10n.t("Hồ sơ không hợp lệ: \(error.localizedDescription)", "Invalid profile: \(error.localizedDescription)"),
                isError: true
            )
        }
    }

    func exportDiagnostics() async {
        await loadSystemDiagnosticsIfNeeded()
        let report = SystemAccess.buildSanitizedDiagnosticsReport(
            gpu: gpuInfo,
            smi: smi,
            kernel: kernel,
            kexts: loadedKexts,
            binaries: binaries,
            confText: rawConfText,
            bootArgs: rawBootArgs
        )
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "nvcontrol-diagnostics.txt"
        panel.title = l10n.t("Xuất báo cáo chẩn đoán sạch", "Export Sanitized Diagnostics Report")
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try report.write(to: url, atomically: true, encoding: .utf8)
                showToast(
                    l10n.t("Đã xuất báo cáo sạch ra \(url.lastPathComponent).", "Exported sanitized report to \(url.lastPathComponent)."),
                    isError: false
                )
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func pickExecutableNameFromAppBundle() -> String? {
        let panel = NSOpenPanel()
        panel.title = l10n.t("Chọn ứng dụng (.app)", "Choose an Application (.app)")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        if let bundle = Bundle(url: url),
           let execName = bundle.object(forInfoDictionaryKey: "CFBundleExecutable") as? String,
           !execName.isEmpty {
            return execName
        }
        return url.deletingPathExtension().lastPathComponent
    }

    func iconForProcessName(_ name: String) -> NSImage? {
        if let cached = appIconCache[name] {
            return cached
        }
        let candidates = [
            "/Applications/\(name).app",
            "/System/Applications/\(name).app",
            "\(NSHomeDirectory())/Applications/\(name).app"
        ]
        var found: NSImage? = nil
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            found = NSWorkspace.shared.icon(forFile: path)
            break
        }
        if appIconCache.count >= 24 {
            appIconCache.removeAll()
        }
        appIconCache[name] = found
        return found
    }

    func openGPUDemo(mode: GPUDemoMode) {
        // Launch Port Atrium RTX / DLSS 4 showcase in an isolated child process so closing it
        // immediately releases 100% of NGX DLSS + BVH + VRAM + worker threads back to macOS!
        if let running = demoProcess, running.isRunning {
            if demoProcessMode == mode {
                if let app = NSRunningApplication(processIdentifier: running.processIdentifier) {
                    app.activate(options: [])
                }
                return
            }
            running.terminate()
            demoProcess = nil
            demoProcessMode = nil
        }

        guard let execURL = Bundle.main.executableURL else { return }
        let proc = Process()
        proc.executableURL = execURL
        let modeArg = (mode == .rtNative) ? "--demo-rt" : "--demo-dlss"
        proc.arguments = ["--demo-only", modeArg, "--lang", language.rawValue]
        proc.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                self?.demoProcess = nil
                self?.demoProcessMode = nil
            }
        }
        do {
            try proc.run()
            demoProcess = proc
            demoProcessMode = mode
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func shutdown() {
        stop()
        if let running = demoProcess, running.isRunning {
            running.terminate()
        }
        demoProcess = nil
        demoProcessMode = nil
    }

    func showToast(_ message: String, isError: Bool) {
        bannerMessage = message
        bannerIsError = isError
    }
}

private extension SystemCommandError {
    static func == (lhs: SystemCommandError, rhs: SystemCommandError) -> Bool {
        switch (lhs, rhs) {
        case (.cancelledByUser, .cancelledByUser): return true
        case let (.executionFailed(a), .executionFailed(b)): return a == b
        default: return false
        }
    }
}
