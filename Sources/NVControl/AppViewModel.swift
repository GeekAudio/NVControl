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
            guard language != oldValue else { return }
            UserDefaults.standard.set(language.rawValue, forKey: AppLanguage.preferenceKey)
            onLanguageChange?()
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("io.github.geekaudio.NVControl.prefsChanged"),
                object: language.rawValue,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    @ObservationIgnored var onLanguageChange: (() -> Void)?

    var menuBarMode: MenuBarDisplayMode {
        didSet {
            UserDefaults.standard.set(menuBarMode.rawValue, forKey: Self.menuModeKey)
            pushMenuBarUpdateIfNeeded()
            updatePollingActivity()
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("io.github.geekaudio.NVControl.prefsChanged"),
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
                Notification.Name("io.github.geekaudio.NVControl.prefsChanged"),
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
    private var lastUpdateResult: UpdateCheckResult?
    var updateBannerDismissed: Bool = false

    var updateStatusMessage: String? {
        switch lastUpdateResult {
        case let .updateAvailable(_, release):
            return l10n.t("发现新版本 v\(release.version)", "Update v\(release.version) is available")
        case let .upToDate(current, _):
            return l10n.t("已是最新版本（v\(current)）", "Up to date (v\(current))")
        case .failed:
            return l10n.t("检查更新失败", "Update check failed")
        case nil:
            return nil
        }
    }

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
    var s3InstallError: (any Error)?
    private var s3InstallStage: S3KextInstallStage?
    private var s3InstallTask: Task<Void, Never>?

    var s3InstallStageText: String? {
        s3InstallStage.map { l10n.s3InstallStatus($0, version: s3Status.driverReleaseKey, progress: s3InstallProgress) }
    }

    var s3InstallProgress: Double? {
        switch s3InstallStage {
        case let .downloading(received, total, _) where total > 0:
            return min(1, max(0, Double(received) / Double(total)))
        case .verifyingChecksum:
            return 1
        default:
            return nil
        }
    }

    var s3InstallErrorDetail: String? {
        s3InstallError.map { l10n.errorDetail($0) }
    }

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
    private var bannerText: (zh: String, en: String)?
    var bannerMessage: String? {
        bannerText.map { l10n.t($0.zh, $0.en) }
    }
    private(set) var bannerIsError: Bool = false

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
        self.language = AppLanguage.preferred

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
            lastUpdateResult = result
            if manual {
                showToast(
                    "发现 NVControl v\(release.version.description)！点击即可下载 .dmg 安装包。",
                    "Found NVControl v\(release.version.description)! Click to download the .dmg installer."
                )
            }
        case let .upToDate(current, _):
            availableUpdate = nil
            lastUpdateResult = result
            if manual {
                showToast(
                    "NVControl v\(current.description) 已是最新版本。",
                    "NVControl v\(current.description) is already up to date."
                )
            }
        case let .failed(reason):
            if manual {
                lastUpdateResult = result
                showToast(
                    "无法检查更新：\(reason)",
                    "Unable to check for updates: \(reason)",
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
                "已立即切换到 \(option.resolutionLabel) · \(option.refreshHz) Hz（无需重启）。",
                "Switched live to \(option.resolutionLabel) · \(option.refreshHz) Hz (no reboot)."
            )
        } else {
            showToast("无法切换此显示模式。", "Failed to switch display mode.", isError: true)
        }
    }

    func updateLiveColorTone(_ tone: LiveColorTone) {
        liveColorTone = tone
        LiveDisplayControl.applyLiveColorTone(tone)
    }

    func resetLiveColorTone() {
        liveColorTone = LiveColorTone()
        LiveDisplayControl.resetColorTone()
        showToast("已恢复显示器默认 ColorSync LUT。", "Restored default display ColorSync LUT.")
    }

    func toggleLiveSysctl(name: String, enabled: Bool) async {
        isApplying = true
        defer { isApplying = false }
        do {
            try await SystemAccess.setLiveSysctl(name: name, value: enabled ? 1 : 0)
            liveControls = SystemAccess.readLiveKernelControls()
            kernel = SystemAccess.readKernelTelemetry()
            showToast(
                "已立即应用 \(name)=\(enabled ? 1 : 0)（无需重启）。",
                "Applied \(name)=\(enabled ? 1 : 0) live (no reboot)."
            )
        } catch let err as SystemCommandError where err == .cancelledByUser {
            liveControls = SystemAccess.readLiveKernelControls()
            showToast("已取消实时 sysctl 更改。", "Cancelled live sysctl change.")
        } catch {
            liveControls = SystemAccess.readLiveKernelControls()
            showError(error, "无法更改实时内核设置", "Could not change the live kernel setting")
        }
    }

    func setLiveZinkEnv(key: String, value: String?) async {
        do {
            try await SystemAccess.setLiveZinkEnv(key: key, value: value)
            liveZink = await SystemAccess.readLiveZinkControls()
            let assignment = value.map { "\(key)=\($0)" }
            showToast(
                "已立即设置 \(assignment ?? "\(key)（默认）")，对新打开的 OpenGL/Zink 应用生效。",
                "Applied \(assignment ?? "\(key) (Default)") live for newly launched OpenGL/Zink apps (no reboot)."
            )
        } catch {
            liveZink = await SystemAccess.readLiveZinkControls()
            showError(error, "无法更改 OpenGL/Zink 设置", "Could not change the OpenGL/Zink setting")
        }
    }

    func copyZinkEnvForLaunchers() {
        let lines = liveZink.envLines
        guard !lines.isEmpty else {
            showToast(
                "当前使用驱动默认设置，启动器无需添加环境变量。",
                "No overrides set: the driver uses its own defaults, so the launcher needs no extra env."
            )
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lines.joined(separator: "\n"), forType: .string)
        showToast(
            "已复制 \(lines.count) 项环境变量。可粘贴到 Prism、MultiMC 或 ATLauncher 的环境变量设置，也可完全退出后重新打开启动器。",
            "Copied \(lines.count) env vars. Paste into Prism / MultiMC / ATLauncher Environment Variables (or fully quit and reopen the launcher)."
        )
    }

    func resetLiveZinkDefaults() async {
        do {
            try await SystemAccess.resetAllLiveZinkEnv()
            liveZink = await SystemAccess.readLiveZinkControls()
            showToast(
                "已清除全部 OpenGL/Zink 覆盖项并恢复驱动默认值。",
                "Cleared all live OpenGL/Zink overrides back to driver defaults."
            )
        } catch {
            liveZink = await SystemAccess.readLiveZinkControls()
            showError(error, "无法恢复 OpenGL/Zink 默认值", "Could not reset the OpenGL/Zink defaults")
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
                "已启用 Turing / Small-BAR OpenGL 防闪烁（SKIP_FLUSH=1、ASYNC=0、MAILBOX=0）。请重新打开游戏/OpenGL 应用。",
                "Enabled Turing / Small-BAR OpenGL anti-flicker (SKIP_FLUSH=1, ASYNC=0, MAILBOX=0). Relaunch OpenGL apps to apply."
            )
        } catch {
            liveZink = await SystemAccess.readLiveZinkControls()
            showError(error, "无法启用 OpenGL 防闪烁", "Could not enable the OpenGL anti-flicker settings")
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
                "已启用 OpenGL 帧率优化（glthread=1、no_error=1、present=native）。请重新打开 Minecraft/OpenGL 应用。",
                "Enabled OpenGL FPS boost (glthread=1, no_error=1, present=native). Relaunch Minecraft/OpenGL apps to apply."
            )
        } catch {
            liveZink = await SystemAccess.readLiveZinkControls()
            showError(error, "无法启用 OpenGL 帧率优化", "Could not enable the OpenGL FPS settings")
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
                "已优化 S3 睡眠的 pmset 设置（hibernatemode=0、standby=0、autopoweroff=0、powernap=0）。",
                "Optimized pmset for S3 Sleep (hibernatemode=0, standby=0, autopoweroff=0, powernap=0)."
            )
        } catch {
            showError(error, "无法优化 S3 睡眠设置", "Could not optimize S3 sleep settings")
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
                "已恢复 macOS 默认电源设置（hibernatemode=3、standby=1、autopoweroff=1）。",
                "Restored macOS default pmset (hibernatemode=3, standby=1, autopoweroff=1)."
            )
        } catch {
            showError(error, "无法恢复默认电源设置", "Could not restore default power settings")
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
                "已应用 macOS 界面流畅度设置，并重新启动 Dock 和访达。",
                "Applied macOS UI smoothness tweaks (Dock, Finder, window animations & QuickLook) and restarted Dock/Finder."
            )
        } catch {
            showError(error, "无法应用 macOS 界面流畅度设置", "Could not apply macOS UI smoothness settings")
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
                "已将 Dock、访达和窗口动画恢复为 macOS 默认设置。",
                "Restored Dock, Finder, and window animations to macOS defaults."
            )
        } catch {
            showError(error, "无法恢复 macOS 默认界面设置", "Could not restore the default macOS UI settings")
        }
    }

    func installMatchingS3Kexts() async {
        guard !isInstallingS3Kexts else { return }
        s3InstallTask?.cancel()
        s3InstallError = nil
        isInstallingS3Kexts = true
        let ver = s3Status.driverReleaseKey
        s3InstallStage = .checkingRelease

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isInstallingS3Kexts = false
                self.s3InstallStage = nil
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
                            self.s3InstallStage = stage
                            if stage == .installingPrivileged {
                                NSApp.activate(ignoringOtherApps: true)
                            }
                        }
                    }
                )
                await self.reloadConfigAndSystem()
                if result.alreadyPatched && !result.bootArgAdded {
                    self.showToast(
                        "已安装 S3 Kext（\(result.releaseTag)），nvrms3fix 已开启。",
                        "S3 kexts (\(result.releaseTag)) are already installed and nvrms3fix is active."
                    )
                } else {
                    let argNoteZH = result.bootArgAdded ? "，并启用了 nvrms3fix=1" : ""
                    let argNoteEn = result.bootArgAdded ? " and enabled nvrms3fix=1" : ""
                    self.showToast(
                        "已将 NVRM.kext 和 NVRMFB.kext（\(result.releaseTag)）装入 AuxKC\(argNoteZH)。重启后启用 S3 唤醒恢复。",
                        "Installed NVRM.kext + NVRMFB.kext (\(result.releaseTag)) into AuxKC\(argNoteEn). Reboot to activate S3 wake recovery."
                    )
                }
            } catch is CancellationError {
                self.showToast("已取消下载和安装 S3 Kext。", "Cancelled S3 kext download/installation.")
            } catch {
                self.s3InstallError = error
                self.showError(error, "无法安装 S3 Kext", "Could not install the S3 kexts")
            }
        }
        s3InstallTask = task
        await task.value
    }

    func cancelS3KextInstall() {
        s3InstallTask?.cancel()
    }

    func copyS3InstallError() {
        guard let detail = s3InstallErrorDetail, !detail.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(detail, forType: .string)
        showToast("已复制错误详情。", "Copied error details.")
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
                    ? "已重新启用 NullMoth 游戏模式的后台服务和指示器，并恢复 nvrm610.conf 中的默认 GPU 优先级。"
                    : "已关闭 NullMoth 游戏模式的后台服务和指示器，恢复进程优先级，并设置 NVMTL_GAME_GPU_PRIORITY=0 / NVMTL_GAME_LOWER_BACKGROUND=0。",
                enabled
                    ? "Enabled NullMoth Game Mode (daemon + indicator) and restored default GPU priority in nvrm610.conf."
                    : "Disabled NullMoth Game Mode (stopped daemon + indicator, restored processes, and set NVMTL_GAME_GPU_PRIORITY=0 / NVMTL_GAME_LOWER_BACKGROUND=0)."
            )
        } catch let err as SystemCommandError where err == .cancelledByUser {
            gameModeStatus = await SystemAccess.readNullMothGameModeStatus()
            showToast("已取消更改 NullMoth 游戏模式。", "Cancelled NullMoth Game Mode change.")
        } catch {
            gameModeStatus = await SystemAccess.readNullMothGameModeStatus()
            showError(error, "无法更改 NullMoth 游戏模式", "Could not change NullMoth Game Mode")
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
                    ? "已启用登录 macOS 时自动启动 NVControl。"
                    : "已关闭登录 macOS 时自动启动 NVControl。",
                launchAtLoginEnabled ? "Enabled Launch at Login." : "Disabled Launch at Login."
            )
        } catch {
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            showToast(
                "启用登录时启动前，请先将 NVControl 安装到 /Applications（\(error.localizedDescription)）。",
                "Install NVControl to /Applications before enabling Launch at Login (\(error.localizedDescription)).",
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
                "已将 NVControl 安装到 /Applications/NVControl.app！", "Installed NVControl to /Applications/NVControl.app!"
            )
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast("已取消安装到 /Applications。", "Cancelled installing to /Applications.")
        } catch {
            showError(error, "无法将 NVControl 安装到 /Applications", "Could not install NVControl to /Applications")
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
        showToast("已放弃未保存的更改。", "Discarded unsaved edits.")
    }

    func applyPreset(_ preset: PerformancePreset) {
        let zhName = L10n(lang: .zh).presetName(preset)
        let enName = L10n(lang: .en).presetName(preset)
        if preset.id != "safe-stock", matchesPreset(preset) {
            // Clicking an already-active preset toggles it OFF cleanly back to default overrides.
            for id in preset.values.keys {
                draftValues.updateValue(nil, forKey: id)
            }
            rebuildPlanCache()
            showToast(
                "已关闭配置“\(zhName)”（恢复默认）。点击“应用”保存。",
                "Turned off preset \"\(enName)\" (reverted to defaults). Click Apply to save."
            )
            return
        }

        for (id, val) in preset.values {
            draftValues.updateValue(val, forKey: id)
        }
        rebuildPlanCache()
        showToast(
            "已选择配置“\(zhName)”。点击“应用”保存。", "Staged preset \"\(enName)\". Click Apply to save."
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
                    "已保存！请重启 macOS 以启用新的 boot-args。", "Saved! Reboot macOS to activate updated boot-args."
                )
            } else if plan.needsRelogin {
                showToast(
                    "已保存！请重新打开应用（WindowServer 相关项需重新登录）。", "Saved! Relaunch apps (or log out for WindowServer)."
                )
            } else {
                showToast(
                    "已保存！重新打开应用即可使用新配置。", "Saved! Relaunch apps to use updated settings."
                )
            }
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast("已取消授权 — 未写入任何更改。", "Authorization cancelled — no changes written.")
        } catch {
            showError(error, "无法保存配置", "Could not save the configuration")
        }
    }

    func clearShaderCaches() async {
        isApplying = true
        defer { isApplying = false }
        do {
            try await SystemAccess.clearShaderCaches()
            shaderCacheBytes = await Task.detached(priority: .utility) { SystemAccess.computeShaderCacheBytes() }.value
            showToast("已清理着色器缓存。", "Cleared shader caches.")
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast("已取消清理着色器缓存。", "Cancelled clearing shader cache.")
        } catch {
            showError(error, "无法清理着色器缓存", "Could not clear the shader caches")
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
                "已恢复备份“\(entry.name)”。如回滚了 Kext，请重启。", "Restored backup \"\(entry.name)\". Reboot if kext was rolled back."
            )
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast("已取消回滚。", "Rollback cancelled.")
        } catch {
            showError(error, "无法恢复备份", "Could not restore the backup")
        }
    }

    func exportProfile() {
        do {
            let data = try ConfigEngine.exportProfileJSON(values: draftValues, gpuName: gpuInfo.name)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "nvcontrol-profile.json"
            panel.title = l10n.t("导出 NVControl 配置方案", "Export NVControl Profile")
            panel.prompt = l10n.t("导出", "Export")
            if panel.runModal() == .OK, let url = panel.url {
                try data.write(to: url, options: .atomic)
                showToast(
                    "已将配置方案导出到 \(url.lastPathComponent)。", "Exported profile to \(url.lastPathComponent)."
                )
            }
        } catch {
            showError(error, "无法导出配置方案", "Could not export the profile")
        }
    }

    func importProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = l10n.t("导入 NVControl 配置方案（.json）", "Import NVControl Profile (.json)")
        panel.prompt = l10n.t("导入", "Import")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let imported = try ConfigEngine.importProfileJSON(data)
            draftValues = imported
            rebuildPlanCache()
            showToast(
                "已载入 \(url.lastPathComponent) 的配置。请检查底部栏并点击“应用”保存。",
                "Staged profile from \(url.lastPathComponent). Review and click Apply to save."
            )
        } catch {
            showError(error, "无法导入配置方案", "Could not import the profile")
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
        panel.title = l10n.t("导出脱敏诊断报告", "Export Sanitized Diagnostics Report")
        panel.prompt = l10n.t("导出", "Export")
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try report.write(to: url, atomically: true, encoding: .utf8)
                showToast(
                    "已将脱敏诊断报告导出到 \(url.lastPathComponent)。", "Exported sanitized report to \(url.lastPathComponent)."
                )
            } catch {
                showError(error, "无法导出诊断报告", "Could not export the diagnostics report")
            }
        }
    }

    func pickExecutableNameFromAppBundle() -> String? {
        let panel = NSOpenPanel()
        panel.title = l10n.t("选择应用（.app）", "Choose an Application (.app)")
        panel.prompt = l10n.t("选择", "Choose")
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
            showError(error, "无法打开 GPU 基准测试", "Could not open the GPU benchmark")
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

    func showToast(_ zh: String, _ en: String, isError: Bool = false) {
        bannerText = (zh, en)
        bannerIsError = isError
    }

    func dismissToast() {
        bannerText = nil
    }

    private func showError(_ error: Error, _ zh: String, _ en: String) {
        showToast(
            "\(zh)：\(L10n(lang: .zh).errorDetail(error))",
            "\(en): \(error.localizedDescription)",
            isError: true
        )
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
