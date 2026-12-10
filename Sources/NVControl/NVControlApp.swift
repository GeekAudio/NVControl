import AppKit
import Darwin
import NVControlCore
import SwiftUI

private let kReopenNotificationName = Notification.Name("io.github.xnpty.NVControl.reopenMainWindow")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private let isDemoOnlyProcess = CommandLine.arguments.contains("--demo-only")
    private lazy var viewModel = AppViewModel()
    private var standaloneDemo: GPUDemoWindowController?
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var mainWindow: NSWindow?
    private var singleInstanceLockFD: Int32 = -1

    private func acquireSingleInstanceLock() -> Bool {
        let lockPath = (NSTemporaryDirectory() as NSString).appendingPathComponent("io.github.xnpty.NVControl.main.lock")
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return true }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return false
        }
        singleInstanceLockFD = fd
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)

        if let dumpIdx = CommandLine.arguments.firstIndex(of: "--dump-ui"),
           CommandLine.arguments.indices.contains(dumpIdx + 1) {
            let outDir = CommandLine.arguments[dumpIdx + 1]
            let langIdx = CommandLine.arguments.firstIndex(of: "--lang")
            let langCode = langIdx.flatMap { CommandLine.arguments.indices.contains($0 + 1) ? CommandLine.arguments[$0 + 1] : nil }
            Task { @MainActor in
                await self.runHeadlessUICapture(outputDir: outDir, language: (langCode == "vi") ? .vi : .en)
                exit(0)
            }
            return
        }

        if isDemoOnlyProcess {
            // Keep isolated benchmark child strictly as an accessory process so it NEVER creates
            // a duplicate Dock icon or leaves a ghost tile in macOS Dock Recent Apps on close.
            NSApp.setActivationPolicy(.accessory)
            let mode: GPUDemoMode
            if CommandLine.arguments.contains("--demo-rt") {
                mode = .rtNative
            } else if CommandLine.arguments.contains("--demo-rtdlss") {
                mode = .rtDlss
            } else {
                mode = .dlssSplit
            }
            let langIdx = CommandLine.arguments.firstIndex(of: "--lang")
            let langCode = langIdx.flatMap { CommandLine.arguments.indices.contains($0 + 1) ? CommandLine.arguments[$0 + 1] : nil }
            let isVI = (langCode ?? "vi") != "en"
            let controller = GPUDemoWindowController()
            standaloneDemo = controller

            if let dumpIdx = CommandLine.arguments.firstIndex(of: "--dump-frames"),
               CommandLine.arguments.indices.contains(dumpIdx + 1) {
                let outDir = CommandLine.arguments[dumpIdx + 1]
                let ok = controller.renderHeadlessDumps(mode: mode, outputDir: outDir)
                exit(ok ? 0 : 1)
            }

            controller.present(mode: mode, isVietnamese: isVI)
            return
        }

        // Prevent duplicate main NVControl instances (and duplicate Dock icons):
        // if another main instance already owns the lock, ask it to reveal its window and exit cleanly.
        if !acquireSingleInstanceLock() {
            DistributedNotificationCenter.default().postNotificationName(
                kReopenNotificationName,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            exit(0)
        }

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleDistributedReopen(_:)),
            name: kReopenNotificationName,
            object: nil
        )

        setupMenuBar()
        viewModel.onMenuBarUpdate = { [weak self] text in
            self?.updateStatusTitle(text)
        }
        viewModel.start()
        openMainWindow()
        if CommandLine.arguments.contains("--demo-rt") {
            viewModel.openGPUDemo(mode: .rtNative)
        } else if CommandLine.arguments.contains("--demo-dlss") {
            viewModel.openGPUDemo(mode: .dlssSplit)
        }
    }

    @objc private func handleDistributedReopen(_ notification: Notification) {
        openMainWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        isDemoOnlyProcess
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let dumpIdx = CommandLine.arguments.firstIndex(of: "--dump-ui"),
           CommandLine.arguments.indices.contains(dumpIdx + 1) {
            let outDir = CommandLine.arguments[dumpIdx + 1]
            let langIdx = CommandLine.arguments.firstIndex(of: "--lang")
            let langCode = langIdx.flatMap { CommandLine.arguments.indices.contains($0 + 1) ? CommandLine.arguments[$0 + 1] : nil }
            Task { @MainActor in
                await self.runHeadlessUICapture(outputDir: outDir, language: (langCode == "vi") ? .vi : .en)
                exit(0)
            }
            return
        }

        if isDemoOnlyProcess {
            standaloneDemo?.closeDemo()
        } else {
            DistributedNotificationCenter.default().removeObserver(self)
            viewModel.shutdown()
            if singleInstanceLockFD >= 0 {
                flock(singleInstanceLockFD, LOCK_UN)
                close(singleInstanceLockFD)
                singleInstanceLockFD = -1
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !isDemoOnlyProcess, !flag {
            openMainWindow()
        }
        return true
    }

    // MARK: - Adaptive Polling & Dock Lifecycle Hooks

    func windowWillClose(_ notification: Notification) {
        viewModel.isMainWindowVisible = false
        // Tuck cleanly into the Menu Bar when the window closes so macOS never leaves
        // a second / Recent-Apps NVControl icon lingering in the Dock.
        if !isDemoOnlyProcess {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func windowDidMiniaturize(_ notification: Notification) {
        viewModel.isMainWindowVisible = false
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        viewModel.isMainWindowVisible = true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        viewModel.isMainWindowVisible = true
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window = mainWindow else { return }
        viewModel.isMainWindowVisible = window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
    }

    func popoverWillShow(_ notification: Notification) {
        viewModel.isPopoverVisible = true
    }

    func popoverDidClose(_ notification: Notification) {
        viewModel.isPopoverVisible = false
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "cpu", accessibilityDescription: "NVControl")
            img?.isTemplate = true
            button.image = img
            button.imagePosition = .imageLeading
            button.title = " GPU"
            button.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
        statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        pop.delegate = self
        pop.appearance = NSAppearance(named: .darkAqua)
        pop.contentSize = NSSize(width: 336, height: 420)
        pop.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(
                viewModel: viewModel,
                onOpenMain: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.openMainWindow()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
        popover = pop
    }

    private func updateStatusTitle(_ text: String) {
        guard let button = statusItem?.button else { return }
        button.title = text.isEmpty ? "" : " \(text)"
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func openMainWindow() {
        NSApp.setActivationPolicy(.regular)
        if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
            viewModel.isMainWindowVisible = true
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let content = MainWindowView(viewModel: viewModel)
        let hosting = NSHostingController(rootView: content)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "NVControl"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(red: 0.067, green: 0.075, blue: 0.086, alpha: 1.0)
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 960, height: 620)
        window.delegate = self
        window.center()
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        viewModel.isMainWindowVisible = true
        NSApp.activate(ignoringOtherApps: true)
        mainWindow = window
    }

    private func runHeadlessUICapture(outputDir: String, language: AppLanguage) async {
        NSApp.setActivationPolicy(.regular)
        if let icnsPath = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
           let iconImg = NSImage(contentsOfFile: icnsPath) {
            NSApp.applicationIconImage = iconImg
        }
        try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

        viewModel.language = language
        viewModel.updateBannerDismissed = true
        viewModel.start()
        await viewModel.reloadConfigAndSystem()

        let snap = await SystemAccess.pollSmi(smiPath: viewModel.smiPath, gpuIndex: 0)
        if snap.available {
            viewModel.smi = snap
        }
        let k = SystemAccess.readKernelTelemetry()
        viewModel.kernel = k
        fputs("[NVControl-DumpUI] gpu='\(viewModel.gpuInfo.name)' vram=\(viewModel.gpuInfo.recommendedVramMB) bar1=\(viewModel.gpuInfo.bar1SizeMB ?? -1) temp=\(viewModel.smi.temperatureC ?? -1)\n", stderr)

        // Seed a realistic 24-sample telemetry curve around current hardware readings so the live chart is populated cleanly.
        let baseTemp = viewModel.smi.temperatureC ?? 48.0
        let basePower = viewModel.smi.powerW ?? 14.0
        let baseUtil = Double(viewModel.smi.gpuUtilPct ?? 12)
        let baseWired = max(k.wiredMiB, 900.0)
        var seeded: [TelemetrySample] = []
        let now = Date()
        for i in 0..<24 {
            let wave = sin(Double(i) * 0.45)
            let wave2 = cos(Double(i) * 0.35)
            seeded.append(
                TelemetrySample(
                    timestamp: now.addingTimeInterval(Double(i - 24) * 2.0),
                    tempC: max(25.0, min(92.0, baseTemp + wave * 1.4)),
                    powerW: max(5.0, basePower + wave2 * 2.6 + (i % 5 == 0 ? 4.0 : 0.0)),
                    gpuUtilPct: max(0.0, min(100.0, baseUtil + wave * 6.0 + (i % 4 == 0 ? 5.0 : 0.0))),
                    wiredMiB: max(128.0, baseWired + wave2 * 18.0)
                )
            )
        }
        viewModel.history = seeded

        let targetSize = NSSize(width: 1120, height: 840)
        let content = MainWindowView(viewModel: viewModel)
        let hosting = NSHostingController(rootView: content)
        hosting.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: targetSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "NVControl"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(red: 0.067, green: 0.075, blue: 0.086, alpha: 1.0)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentViewController = hosting
        window.minSize = targetSize
        window.setContentSize(targetSize)
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        viewModel.isMainWindowVisible = true
        mainWindow = window

        func captureView(_ target: NSView, to path: String) async {
            if let win = target.window {
                win.layoutIfNeeded()
                win.displayIfNeeded()
            }
            target.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(450))
            target.layoutSubtreeIfNeeded()
            target.window?.displayIfNeeded()
            let bounds = target.bounds
            guard bounds.width > 0, bounds.height > 0,
                  let rep = target.bitmapImageRepForCachingDisplay(in: bounds) else { return }
            target.cacheDisplay(in: bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: path))
                fputs("[NVControl-DumpUI] saved \(path) (\(Int(bounds.width))x\(Int(bounds.height)))\n", stderr)
            }
        }

        let mainCaptureView = window.contentView?.superview ?? window.contentView!
        let tabs: [(SidebarTab, String)] = [
            (.dashboard, "overview.png"),
            (.performance, "performance.png"),
            (.display, "display.png")
        ]
        for (tab, filename) in tabs {
            viewModel.selectedTab = tab
            await captureView(mainCaptureView, to: (outputDir as NSString).appendingPathComponent(filename))
        }

        // Capture compact Menu Bar HUD popover view
        let popSize = NSSize(width: 336, height: 420)
        let popHosting = NSHostingController(
            rootView: MenuBarPopoverView(viewModel: viewModel, onOpenMain: {}, onQuit: {})
        )
        popHosting.sizingOptions = []
        let popWin = NSWindow(
            contentRect: NSRect(origin: .zero, size: popSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        popWin.backgroundColor = NSColor(red: 0.067, green: 0.075, blue: 0.086, alpha: 1.0)
        popWin.isOpaque = true
        popWin.appearance = NSAppearance(named: .darkAqua)
        popWin.contentViewController = popHosting
        popWin.setContentSize(popSize)
        popWin.contentView?.wantsLayer = true
        popWin.contentView?.layer?.cornerRadius = 12
        popWin.contentView?.layer?.masksToBounds = true
        popWin.isReleasedWhenClosed = false
        popWin.center()
        popWin.makeKeyAndOrderFront(nil)
        if let popView = popWin.contentView {
            await captureView(popView, to: (outputDir as NSString).appendingPathComponent("menubar.png"))
        }

        popWin.close()
        window.close()
        viewModel.shutdown()
    }
}

@main
enum NVControlEntry {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
