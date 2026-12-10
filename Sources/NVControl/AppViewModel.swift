import AppKit
import Foundation
import NVControlCore
import Observation
import UniformTypeIdentifiers

enum SidebarTab: String, CaseIterable, Identifiable {
    case dashboard = "Overview"
    case display = "Display"
    case performance = "3D & Performance"
    case programs = "Program Settings"
    case system = "System & Health"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .display: return "display"
        case .performance: return "cpu.fill"
        case .programs: return "square.grid.2x2.fill"
        case .system: return "wrench.and.screwdriver.fill"
        }
    }
}

@MainActor
@Observable
final class AppViewModel {
    var selectedTab: SidebarTab = .dashboard
    var showMenuBarTemp: Bool = true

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
    var history: [TelemetrySample] = []

    // Config state
    var rawConfText: String = ""
    var rawBootArgs: String = ""
    var savedValues: [String: String] = [:]
    var draftValues: [String: String?] = [:]

    // UI state
    var showReviewSheet: Bool = false
    var isApplying: Bool = false
    var bannerMessage: String? = nil
    var bannerIsError: Bool = false
    var lastRefresh: Date? = nil

    private var telemetryTask: Task<Void, Never>?
    private var smiTask: Task<Void, Never>?
    var onMenuBarUpdate: ((String) -> Void)?

    var presets: [PerformancePreset] {
        DriverPresets.all(for: gpuInfo.architecture)
    }

    var currentPlan: ApplyPlan? {
        try? ConfigEngine.buildPlan(
            desiredValues: draftValues,
            currentConfText: rawConfText,
            currentBootArgs: rawBootArgs
        )
    }

    var pendingChanges: [PendingChange] {
        currentPlan?.changes ?? []
    }

    var hasPendingChanges: Bool {
        !pendingChanges.isEmpty
    }

    var menuBarLabel: String {
        if !showMenuBarTemp { return "" }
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

    func start() {
        gpuInfo = SystemAccess.readGpuHardwareInfo()
        smiPath = SystemAccess.locateSmiBinary()
        refreshDisplays()
        Task {
            await reloadConfigAndSystem()
        }
        startPolling()
    }

    func stop() {
        telemetryTask?.cancel()
        smiTask?.cancel()
    }

    func startPolling() {
        telemetryTask?.cancel()
        smiTask?.cancel()

        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let k = SystemAccess.readKernelTelemetry()
                self.kernel = k
                self.lastRefresh = Date()
                self.appendHistorySample()
                self.onMenuBarUpdate?(self.menuBarLabel)
                try? await Task.sleep(for: .seconds(1.5))
            }
        }

        smiTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let snap = await SystemAccess.pollSmi(gpuIndex: 0)
                if snap.available {
                    self.smi = snap
                }
                self.onMenuBarUpdate?(self.menuBarLabel)
                try? await Task.sleep(for: .seconds(2.5))
            }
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
            return DisplayInfo(
                id: "\(idx)-\(screen.localizedName)",
                name: screen.localizedName,
                pixelWidth: pxW,
                pixelHeight: pxH,
                scaleFactor: scale,
                refreshHz: screen.maximumFramesPerSecond,
                supportsEDR: edr > 1.05,
                maxEDRHeadroom: edr
            )
        }
    }

    func reloadConfigAndSystem() async {
        rawConfText = SystemAccess.readConfText()
        rawBootArgs = await SystemAccess.readBootArgs()
        savedValues = ConfigEngine.readAllValues(confText: rawConfText, bootArgs: rawBootArgs)
        draftValues = [:]
        for desc in DriverCatalog.all {
            draftValues[desc.id] = savedValues[desc.id]
        }

        async let kexts = SystemAccess.readLoadedKexts()
        let bins = SystemAccess.readDriverBinaries()
        let bks = SystemAccess.listBackups()
        let cacheSize = SystemAccess.computeShaderCacheBytes()

        loadedKexts = await kexts
        binaries = bins
        backups = bks
        shaderCacheBytes = cacheSize
        refreshDisplays()
    }

    // MARK: - Value Accessors

    func value(for id: String) -> String? {
        if let boxed = draftValues[id] {
            return boxed
        }
        return savedValues[id]
    }

    func setValue(_ newValue: String?, for id: String) {
        draftValues[id] = newValue
    }

    func discardChanges() {
        for desc in DriverCatalog.all {
            draftValues[desc.id] = savedValues[desc.id]
        }
        showToast("Discarded unsaved edits.", isError: false)
    }

    func applyPreset(_ preset: PerformancePreset) {
        for (id, val) in preset.values {
            draftValues[id] = val
        }
        showToast("Staged preset \"\(preset.name)\". Click Apply Changes to save.", isError: false)
    }

    func matchesPreset(_ preset: PerformancePreset) -> Bool {
        for (id, expected) in preset.values {
            let current = value(for: id)
            if current != expected {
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
                showToast("Saved! Reboot macOS to activate updated boot-args.", isError: false)
            } else if plan.needsRelogin {
                showToast("Saved! Relaunch apps (or log out for WindowServer).", isError: false)
            } else {
                showToast("Saved! Relaunch apps to use updated settings.", isError: false)
            }
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast("Authorization cancelled — no changes written.", isError: false)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func clearShaderCaches() async {
        isApplying = true
        defer { isApplying = false }
        do {
            try await SystemAccess.clearShaderCaches()
            shaderCacheBytes = SystemAccess.computeShaderCacheBytes()
            showToast("Cleared shader caches.", isError: false)
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast("Cancelled clearing shader cache.", isError: false)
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
            showToast("Restored backup \"\(entry.name)\". Reboot if kext was rolled back.", isError: false)
        } catch let err as SystemCommandError where err == .cancelledByUser {
            showToast("Rollback cancelled.", isError: false)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func exportDiagnostics() {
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
        panel.title = "Export Sanitized Diagnostics Report"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try report.write(to: url, atomically: true, encoding: .utf8)
                showToast("Exported sanitized report to \(url.lastPathComponent).", isError: false)
            } catch {
                showToast("Export failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func pickExecutableNameFromAppBundle() -> String? {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application (.app)"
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
