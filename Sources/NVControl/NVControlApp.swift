import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private let isDemoOnlyProcess = CommandLine.arguments.contains("--demo-only")
    private lazy var viewModel = AppViewModel()
    private var standaloneDemo: GPUDemoWindowController?
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)

        if isDemoOnlyProcess {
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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        isDemoOnlyProcess
    }

    func applicationWillTerminate(_ notification: Notification) {
        if isDemoOnlyProcess {
            standaloneDemo?.closeDemo()
        } else {
            viewModel.shutdown()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !isDemoOnlyProcess, !flag {
            openMainWindow()
        }
        return true
    }

    // MARK: - Adaptive Polling Lifecycle Hooks

    func windowWillClose(_ notification: Notification) {
        viewModel.isMainWindowVisible = false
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
        if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
            viewModel.isMainWindowVisible = true
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let content = MainWindowView(viewModel: viewModel)
        let hosting = NSHostingController(rootView: content)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 730),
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
        window.minSize = NSSize(width: 900, height: 600)
        window.delegate = self
        window.center()
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        viewModel.isMainWindowVisible = true
        NSApp.activate(ignoringOtherApps: true)
        mainWindow = window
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
