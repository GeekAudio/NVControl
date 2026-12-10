import AppKit
import Metal
import MetalFX
import QuartzCore
import simd

private struct SceneBVHRig {
    let instanceCount: Int
    let instanceBlasIndices: [Int]
    let instanceTriOffsets: [UInt32]
    let totalTriangles: Int
    let blasList: [MTLAccelerationStructure]
    let tlasList: [MTLAccelerationStructure]
    let tlasScratches: [MTLBuffer]
    let tlasArgBufs: [MTLBuffer]
    let triNormalsBuf: MTLBuffer
    let instBuffers: [MTLBuffer]
    let metaBuffers: [MTLBuffer]
}

private final class InteractiveMetalView: NSView {
    let metalLayer = CAMetalLayer()
    var onDragDelta: ((Float, Float, Float) -> Void)?
    var onScrollZoom: ((Float) -> Void)?
    var onDoubleClick: (() -> Void)?
    private var lastDragPt: NSPoint = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = metalLayer
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        lastDragPt = pt
        if event.clickCount == 2 {
            onDoubleClick?()
        } else {
            let normX = Float(pt.x / max(1.0, bounds.width))
            onDragDelta?(0, 0, min(max(normX, 0.02), 0.98))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let dx = Float(pt.x - lastDragPt.x)
        let dy = Float(pt.y - lastDragPt.y)
        lastDragPt = pt
        let normX = Float(pt.x / max(1.0, bounds.width))
        onDragDelta?(dx, dy, min(max(normX, 0.02), 0.98))
    }

    override func scrollWheel(with event: NSEvent) {
        onScrollZoom?(Float(event.scrollingDeltaY))
    }
}

private final class TelemetryOverlayView: NSView {
    private var samples: [Float] = []
    private var fpsText: String = "—"
    private var detailText: String = ""
    private var subText: String = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor(red: 0.055, green: 0.063, blue: 0.075, alpha: 0.80).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(white: 1.0, alpha: 0.11).cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(fps: Double, frameMs: Double, mrays: Double, backend: String, detail: String) {
        fpsText = String(format: "%.0f FPS", fps)
        detailText = String(format: "%.1f ms  ·  %.1f MRays/s", frameMs, mrays)
        subText = "\(backend)  ·  \(detail)"
        samples.append(Float(frameMs))
        if samples.count > 64 {
            samples.removeFirst(samples.count - 64)
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let fpsAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 20, weight: .bold),
            .foregroundColor: NSColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 1.0)
        ]
        (fpsText as NSString).draw(at: NSPoint(x: 12, y: bounds.height - 29), withAttributes: fpsAttrs)

        let detAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor(white: 0.90, alpha: 1.0)
        ]
        (detailText as NSString).draw(at: NSPoint(x: 108, y: bounds.height - 24), withAttributes: detAttrs)

        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor(white: 0.62, alpha: 1.0)
        ]
        (subText as NSString).draw(at: NSPoint(x: 12, y: bounds.height - 46), withAttributes: subAttrs)

        // Frame-time sparkline graph
        let graphRect = CGRect(x: 12, y: 10, width: bounds.width - 24, height: 28)
        ctx.setFillColor(NSColor(white: 1.0, alpha: 0.04).cgColor)
        ctx.fill(graphRect)

        guard samples.count >= 2 else { return }
        let maxMs = max(33.3, samples.max() ?? 33.3)
        let path = CGMutablePath()
        let fill = CGMutablePath()

        for (i, ms) in samples.enumerated() {
            let x = graphRect.minX + graphRect.width * CGFloat(i) / CGFloat(max(samples.count - 1, 1))
            let norm = CGFloat(min(max(ms / maxMs, 0.04), 1.0))
            let y = graphRect.minY + norm * (graphRect.height - 3)
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
                fill.move(to: CGPoint(x: x, y: graphRect.minY))
                fill.addLine(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
                fill.addLine(to: CGPoint(x: x, y: y))
            }
        }
        fill.addLine(to: CGPoint(x: graphRect.maxX, y: graphRect.minY))
        fill.closeSubpath()

        ctx.setFillColor(NSColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 0.22).cgColor)
        ctx.addPath(fill)
        ctx.fillPath()

        ctx.setStrokeColor(NSColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 0.92).cgColor)
        ctx.setLineWidth(1.5)
        ctx.addPath(path)
        ctx.strokePath()
    }
}

@MainActor
final class GPUDemoWindowController: NSObject, NSWindowDelegate {
    private static let lowW = 640
    private static let lowH = 360
    private static let outW = 1440
    private static let outH = 810
    private static let bloomW = 360
    private static let bloomH = 202
    private static let maxInFlight = 3
    private static let atriumInstanceCount = 8
    private static let benchmarkDurationSec: Double = 15.0

    private var window: NSWindow?
    private var metalView: InteractiveMetalView?
    private var hudOverlay: TelemetryOverlayView?
    private var scoreOverlay: NSView?
    private var scoreTitleLabel: NSTextField?
    private var scoreNumberLabel: NSTextField?
    private var scoreStatsLabel: NSTextField?
    private var scoreDismissBtn: NSButton?
    private var scoreCompareBtn: NSButton?

    private var statusLabel: NSTextField?
    private var hintLabel: NSTextField?
    private var sceneSegment: NSSegmentedControl?
    private var modeSegment: NSSegmentedControl?
    private var rtToggleButton: NSButton?
    private var benchButton: NSButton?
    private var timer: Timer?

    private var isVietnamese: Bool = true
    private var activeScene: GPUDemoScene = .neoKyoto
    private var mode: GPUDemoMode = .dlssSplit
    private var rtEffectsEnabled: Bool = true
    private var manualSplit: Bool = false
    private var manualSplitX: Float = 0.5
    private var forceScalerReset: Bool = true

    // Free orbit camera overrides (active when user drags in fullscreen modes)
    private var userOrbitActive: Bool = false
    private var userYaw: Float = 0.0
    private var userPitch: Float = 0.22
    private var userDistance: Float = 5.4

    // Benchmark run state
    private var benchmarkActive: Bool = false
    private var benchmarkStartTime: Double = 0
    private var benchmarkFrameTimesMs: [Double] = []
    private var benchmarkPeakMrays: Double = 0
    private var lastFrameTimestamp: Double = 0

    // Metal / Ray Tracing / Bloom / DLSS state
    private var device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var neoKyotoPSO: MTLComputePipelineState?
    private var atriumPSO: MTLComputePipelineState?
    private var fallbackPSO: MTLComputePipelineState?
    private var bloomDownPSO: MTLComputePipelineState?
    private var bloomBlurHPSO: MTLComputePipelineState?
    private var bloomBlurVPSO: MTLComputePipelineState?
    private var blitPSO: MTLRenderPipelineState?
    private var scaler: MTLFXTemporalScaler?
    private var scalerClassName: String = "Unavailable"

    private var neoKyotoRig: SceneBVHRig?
    private var atriumRig: SceneBVHRig?

    private var lowColorTex: MTLTexture?
    private var lowDepthTex: MTLTexture?
    private var lowMotionTex: MTLTexture?
    private var dlssOutTex: MTLTexture?
    private var nativeColorTex: MTLTexture?
    private var nativeDepthTex: MTLTexture?
    private var nativeMotionTex: MTLTexture?
    private var bloomTexA: MTLTexture?
    private var bloomTexB: MTLTexture?

    private let frameSemaphore = DispatchSemaphore(value: maxInFlight)
    private var ringIndex: Int = 0
    private var frameIndex: UInt32 = 0
    private var startTime: Double = 0
    private var prevTime: Double = 0
    private var prevModels: [simd_float4x4] = []
    private var prevCamera: CameraBasis = CameraBasis.lookAt(eye: SIMD3(0, 1.8, -3.5), target: SIMD3(0.5, 1.5, 10.0))
    private var fpsAccumStart: Double = 0
    private var fpsFrames: Int = 0
    private var raysAccum: Double = 0
    private var lastErrorMessage: String?

    private var currentRig: SceneBVHRig? {
        activeScene == .neoKyoto ? neoKyotoRig : atriumRig
    }

    private var currentRTPSO: MTLComputePipelineState? {
        activeScene == .neoKyoto ? neoKyotoPSO : atriumPSO
    }

    private var usingBVHRayTracing: Bool {
        currentRig != nil && currentRTPSO != nil
    }

    private var totalTriangles: Int {
        currentRig?.totalTriangles ?? 0
    }

    func present(mode initialMode: GPUDemoMode, scene initialScene: GPUDemoScene = .neoKyoto, isVietnamese: Bool) {
        self.isVietnamese = isVietnamese
        self.activeScene = initialScene
        self.mode = initialMode
        self.rtEffectsEnabled = true
        self.manualSplit = false
        self.userOrbitActive = false
        self.benchmarkActive = false
        self.forceScalerReset = true

        if let existing = window {
            scoreOverlay?.isHidden = true
            sceneSegment?.selectedSegment = initialScene.rawValue
            modeSegment?.selectedSegment = initialMode.rawValue
            rtToggleButton?.state = .on
            resetTemporalStateForActiveScene()
            updateLocalizedChrome()
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        guard setupMetalPipeline() else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = isVietnamese ? "Không thể khởi tạo GPU Benchmark" : "Unable to Initialize GPU Benchmark"
            alert.informativeText = lastErrorMessage ?? (isVietnamese ? "Không tìm thấy thiết bị Metal tương thích." : "No compatible Metal device was found.")
            alert.runModal()
            return
        }

        buildWindow()
        startRenderLoop()
    }

    func closeDemo() {
        if let win = window {
            win.close()
        } else {
            teardown()
        }
    }

    func updateLanguage(isVietnamese: Bool) {
        self.isVietnamese = isVietnamese
        updateLocalizedChrome()
    }

    // MARK: - Window & Pro Benchmark Chrome

    private func buildWindow() {
        let frame = NSRect(x: 0, y: 0, width: 1340, height: 822)
        let win = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.delegate = self
        win.isReleasedWhenClosed = false
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(red: 0.055, green: 0.063, blue: 0.075, alpha: 1.0)
        win.minSize = NSSize(width: 1140, height: 680)
        win.center()

        guard let root = win.contentView else { return }
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(red: 0.055, green: 0.063, blue: 0.075, alpha: 1.0).cgColor

        let barHeight: CGFloat = 76
        let topBar = NSView(frame: NSRect(x: 0, y: frame.height - barHeight, width: frame.width, height: barHeight))
        topBar.autoresizingMask = [.width, .minYMargin]
        topBar.wantsLayer = true
        topBar.layer?.backgroundColor = NSColor(red: 0.090, green: 0.098, blue: 0.114, alpha: 1.0).cgColor

        let hairline = NSView(frame: NSRect(x: 0, y: 0, width: frame.width, height: 1))
        hairline.autoresizingMask = [.width]
        hairline.wantsLayer = true
        hairline.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        topBar.addSubview(hairline)

        let status = NSTextField(labelWithString: "")
        status.frame = NSRect(x: 16, y: 44, width: 520, height: 20)
        status.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        status.textColor = NSColor(white: 0.94, alpha: 1.0)
        status.autoresizingMask = [.width]
        topBar.addSubview(status)
        statusLabel = status

        let hint = NSTextField(labelWithString: "")
        hint.frame = NSRect(x: 16, y: 14, width: 560, height: 18)
        hint.font = .systemFont(ofSize: 11, weight: .regular)
        hint.textColor = NSColor(white: 0.60, alpha: 1.0)
        hint.autoresizingMask = [.width]
        topBar.addSubview(hint)
        hintLabel = hint

        // Row 1 (right-aligned): Scene Switcher + Benchmark 15s
        let sceneSeg = NSSegmentedControl(
            labels: ["Neo-Kyoto RTX", "Port Atrium RTX"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(sceneSegmentChanged(_:))
        )
        sceneSeg.frame = NSRect(x: frame.width - 420, y: 42, width: 244, height: 26)
        sceneSeg.autoresizingMask = [.minXMargin]
        sceneSeg.selectedSegment = activeScene.rawValue
        topBar.addSubview(sceneSeg)
        sceneSegment = sceneSeg

        let benchBtn = NSButton(title: "", target: self, action: #selector(toggleBenchmarkRun(_:)))
        benchBtn.bezelStyle = .rounded
        benchBtn.frame = NSRect(x: frame.width - 168, y: 41, width: 152, height: 28)
        benchBtn.autoresizingMask = [.minXMargin]
        benchBtn.font = .systemFont(ofSize: 11.5, weight: .semibold)
        benchBtn.contentTintColor = NSColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 1.0)
        topBar.addSubview(benchBtn)
        benchButton = benchBtn

        // Row 2 (right-aligned): RT Toggle + View Mode Segment
        let rtBtn = NSButton(checkboxWithTitle: "", target: self, action: #selector(rtToggleChanged(_:)))
        rtBtn.state = rtEffectsEnabled ? .on : .off
        rtBtn.frame = NSRect(x: frame.width - 548, y: 11, width: 146, height: 22)
        rtBtn.autoresizingMask = [.minXMargin]
        rtBtn.font = .systemFont(ofSize: 11.5, weight: .medium)
        topBar.addSubview(rtBtn)
        rtToggleButton = rtBtn

        let seg = NSSegmentedControl(
            labels: ["", "", "", ""],
            trackingMode: .selectOne,
            target: self,
            action: #selector(modeSegmentChanged(_:))
        )
        seg.frame = NSRect(x: frame.width - 394, y: 9, width: 378, height: 26)
        seg.autoresizingMask = [.minXMargin]
        seg.selectedSegment = mode.rawValue
        topBar.addSubview(seg)
        modeSegment = seg

        root.addSubview(topBar)

        let view = InteractiveMetalView(frame: NSRect(x: 0, y: 0, width: frame.width, height: frame.height - barHeight))
        view.autoresizingMask = [.width, .height]
        view.metalLayer.device = device
        view.metalLayer.pixelFormat = .bgra8Unorm
        view.metalLayer.framebufferOnly = true
        view.metalLayer.displaySyncEnabled = true
        view.metalLayer.drawableSize = CGSize(width: Self.outW, height: Self.outH)
        view.onDragDelta = { [weak self] dx, dy, normX in
            guard let self else { return }
            if self.mode == .dlssSplit {
                self.manualSplit = true
                self.manualSplitX = normX
            } else if !self.benchmarkActive {
                self.userOrbitActive = true
                self.userYaw -= dx * 0.0085
                self.userPitch = min(max(self.userPitch + dy * 0.0065, -0.05), 0.72)
            }
        }
        view.onScrollZoom = { [weak self] deltaY in
            guard let self, !self.benchmarkActive, self.mode != .dlssSplit else { return }
            self.userOrbitActive = true
            self.userDistance = min(max(self.userDistance - deltaY * 0.06, 2.8), 8.2)
        }
        view.onDoubleClick = { [weak self] in
            guard let self else { return }
            if self.mode == .dlssSplit {
                self.manualSplit = false
            } else {
                self.userOrbitActive = false
            }
        }
        root.addSubview(view)
        metalView = view

        // Bottom-left glassmorphic telemetry HUD overlay
        let hud = TelemetryOverlayView(frame: NSRect(x: 16, y: 16, width: 316, height: 84))
        hud.autoresizingMask = [.maxXMargin, .maxYMargin]
        root.addSubview(hud)
        hudOverlay = hud

        // Centered Benchmark Score Card overlay (hidden until a 15s benchmark completes)
        buildScoreOverlay(in: root)

        window = win
        updateLocalizedChrome()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildScoreOverlay(in root: NSView) {
        let cardW: CGFloat = 460
        let cardH: CGFloat = 250
        let card = NSView(frame: NSRect(
            x: (root.bounds.width - cardW) * 0.5,
            y: (root.bounds.height - 68 - cardH) * 0.5,
            width: cardW,
            height: cardH
        ))
        card.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        card.wantsLayer = true
        card.layer?.cornerRadius = 14
        card.layer?.backgroundColor = NSColor(red: 0.075, green: 0.084, blue: 0.100, alpha: 0.94).cgColor
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 0.45).cgColor
        card.isHidden = true

        let title = NSTextField(labelWithString: "")
        title.frame = NSRect(x: 24, y: cardH - 42, width: cardW - 48, height: 22)
        title.font = .systemFont(ofSize: 13.5, weight: .semibold)
        title.textColor = NSColor(white: 0.85, alpha: 1.0)
        title.alignment = .center
        card.addSubview(title)
        scoreTitleLabel = title

        let scoreNum = NSTextField(labelWithString: "")
        scoreNum.frame = NSRect(x: 24, y: cardH - 96, width: cardW - 48, height: 48)
        scoreNum.font = .monospacedDigitSystemFont(ofSize: 38, weight: .bold)
        scoreNum.textColor = NSColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 1.0)
        scoreNum.alignment = .center
        card.addSubview(scoreNum)
        scoreNumberLabel = scoreNum

        let stats = NSTextField(wrappingLabelWithString: "")
        stats.frame = NSRect(x: 24, y: 66, width: cardW - 48, height: 82)
        stats.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        stats.textColor = NSColor(white: 0.82, alpha: 1.0)
        stats.alignment = .center
        card.addSubview(stats)
        scoreStatsLabel = stats

        let compareBtn = NSButton(title: "", target: self, action: #selector(compareAlternateMode(_:)))
        compareBtn.bezelStyle = .rounded
        compareBtn.frame = NSRect(x: 34, y: 18, width: 230, height: 30)
        compareBtn.font = .systemFont(ofSize: 12, weight: .semibold)
        card.addSubview(compareBtn)
        scoreCompareBtn = compareBtn

        let closeBtn = NSButton(title: "", target: self, action: #selector(dismissScoreCard(_:)))
        closeBtn.bezelStyle = .rounded
        closeBtn.frame = NSRect(x: cardW - 166, y: 18, width: 132, height: 30)
        closeBtn.font = .systemFont(ofSize: 12, weight: .medium)
        card.addSubview(closeBtn)
        scoreDismissBtn = closeBtn

        root.addSubview(card)
        scoreOverlay = card
    }

    private func updateLocalizedChrome() {
        let sceneName = (activeScene == .neoKyoto) ? "Neo-Kyoto Rain RTX" : "Port Atrium RTX"
        window?.title = "NVControl — \(sceneName) · NVIDIA DLSS 4 & Metal BVH Ray Tracing"

        rtToggleButton?.title = (activeScene == .neoKyoto)
            ? (isVietnamese ? "Phản chiếu & Bóng RT" : "RT Reflections & Shadows")
            : (isVietnamese ? "Phản chiếu & Kính RT" : "RT Mirror & Glass")

        if benchmarkActive {
            benchButton?.title = isVietnamese ? "Dừng Benchmark" : "Stop Benchmark"
        } else {
            benchButton?.title = isVietnamese ? "Chạy Benchmark (15s)" : "Run Benchmark (15s)"
        }

        let labels: [String] = isVietnamese
            ? ["Chia đôi", "RT + DLSS 4", "RT Gốc", "Gốc 360p"]
            : ["Split", "RT + DLSS 4", "Native RT", "Raw 360p"]
        for (idx, text) in labels.enumerated() {
            modeSegment?.setLabel(text, forSegment: idx)
        }
        scoreDismissBtn?.title = isVietnamese ? "Đóng bảng điểm" : "Close"
        updateHintLine()
    }

    private func updateHintLine() {
        let sceneDesc: String
        if activeScene == .neoKyoto {
            sceneDesc = isVietnamese
                ? "Neo-Kyoto BVH (\(totalTriangles) tam giác · Ferrari 458 + Concept Hypercars + Đường ướt gương)"
                : "Neo-Kyoto BVH (\(totalTriangles) tris · Ferrari 458 + Concept Hypercars + Wet Mirror Boulevard)"
        } else {
            sceneDesc = isVietnamese
                ? "Port Atrium BVH (\(totalTriangles) tam giác · Rồng Stanford Chrome + Kính khúc xạ + Bóng mềm)"
                : "Port Atrium BVH (\(totalTriangles) tris · Stanford Dragon Chrome + Refractive Glass + Soft Shadows)"
        }
        let rtTag = usingBVHRayTracing ? sceneDesc : (isVietnamese ? "Chế độ dự phòng" : "Fallback mode")

        if benchmarkActive {
            hintLabel?.stringValue = isVietnamese
                ? "Đang chạy bài đo chuẩn 15 giây với đường bay camera cố định… · \(rtTag)"
                : "Running deterministic 15-second benchmark flythrough… · \(rtTag)"
            return
        }

        switch mode {
        case .dlssSplit:
            hintLabel?.stringValue = isVietnamese
                ? "TRÁI: NVIDIA DLSS 4 (1440×810) | PHẢI: Gốc 640×360 · Kéo chuột soi vạch, nhấp đúp tự quét · \(rtTag)"
                : "LEFT: NVIDIA DLSS 4 (1440×810) | RIGHT: Raw 640×360 · Drag divider, double-click auto-sweep · \(rtTag)"
        case .rtDlss:
            hintLabel?.stringValue = isVietnamese
                ? "Kéo chuột xoay camera tự do, cuộn để zoom, nhấp đúp bay tự động · \(rtTag)"
                : "Drag to orbit camera, scroll to zoom, double-click for cinematic flythrough · \(rtTag)"
        case .rtNative:
            hintLabel?.stringValue = isVietnamese
                ? "Ray Tracing gốc 1440×810 (5× số tia) · Kéo chuột xoay camera, bấm 'Chạy Benchmark' để chấm điểm · \(rtTag)"
                : "Native 1440×810 Ray Tracing (5× rays) · Drag to orbit, click 'Run Benchmark' to score · \(rtTag)"
        case .rawLowRes:
            hintLabel?.stringValue = isVietnamese
                ? "Đầu vào 640×360 chưa qua DLSS · Kéo chuột xoay camera tự do · \(rtTag)"
                : "Raw 640×360 input without DLSS · Drag to orbit camera · \(rtTag)"
        }
    }

    @objc private func sceneSegmentChanged(_ sender: NSSegmentedControl) {
        if let next = GPUDemoScene(rawValue: sender.selectedSegment), next != activeScene {
            if benchmarkActive {
                benchmarkActive = false
                metalView?.metalLayer.displaySyncEnabled = true
            }
            scoreOverlay?.isHidden = true
            activeScene = next
            userOrbitActive = false
            resetTemporalStateForActiveScene()
            updateLocalizedChrome()
        }
    }

    @objc private func modeSegmentChanged(_ sender: NSSegmentedControl) {
        if let next = GPUDemoMode(rawValue: sender.selectedSegment) {
            if benchmarkActive {
                benchmarkActive = false
                metalView?.metalLayer.displaySyncEnabled = true
            }
            scoreOverlay?.isHidden = true
            mode = next
            updateLocalizedChrome()
        }
    }

    @objc private func rtToggleChanged(_ sender: NSButton) {
        rtEffectsEnabled = (sender.state == .on)
    }

    @objc private func toggleBenchmarkRun(_ sender: NSButton) {
        if benchmarkActive {
            benchmarkActive = false
            metalView?.metalLayer.displaySyncEnabled = true
            updateLocalizedChrome()
            return
        }
        // Benchmark runs in fullscreen RT + DLSS 4 or Native RT (switch Split/Raw -> RT + DLSS 4)
        if mode == .dlssSplit || mode == .rawLowRes {
            mode = .rtDlss
            modeSegment?.selectedSegment = GPUDemoMode.rtDlss.rawValue
        }
        scoreOverlay?.isHidden = true
        userOrbitActive = false
        rtEffectsEnabled = true
        rtToggleButton?.state = .on
        metalView?.metalLayer.displaySyncEnabled = false
        benchmarkActive = true
        benchmarkStartTime = CACurrentMediaTime()
        benchmarkFrameTimesMs.removeAll(keepingCapacity: true)
        benchmarkPeakMrays = 0
        updateLocalizedChrome()
    }

    @objc private func dismissScoreCard(_ sender: NSButton) {
        scoreOverlay?.isHidden = true
    }

    @objc private func compareAlternateMode(_ sender: NSButton) {
        let nextMode: GPUDemoMode = (mode == .rtNative) ? .rtDlss : .rtNative
        mode = nextMode
        modeSegment?.selectedSegment = nextMode.rawValue
        scoreOverlay?.isHidden = true
        userOrbitActive = false
        rtEffectsEnabled = true
        rtToggleButton?.state = .on
        metalView?.metalLayer.displaySyncEnabled = false
        benchmarkActive = true
        benchmarkStartTime = CACurrentMediaTime()
        benchmarkFrameTimesMs.removeAll(keepingCapacity: true)
        benchmarkPeakMrays = 0
        updateLocalizedChrome()
    }

    private func finishBenchmark() {
        benchmarkActive = false
        metalView?.metalLayer.displaySyncEnabled = true
        updateLocalizedChrome()
        guard !benchmarkFrameTimesMs.isEmpty else { return }

        let sorted = benchmarkFrameTimesMs.sorted()
        let avgMs = sorted.reduce(0, +) / Double(sorted.count)
        let avgFps = avgMs > 0 ? (1000.0 / avgMs) : 0
        let p99Idx = min(sorted.count - 1, Int(Double(sorted.count) * 0.99))
        let onePercentLowFps = sorted[p99Idx] > 0 ? (1000.0 / sorted[p99Idx]) : 0
        let maxFps = (sorted.first ?? avgMs) > 0 ? (1000.0 / (sorted.first ?? avgMs)) : avgFps

        // Deterministic score weighted by resolution, FPS, and RT complexity
        let resMultiplier: Double = (mode == .rtNative) ? 1.85 : 1.0
        let score = Int((avgFps * 42.0 * resMultiplier + onePercentLowFps * 18.0 * resMultiplier).rounded())

        let modeName: String = (mode == .rtNative)
            ? (isVietnamese ? "RT Gốc 1440×810 (Native)" : "Native 1440×810 RT")
            : "RT + NVIDIA DLSS 4 (640×360 → 1440×810)"
        let sceneTitle = (activeScene == .neoKyoto) ? "NEO-KYOTO RAIN RTX" : "PORT ATRIUM RTX"

        scoreTitleLabel?.stringValue = isVietnamese
            ? "KẾT QUẢ \(sceneTitle) · \(modeName)"
            : "\(sceneTitle) SCORE · \(modeName)"
        scoreNumberLabel?.stringValue = "\(score.formatted()) pts"
        scoreStatsLabel?.stringValue = isVietnamese
            ? String(format: "FPS trung bình: %.1f FPS  ·  1%% Low: %.1f FPS  ·  Đỉnh: %.0f FPS\nĐộ trễ khung TB: %.2f ms  ·  Đỉnh dò tia: %.1f MRays/s\nGPU: %@  ·  %d tam giác BVH",
                     avgFps, onePercentLowFps, maxFps, avgMs, benchmarkPeakMrays, device?.name ?? "NVIDIA GPU", totalTriangles)
            : String(format: "Average: %.1f FPS  ·  1%% Low: %.1f FPS  ·  Peak: %.0f FPS\nAvg Frame Time: %.2f ms  ·  Peak Throughput: %.1f MRays/s\nGPU: %@  ·  %d BVH triangles",
                     avgFps, onePercentLowFps, maxFps, avgMs, benchmarkPeakMrays, device?.name ?? "NVIDIA GPU", totalTriangles)

        scoreCompareBtn?.title = (mode == .rtNative)
            ? (isVietnamese ? "Đo tiếp với RT + DLSS 4" : "Benchmark RT + DLSS 4")
            : (isVietnamese ? "Đo tiếp với RT Gốc (Native)" : "Benchmark Native RT")
        scoreOverlay?.isHidden = false
    }

    func windowWillClose(_ notification: Notification) {
        teardown()
    }

    private func teardown() {
        timer?.invalidate()
        timer = nil
        benchmarkActive = false
        if let q = queue, let syncCB = q.makeCommandBuffer() {
            syncCB.commit()
            syncCB.waitUntilCompleted()
        }
        window?.delegate = nil
        metalView = nil
        hudOverlay = nil
        scoreOverlay = nil
        scoreTitleLabel = nil
        scoreNumberLabel = nil
        scoreStatsLabel = nil
        scoreDismissBtn = nil
        scoreCompareBtn = nil
        statusLabel = nil
        hintLabel = nil
        sceneSegment = nil
        modeSegment = nil
        rtToggleButton = nil
        benchButton = nil
        window = nil
        scaler = nil
        neoKyotoRig = nil
        atriumRig = nil
        lowColorTex = nil
        lowDepthTex = nil
        lowMotionTex = nil
        dlssOutTex = nil
        nativeColorTex = nil
        nativeDepthTex = nil
        nativeMotionTex = nil
        bloomTexA = nil
        bloomTexB = nil
        neoKyotoPSO = nil
        atriumPSO = nil
        bloomDownPSO = nil
        bloomBlurHPSO = nil
        bloomBlurVPSO = nil
        fallbackPSO = nil
        blitPSO = nil
        queue = nil
        device = nil
    }

    // MARK: - Metal / BVH / MetalFX DLSS Setup

    private func pickPreferredDevice() -> MTLDevice? {
        let all = MTLCopyAllDevices()
        return all.first(where: {
            $0.name.localizedCaseInsensitiveContains("nvidia")
                || $0.name.localizedCaseInsensitiveContains("rtx")
                || $0.name.localizedCaseInsensitiveContains("gtx")
        }) ?? all.first(where: { !$0.isLowPower }) ?? MTLCreateSystemDefaultDevice()
    }

    private func setupMetalPipeline() -> Bool {
        lastErrorMessage = nil
        guard let dev = pickPreferredDevice(), let q = dev.makeCommandQueue() else {
            lastErrorMessage = isVietnamese ? "Không tìm thấy thiết bị Metal." : "No Metal device available."
            return false
        }
        self.device = dev
        self.queue = q

        do {
            let baseLib = try dev.makeLibrary(source: Self.baseShadersMSL, options: nil)
            if let fn = baseLib.makeFunction(name: "render_analytic") {
                fallbackPSO = try dev.makeComputePipelineState(function: fn)
            }
            let rpd = MTLRenderPipelineDescriptor()
            rpd.vertexFunction = baseLib.makeFunction(name: "blit_vs")
            rpd.fragmentFunction = baseLib.makeFunction(name: "blit_fs")
            rpd.colorAttachments[0].pixelFormat = .bgra8Unorm
            blitPSO = try dev.makeRenderPipelineState(descriptor: rpd)

            // 3-pass separable quarter-res HDR Bloom pipeline
            let bloomLib = try dev.makeLibrary(source: NeoKyotoSceneBuilder.bloomShadersMSL, options: nil)
            if let fDown = bloomLib.makeFunction(name: "bloom_downsample"),
               let fH = bloomLib.makeFunction(name: "bloom_blur_h"),
               let fV = bloomLib.makeFunction(name: "bloom_blur_v") {
                bloomDownPSO = try dev.makeComputePipelineState(function: fDown)
                bloomBlurHPSO = try dev.makeComputePipelineState(function: fH)
                bloomBlurVPSO = try dev.makeComputePipelineState(function: fV)
            }
        } catch {
            lastErrorMessage = "Shader error: \(error.localizedDescription)"
            return false
        }

        if dev.supportsRaytracing {
            setupRayTracingScenes(device: dev, queue: q)
        }
        fputs("[NVControl-GPUDemo] device=\(dev.name) neoKyotoRT=\(neoKyotoRig != nil && neoKyotoPSO != nil) neoTris=\(neoKyotoRig?.totalTriangles ?? 0) atriumRT=\(atriumRig != nil && atriumPSO != nil) atriumTris=\(atriumRig?.totalTriangles ?? 0)\n", stderr)

        if MTLFXTemporalScalerDescriptor.supportsDevice(dev) {
            let desc = MTLFXTemporalScalerDescriptor()
            desc.inputWidth = Self.lowW
            desc.inputHeight = Self.lowH
            desc.outputWidth = Self.outW
            desc.outputHeight = Self.outH
            desc.colorTextureFormat = .rgba16Float
            desc.depthTextureFormat = .r32Float
            desc.motionTextureFormat = .rg16Float
            desc.outputTextureFormat = .rgba16Float
            desc.isAutoExposureEnabled = true
            if let sc = desc.makeTemporalScaler(device: dev) {
                scaler = sc
                scalerClassName = NSStringFromClass(type(of: sc))
            } else {
                scalerClassName = "Unavailable"
            }
        } else {
            scalerClassName = "Unsupported"
        }
        fputs("[NVControl-GPUDemo] scaler=\(scalerClassName)\n", stderr)

        func makeTex(_ fmt: MTLPixelFormat, _ w: Int, _ h: Int, extra: MTLTextureUsage = []) -> MTLTexture? {
            let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: false)
            td.storageMode = .private
            td.usage = MTLTextureUsage([.shaderRead, .shaderWrite]).union(extra)
            return dev.makeTexture(descriptor: td)
        }

        lowColorTex = makeTex(.rgba16Float, Self.lowW, Self.lowH, extra: scaler?.colorTextureUsage ?? [])
        lowDepthTex = makeTex(.r32Float, Self.lowW, Self.lowH, extra: scaler?.depthTextureUsage ?? [])
        lowMotionTex = makeTex(.rg16Float, Self.lowW, Self.lowH, extra: scaler?.motionTextureUsage ?? [])
        dlssOutTex = makeTex(.rgba16Float, Self.outW, Self.outH, extra: scaler?.outputTextureUsage ?? [])

        nativeColorTex = makeTex(.rgba16Float, Self.outW, Self.outH)
        nativeDepthTex = makeTex(.r32Float, Self.outW, Self.outH)
        nativeMotionTex = makeTex(.rg16Float, Self.outW, Self.outH)

        bloomTexA = makeTex(.rgba16Float, Self.bloomW, Self.bloomH)
        bloomTexB = makeTex(.rgba16Float, Self.bloomW, Self.bloomH)

        if let sc = scaler {
            sc.colorTexture = lowColorTex
            sc.depthTexture = lowDepthTex
            sc.motionTexture = lowMotionTex
            sc.outputTexture = dlssOutTex
            sc.motionVectorScaleX = 1.0
            sc.motionVectorScaleY = 1.0
        }

        return lowColorTex != nil && dlssOutTex != nil && nativeColorTex != nil
    }

    private func setupRayTracingScenes(device dev: MTLDevice, queue q: MTLCommandQueue) {
        // 1) Neo-Kyoto Rain RTX (AAA Cyberpunk Rainy Night Boulevard)
        do {
            let nkLib = try dev.makeLibrary(source: NeoKyotoSceneBuilder.rtShaderMSL, options: nil)
            if let fn = nkLib.makeFunction(name: "trace_rt_neokyoto") {
                neoKyotoPSO = try dev.makeComputePipelineState(function: fn)
                let built = NeoKyotoSceneBuilder.buildMeshes()
                neoKyotoRig = buildSceneBVHRig(
                    device: dev,
                    queue: q,
                    blasMeshes: built.blasMeshes,
                    instanceBlasIndices: built.instanceBlasIndices
                )
            }
        } catch {
            fputs("[NVControl-GPUDemo] Neo-Kyoto RT shader/PSO error: \(error.localizedDescription)\n", stderr)
        }

        // 2) Port Atrium RTX (Marble Colonnade + Chrome Trefoil + Optical Glass)
        do {
            let atLib = try dev.makeLibrary(source: Self.rtShaderMSL, options: nil)
            if let fn = atLib.makeFunction(name: "trace_rt_atrium") {
                atriumPSO = try dev.makeComputePipelineState(function: fn)
                let heroSculpture = NVMeshLoader.loadBundledMesh(named: "stanford_dragon")
                    ?? Self.makeTrefoilTorusKnotMesh(uSegs: 96, vSegs: 12)
                let atriumMeshes: [RTMeshData] = [
                    Self.makeFloorMesh(halfSize: 16.0),
                    Self.makeAtriumArchitectureMesh(),
                    heroSculpture,
                    Self.makeTorusRingMesh(majorR: 1.62, minorR: 0.048, uSegs: 48, vSegs: 8),
                    Self.makeTorusRingMesh(majorR: 1.30, minorR: 0.042, uSegs: 40, vSegs: 8),
                    Self.makeIcosphereMesh(subdivisions: 2, radius: 0.44),
                    Self.makeIcosphereMesh(subdivisions: 2, radius: 0.36),
                    Self.makeIcosphereMesh(subdivisions: 1, radius: 0.16)
                ]
                atriumRig = buildSceneBVHRig(
                    device: dev,
                    queue: q,
                    blasMeshes: atriumMeshes,
                    instanceBlasIndices: Array(0..<atriumMeshes.count)
                )
            }
        } catch {
            fputs("[NVControl-GPUDemo] Atrium RT shader/PSO error: \(error.localizedDescription)\n", stderr)
        }
    }

    private func buildSceneBVHRig(
        device dev: MTLDevice,
        queue q: MTLCommandQueue,
        blasMeshes: [RTMeshData],
        instanceBlasIndices: [Int]
    ) -> SceneBVHRig? {
        var allNormals: [TriVertexNormals] = []
        var blasTriOffsets: [UInt32] = []
        var builtBlases: [MTLAccelerationStructure] = []
        var blasDescs: [MTLPrimitiveAccelerationStructureDescriptor] = []
        var blasScratches: [MTLBuffer] = []
        var retainedVertexBufs: [MTLBuffer] = []

        for mesh in blasMeshes {
            blasTriOffsets.append(UInt32(allNormals.count))
            allNormals.append(contentsOf: mesh.normals)
            let vBytes = mesh.vertices.count * MemoryLayout<SIMD3<Float>>.stride
            guard let vb = dev.makeBuffer(bytes: mesh.vertices, length: vBytes, options: .storageModeShared) else {
                return nil
            }
            retainedVertexBufs.append(vb)

            let geom = MTLAccelerationStructureTriangleGeometryDescriptor()
            geom.vertexBuffer = vb
            geom.vertexStride = MemoryLayout<SIMD3<Float>>.stride
            geom.triangleCount = mesh.vertices.count / 3

            let primDesc = MTLPrimitiveAccelerationStructureDescriptor()
            primDesc.geometryDescriptors = [geom]

            let sizes = dev.accelerationStructureSizes(descriptor: primDesc)
            guard let blas = dev.makeAccelerationStructure(size: sizes.accelerationStructureSize),
                  let scratch = dev.makeBuffer(length: max(sizes.buildScratchBufferSize, 256), options: .storageModePrivate) else {
                return nil
            }
            builtBlases.append(blas)
            blasDescs.append(primDesc)
            blasScratches.append(scratch)
        }

        let instCount = instanceBlasIndices.count
        let instTriOffsets = instanceBlasIndices.map { blasTriOffsets[$0] }
        let instTotalTris = instanceBlasIndices.reduce(0) { $0 + blasMeshes[$1].normals.count }

        guard let normBuf = dev.makeBuffer(
            bytes: allNormals,
            length: allNormals.count * MemoryLayout<TriVertexNormals>.stride,
            options: .storageModeShared
        ) else {
            return nil
        }

        guard let bcb = q.makeCommandBuffer(),
              let bce = bcb.makeAccelerationStructureCommandEncoder() else {
            return nil
        }
        for i in 0..<builtBlases.count {
            bce.build(
                accelerationStructure: builtBlases[i],
                descriptor: blasDescs[i],
                scratchBuffer: blasScratches[i],
                scratchBufferOffset: 0
            )
        }
        bce.endEncoding()
        bcb.commit()
        bcb.waitUntilCompleted()
        _ = retainedVertexBufs.count
        if bcb.error != nil { return nil }

        let instStride = MemoryLayout<MTLAccelerationStructureInstanceDescriptor>.stride
        let metaStride = MemoryLayout<InstanceMeta>.stride
        let instBufs = (0..<Self.maxInFlight).compactMap { _ in
            dev.makeBuffer(length: instStride * instCount, options: .storageModeShared)
        }
        let metaBufs = (0..<Self.maxInFlight).compactMap { _ in
            dev.makeBuffer(length: metaStride * instCount, options: .storageModeShared)
        }
        guard instBufs.count == Self.maxInFlight, metaBufs.count == Self.maxInFlight else {
            return nil
        }

        let tlasDesc = MTLInstanceAccelerationStructureDescriptor()
        tlasDesc.instancedAccelerationStructures = builtBlases
        tlasDesc.instanceCount = instCount
        tlasDesc.instanceDescriptorBuffer = instBufs[0]

        let tSizes = dev.accelerationStructureSizes(descriptor: tlasDesc)
        var builtTlas: [MTLAccelerationStructure] = []
        var builtScratches: [MTLBuffer] = []
        var builtArgs: [MTLBuffer] = []
        for _ in 0..<Self.maxInFlight {
            guard let tlasObj = dev.makeAccelerationStructure(size: tSizes.accelerationStructureSize),
                  let tScratch = dev.makeBuffer(length: max(tSizes.buildScratchBufferSize, 256), options: .storageModePrivate) else {
                return nil
            }
            var rid = tlasObj.gpuResourceID
            guard let argBuf = dev.makeBuffer(bytes: &rid, length: MemoryLayout<MTLResourceID>.size, options: .storageModeShared) else {
                return nil
            }
            builtTlas.append(tlasObj)
            builtScratches.append(tScratch)
            builtArgs.append(argBuf)
        }

        return SceneBVHRig(
            instanceCount: instCount,
            instanceBlasIndices: instanceBlasIndices,
            instanceTriOffsets: instTriOffsets,
            totalTriangles: instTotalTris,
            blasList: builtBlases,
            tlasList: builtTlas,
            tlasScratches: builtScratches,
            tlasArgBufs: builtArgs,
            triNormalsBuf: normBuf,
            instBuffers: instBufs,
            metaBuffers: metaBufs
        )
    }

    // MARK: - Animation, Cinematic Flythrough & Frame Loop

    private func resetTemporalStateForActiveScene() {
        let now = CACurrentMediaTime()
        let t = Float(max(0, now - startTime))
        if activeScene == .neoKyoto {
            prevModels = NeoKyotoSceneBuilder.computeDynamicState(t: t).models
            prevCamera = NeoKyotoSceneBuilder.computeCamera(
                t: t,
                benchmarkActive: benchmarkActive,
                benchmarkDuration: Self.benchmarkDurationSec,
                userOrbitActive: userOrbitActive,
                userYaw: userYaw,
                userPitch: userPitch,
                userDistance: userDistance,
                mode: mode
            )
        } else {
            prevModels = computeAtriumInstanceModels(t: t)
            prevCamera = computeAtriumCamera(t: t)
        }
        forceScalerReset = true
    }

    private func startRenderLoop() {
        startTime = CACurrentMediaTime()
        lastFrameTimestamp = startTime
        prevTime = 0
        fpsAccumStart = startTime
        fpsFrames = 0
        raysAccum = 0
        frameIndex = 0
        resetTemporalStateForActiveScene()

        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.renderFrame()
            }
        }
    }

    private func computeAtriumKeyLightPos(t: Float) -> SIMD3<Float> {
        let a = t * 0.42
        return SIMD3<Float>(cos(a) * 2.55, 3.25 + sin(t * 0.85) * 0.32, 0.4 + sin(a) * 2.15)
    }

    private func computeAtriumInstanceModels(t: Float) -> [simd_float4x4] {
        let center = SIMD3<Float>(0.0, 1.58, 0.4)
        let floorM = matrix_identity_float4x4
        let hallM = matrix_identity_float4x4
        let knotPos = center + SIMD3<Float>(0, sin(t * 1.15) * 0.08, 0)
        let knotM = RTMath.makeTranslation(knotPos) * RTMath.makeRotationY(t * 0.45) * RTMath.makeRotationX(0.32 + sin(t * 0.55) * 0.14)
        let outerM = RTMath.makeTranslation(center) * RTMath.makeRotationY(t * 0.34) * RTMath.makeRotationX(0.65 + sin(t * 0.48) * 0.28) * RTMath.makeRotationZ(t * 0.25)
        let innerM = RTMath.makeTranslation(center) * RTMath.makeRotationY(-t * 0.52) * RTMath.makeRotationZ(1.05 + cos(t * 0.62) * 0.22) * RTMath.makeRotationX(t * 0.38)
        let a1 = t * 0.55
        let orb1Pos = SIMD3<Float>(cos(a1) * 2.18, 1.08 + sin(t * 1.35) * 0.20, 0.4 + sin(a1) * 1.85)
        let orb1M = RTMath.makeTranslation(orb1Pos)
        let a2 = t * 0.55 + Float.pi
        let orb2Pos = SIMD3<Float>(cos(a2) * 2.05, 1.82 + cos(t * 1.1) * 0.22, 0.4 + sin(a2) * 1.72)
        let orb2M = RTMath.makeTranslation(orb2Pos)
        let lanternM = RTMath.makeTranslation(computeAtriumKeyLightPos(t: t))
        return [floorM, hallM, knotM, outerM, innerM, orb1M, orb2M, lanternM]
    }

    private func computeAtriumCamera(t: Float) -> CameraBasis {
        let target = SIMD3<Float>(0.0, 1.48, 0.4)
        if userOrbitActive && !benchmarkActive && mode != .dlssSplit {
            let x = sin(userYaw) * cos(userPitch) * userDistance
            let y = max(0.38, 1.48 + sin(userPitch) * userDistance)
            let z = 0.4 - cos(userYaw) * cos(userPitch) * userDistance
            return CameraBasis.lookAt(eye: SIMD3<Float>(x, y, z), target: target)
        }

        let u: Float = benchmarkActive ? (t / Float(Self.benchmarkDurationSec)) : (t * 0.068)
        let angle = sin(u * Float.pi * 2.0) * 0.88 + (benchmarkActive ? (u * 1.35 - 0.65) : 0.0)
        let radius: Float = 5.15 - 1.15 * sin(u * Float.pi * 2.0)
        let height: Float = 1.42 + 0.88 * sin(u * Float.pi * 1.5 - 0.5)
        let eye = SIMD3<Float>(
            sin(angle) * radius,
            max(0.55, height),
            0.4 - cos(angle) * radius
        )
        let lookOffset = SIMD3<Float>(sin(u * Float.pi * 2.0) * 0.22, -0.05 + 0.14 * cos(u * Float.pi * 2.0), 0.0)
        return CameraBasis.lookAt(eye: eye, target: target + lookOffset)
    }

    private func renderFrame() {
        autoreleasepool {
            renderFrameBody()
        }
    }

    private func renderFrameBody() {
        guard let win = window,
              win.isVisible,
              !win.isMiniaturized,
              win.occlusionState.contains(.visible),
              let view = metalView,
              let q = queue,
              let blit = blitPSO,
              let lowCol = lowColorTex,
              let lowDep = lowDepthTex,
              let lowMot = lowMotionTex,
              let dlssOut = dlssOutTex,
              let natCol = nativeColorTex,
              let natDep = nativeDepthTex,
              let natMot = nativeMotionTex else {
            return
        }

        guard frameSemaphore.wait(timeout: .now()) == .success else { return }
        guard let drawable = view.metalLayer.nextDrawable(),
              let cb = q.makeCommandBuffer() else {
            frameSemaphore.signal()
            return
        }

        let sem = frameSemaphore
        cb.addCompletedHandler { _ in
            sem.signal()
        }

        let now = CACurrentMediaTime()
        let frameDeltaMs = max(0.1, (now - lastFrameTimestamp) * 1000.0)
        lastFrameTimestamp = now

        let t: Float
        if benchmarkActive {
            let elapsedBench = now - benchmarkStartTime
            t = Float(elapsedBench)
            if elapsedBench > 0.35 {
                benchmarkFrameTimesMs.append(frameDeltaMs)
            }
            if elapsedBench >= Self.benchmarkDurationSec {
                finishBenchmark()
            }
        } else {
            t = Float(now - startTime)
        }

        let pt = Float(prevTime)
        let slot = ringIndex % Self.maxInFlight
        ringIndex += 1

        let isNativeMode = (mode == .rtNative)
        let rW = isNativeMode ? Self.outW : Self.lowW
        let rH = isNativeMode ? Self.outH : Self.lowH
        let jx: Float = isNativeMode ? 0.0 : (RTMath.halton((frameIndex % 16) + 1, base: 2) - 0.5)
        let jy: Float = isNativeMode ? 0.0 : (RTMath.halton((frameIndex % 16) + 1, base: 3) - 0.5)

        let curModels: [simd_float4x4]
        let curCam: CameraBasis
        let keyLight: SIMD3<Float>
        let carLightA: SIMD4<Float>
        let carLightB: SIMD4<Float>
        let heroCarPos: SIMD4<Float>

        if activeScene == .neoKyoto {
            let dyn = NeoKyotoSceneBuilder.computeDynamicState(t: t)
            curModels = dyn.models
            curCam = NeoKyotoSceneBuilder.computeCamera(
                t: t,
                benchmarkActive: benchmarkActive,
                benchmarkDuration: Self.benchmarkDurationSec,
                userOrbitActive: userOrbitActive,
                userYaw: userYaw,
                userPitch: userPitch,
                userDistance: userDistance,
                mode: mode
            )
            keyLight = dyn.spinnerPos
            carLightA = dyn.carLightA
            carLightB = dyn.carLightB
            heroCarPos = dyn.heroCarPos
        } else {
            curModels = computeAtriumInstanceModels(t: t)
            curCam = computeAtriumCamera(t: t)
            keyLight = computeAtriumKeyLightPos(t: t)
            carLightA = .zero
            carLightB = .zero
            heroCarPos = .zero
        }
        if prevModels.count != curModels.count {
            prevModels = curModels
        }
        let splitX: Float = manualSplit ? manualSplitX : (0.5 + 0.34 * sin(t * 0.65))

        var uniforms = SceneUniforms(
            time: t,
            prevTime: pt,
            jitter: SIMD2<Float>(jx, jy),
            renderSize: SIMD2<Float>(Float(rW), Float(rH)),
            outSize: SIMD2<Float>(Float(Self.outW), Float(Self.outH)),
            camPos: SIMD4<Float>(curCam.pos, 1.0),
            camRight: SIMD4<Float>(curCam.right, 0.0),
            camUp: SIMD4<Float>(curCam.up, 0.0),
            camForward: SIMD4<Float>(curCam.forward, 0.0),
            prevCamPos: SIMD4<Float>(prevCamera.pos, 1.0),
            prevCamRight: SIMD4<Float>(prevCamera.right, 0.0),
            prevCamUp: SIMD4<Float>(prevCamera.up, 0.0),
            prevCamForward: SIMD4<Float>(prevCamera.forward, 0.0),
            keyLightPos: SIMD4<Float>(keyLight, 1.0),
            carLightA: carLightA,
            carLightB: carLightB,
            heroCarPos: heroCarPos,
            viewMode: Int32(mode.rawValue),
            rtEffects: rtEffectsEnabled ? 1 : 0,
            splitX: splitX,
            frameIndex: frameIndex
        )

        let targetColor = isNativeMode ? natCol : lowCol
        let targetDepth = isNativeMode ? natDep : lowDep
        let targetMotion = isNativeMode ? natMot : lowMot

        if let rig = currentRig,
           let rtPipeline = currentRTPSO,
           slot < rig.tlasList.count,
           slot < rig.tlasScratches.count,
           slot < rig.tlasArgBufs.count {
            let tlasObj = rig.tlasList[slot]
            let tScratch = rig.tlasScratches[slot]
            let argBuf = rig.tlasArgBufs[slot]
            let instCount = rig.instanceCount

            let instPtr = rig.instBuffers[slot].contents().bindMemory(to: MTLAccelerationStructureInstanceDescriptor.self, capacity: instCount)
            let metaPtr = rig.metaBuffers[slot].contents().bindMemory(to: InstanceMeta.self, capacity: instCount)

            for i in 0..<instCount {
                let m = curModels[i]
                var d = MTLAccelerationStructureInstanceDescriptor()
                d.transformationMatrix = RTMath.packed4x3(from: m)
                d.options = .opaque
                d.mask = 0xff
                d.intersectionFunctionTableOffset = 0
                d.accelerationStructureIndex = UInt32(rig.instanceBlasIndices[i])
                instPtr[i] = d

                let inv = m.inverse
                metaPtr[i] = InstanceMeta(
                    curModel: m,
                    invCurModel: inv,
                    prevModel: prevModels[i],
                    normalMat: inv.transpose,
                    triOffset: rig.instanceTriOffsets[i],
                    materialId: UInt32(i)
                )
            }

            let tlasDesc = MTLInstanceAccelerationStructureDescriptor()
            tlasDesc.instancedAccelerationStructures = rig.blasList
            tlasDesc.instanceCount = instCount
            tlasDesc.instanceDescriptorBuffer = rig.instBuffers[slot]

            if let bce = cb.makeAccelerationStructureCommandEncoder() {
                bce.build(
                    accelerationStructure: tlasObj,
                    descriptor: tlasDesc,
                    scratchBuffer: tScratch,
                    scratchBufferOffset: 0
                )
                bce.endEncoding()
            }

            if let ce = cb.makeComputeCommandEncoder() {
                ce.setComputePipelineState(rtPipeline)
                for b in rig.blasList {
                    ce.useResource(b, usage: .read)
                }
                ce.useResource(tlasObj, usage: .read)
                ce.setBuffer(argBuf, offset: 0, index: 0)
                ce.setBuffer(rig.triNormalsBuf, offset: 0, index: 1)
                ce.setBuffer(rig.metaBuffers[slot], offset: 0, index: 2)
                ce.setBytes(&uniforms, length: MemoryLayout<SceneUniforms>.stride, index: 3)
                ce.setTexture(targetColor, index: 0)
                ce.setTexture(targetDepth, index: 1)
                ce.setTexture(targetMotion, index: 2)
                ce.dispatchThreads(
                    MTLSize(width: rW, height: rH, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)
                )
                ce.endEncoding()
            }
        } else if let fb = fallbackPSO, let ce = cb.makeComputeCommandEncoder() {
            ce.setComputePipelineState(fb)
            ce.setTexture(targetColor, index: 0)
            ce.setTexture(targetDepth, index: 1)
            ce.setTexture(targetMotion, index: 2)
            ce.setBytes(&uniforms, length: MemoryLayout<SceneUniforms>.stride, index: 0)
            ce.dispatchThreads(
                MTLSize(width: rW, height: rH, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)
            )
            ce.endEncoding()
        }

        if !isNativeMode, mode != .rawLowRes, let sc = scaler {
            sc.reset = (frameIndex == 0) || forceScalerReset
            forceScalerReset = false
            sc.jitterOffsetX = -jx
            sc.jitterOffsetY = -jy
            sc.encode(commandBuffer: cb)
        }

        let mainDisplayTex = isNativeMode ? natCol : dlssOut

        // 3-pass quarter-res separable HDR Bloom for silky AAA neon glow halos!
        if let bDown = bloomDownPSO,
           let bH = bloomBlurHPSO,
           let bV = bloomBlurVPSO,
           let bA = bloomTexA,
           let bB = bloomTexB,
           let ce = cb.makeComputeCommandEncoder() {
            let bloomGrid = MTLSize(width: Self.bloomW, height: Self.bloomH, depth: 1)
            let tg = MTLSize(width: 16, height: 16, depth: 1)

            ce.setComputePipelineState(bDown)
            ce.setTexture(mainDisplayTex, index: 0)
            ce.setTexture(bA, index: 1)
            ce.dispatchThreads(bloomGrid, threadsPerThreadgroup: tg)

            ce.setComputePipelineState(bH)
            ce.setTexture(bA, index: 0)
            ce.setTexture(bB, index: 1)
            ce.dispatchThreads(bloomGrid, threadsPerThreadgroup: tg)

            ce.setComputePipelineState(bV)
            ce.setTexture(bB, index: 0)
            ce.setTexture(bA, index: 1)
            ce.dispatchThreads(bloomGrid, threadsPerThreadgroup: tg)
            ce.endEncoding()
        }

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = drawable.texture
        rpd.colorAttachments[0].loadAction = .dontCare
        rpd.colorAttachments[0].storeAction = .store
        if let re = cb.makeRenderCommandEncoder(descriptor: rpd) {
            re.setRenderPipelineState(blit)
            re.setFragmentTexture(mainDisplayTex, index: 0)
            re.setFragmentTexture(lowCol, index: 1)
            re.setFragmentTexture(bloomTexA ?? mainDisplayTex, index: 2)
            re.setFragmentBytes(&uniforms, length: MemoryLayout<SceneUniforms>.stride, index: 0)
            re.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            re.endEncoding()
        }

        cb.present(drawable)
        cb.commit()

        prevModels = curModels
        prevCamera = curCam
        prevTime = Double(t)
        frameIndex &+= 1
        fpsFrames += 1
        let avgRaysPerPixel: Double = rtEffectsEnabled ? (activeScene == .neoKyoto ? 2.85 : 3.8) : 1.0
        raysAccum += Double(rW * rH) * avgRaysPerPixel

        let elapsed = now - fpsAccumStart
        if elapsed >= 0.30 {
            let fps = Double(fpsFrames) / elapsed
            let avgMs = 1000.0 / max(fps, 0.1)
            let mrays = (raysAccum / elapsed) / 1_000_000.0
            if benchmarkActive && mrays > benchmarkPeakMrays {
                benchmarkPeakMrays = mrays
            }
            let resTag: String = isNativeMode ? "1440×810 Native" : "640×360 → 1440×810 (2.25×)"
            let dlssTag: String = isNativeMode
                ? (isVietnamese ? "DLSS Tắt" : "DLSS Off")
                : scalerClassName
            let benchCountdown = benchmarkActive
                ? String(format: "  ·  BENCH %.1fs", max(0, Self.benchmarkDurationSec - (now - benchmarkStartTime)))
                : ""
            statusLabel?.stringValue = String(format: "%@  ·  BVH RT %.1f MRays/s  ·  %.0f FPS  ·  %@%@", dlssTag, mrays, fps, resTag, benchCountdown)
            hudOverlay?.update(fps: fps, frameMs: avgMs, mrays: mrays, backend: dlssTag, detail: resTag)
            fpsFrames = 0
            raysAccum = 0
            fpsAccumStart = now
        }
    }

    // MARK: - Port Atrium RTX Mesh Builders

    private static func makeFloorMesh(halfSize s: Float) -> RTMeshData {
        var m = RTMeshData()
        let up = SIMD3<Float>(0, 1, 0)
        m.addTri(SIMD3(-s, 0, -s), SIMD3(s, 0, -s), SIMD3(s, 0, s), up, up, up)
        m.addTri(SIMD3(-s, 0, -s), SIMD3(s, 0, s), SIMD3(-s, 0, s), up, up, up)
        return m
    }

    private static func makeAtriumArchitectureMesh() -> RTMeshData {
        var m = RTMeshData()
        func addCenterBox(_ center: SIMD3<Float>, _ h: SIMD3<Float>) {
            m.addBox(min: center - h, max: center + h)
        }
        func addTaperCyl(_ cxz: SIMD2<Float>, _ y0: Float, _ y1: Float, _ r0: Float, _ r1: Float, _ sides: Int, capTop: Bool) {
            for i in 0..<sides {
                let a0 = Float(i) / Float(sides) * 2.0 * Float.pi
                let a1 = Float(i + 1) / Float(sides) * 2.0 * Float.pi
                let c0 = cos(a0), s0 = sin(a0)
                let c1 = cos(a1), s1 = sin(a1)
                let n0 = SIMD3<Float>(c0, 0, s0)
                let n1 = SIMD3<Float>(c1, 0, s1)
                let b0 = SIMD3<Float>(cxz.x + c0 * r0, y0, cxz.y + s0 * r0)
                let b1 = SIMD3<Float>(cxz.x + c1 * r0, y0, cxz.y + s1 * r0)
                let t0 = SIMD3<Float>(cxz.x + c0 * r1, y1, cxz.y + s0 * r1)
                let t1 = SIMD3<Float>(cxz.x + c1 * r1, y1, cxz.y + s1 * r1)
                m.addTri(b0, b1, t1, n0, n1, n1)
                m.addTri(b0, t1, t0, n0, n1, n0)
                if capTop {
                    let topCenter = SIMD3<Float>(cxz.x, y1, cxz.y)
                    let up = SIMD3<Float>(0, 1, 0)
                    m.addTri(topCenter, t1, t0, up, up, up)
                }
            }
        }

        addTaperCyl(SIMD2(0, 0.4), 0.0, 0.14, 1.52, 1.44, 32, capTop: true)
        addTaperCyl(SIMD2(0, 0.4), 0.14, 0.30, 1.12, 1.06, 32, capTop: true)

        let colZ: [Float] = [-2.6, 0.4, 3.4]
        for z in colZ {
            for side in [-1.0 as Float, 1.0 as Float] {
                let x = side * 3.85
                addCenterBox(SIMD3(x, 0.18, z), SIMD3(0.42, 0.18, 0.42))
                addTaperCyl(SIMD2(x, z), 0.36, 4.65, 0.29, 0.25, 14, capTop: false)
                addCenterBox(SIMD3(x, 4.78, z), SIMD3(0.44, 0.14, 0.44))
            }
            addCenterBox(SIMD3(0.0, 5.05, z), SIMD3(4.35, 0.16, 0.24))
        }

        for side in [-1.0 as Float, 1.0 as Float] {
            addCenterBox(SIMD3(side * 3.85, 5.05, 0.4), SIMD3(0.32, 0.18, 4.6))
            addCenterBox(SIMD3(side * 4.95, 0.55, 0.4), SIMD3(0.18, 0.55, 5.4))
        }

        addCenterBox(SIMD3(-3.3, 2.65, 5.5), SIMD3(1.9, 2.65, 0.22))
        addCenterBox(SIMD3(3.3, 2.65, 5.5), SIMD3(1.9, 2.65, 0.22))
        addCenterBox(SIMD3(0.0, 4.55, 5.5), SIMD3(1.5, 0.75, 0.22))
        addCenterBox(SIMD3(0.0, 2.1, 6.15), SIMD3(1.55, 2.1, 0.12))
        for finX in [-2.05, -1.65, 1.65, 2.05] as [Float] {
            addCenterBox(SIMD3(finX, 2.35, 5.20), SIMD3(0.07, 2.35, 0.26))
        }
        return m
    }

    private static func makeTrefoilTorusKnotMesh(uSegs: Int, vSegs: Int) -> RTMeshData {
        // Parametric (p=2, q=3) Trefoil Torus Knot — iconic 3DMark / gallery sculpture!
        func knotPoint(_ u: Float) -> SIMD3<Float> {
            let r = 0.56 + 0.24 * cos(3.0 * u)
            let x = r * cos(2.0 * u)
            let z = r * sin(2.0 * u)
            let y = 0.30 * sin(3.0 * u)
            return SIMD3<Float>(x, y, z)
        }

        let tubeR: Float = 0.155
        var ringPts: [[SIMD3<Float>]] = []
        var ringNorms: [[SIMD3<Float>]] = []
        ringPts.reserveCapacity(uSegs)
        ringNorms.reserveCapacity(uSegs)

        for i in 0..<uSegs {
            let u = Float(i) / Float(uSegs) * 2.0 * Float.pi
            let p = knotPoint(u)
            let pNext = knotPoint(u + 0.005)
            let T = simd_normalize(pNext - p)
            let upRef = abs(T.y) < 0.92 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
            let N = simd_normalize(simd_cross(upRef, T))
            let B = simd_cross(T, N)

            var pts: [SIMD3<Float>] = []
            var norms: [SIMD3<Float>] = []
            pts.reserveCapacity(vSegs)
            norms.reserveCapacity(vSegs)
            for j in 0..<vSegs {
                let v = Float(j) / Float(vSegs) * 2.0 * Float.pi
                let normal = simd_normalize(N * cos(v) + B * sin(v))
                pts.append(p + normal * tubeR)
                norms.append(normal)
            }
            ringPts.append(pts)
            ringNorms.append(norms)
        }

        var m = RTMeshData()
        for i in 0..<uSegs {
            let iNext = (i + 1) % uSegs
            for j in 0..<vSegs {
                let jNext = (j + 1) % vSegs
                let p00 = ringPts[i][j], n00 = ringNorms[i][j]
                let p10 = ringPts[iNext][j], n10 = ringNorms[iNext][j]
                let p11 = ringPts[iNext][jNext], n11 = ringNorms[iNext][jNext]
                let p01 = ringPts[i][jNext], n01 = ringNorms[i][jNext]
                m.addTri(p00, p10, p11, n00, n10, n11)
                m.addTri(p00, p11, p01, n00, n11, n01)
            }
        }
        return m
    }

    private static func makeTorusRingMesh(majorR: Float, minorR: Float, uSegs: Int, vSegs: Int) -> RTMeshData {
        var pts: [[SIMD3<Float>]] = []
        var norms: [[SIMD3<Float>]] = []
        for i in 0..<uSegs {
            let u = Float(i) / Float(uSegs) * 2.0 * Float.pi
            let cu = cos(u), su = sin(u)
            let center = SIMD3<Float>(cu * majorR, 0, su * majorR)
            var rp: [SIMD3<Float>] = []
            var rn: [SIMD3<Float>] = []
            for j in 0..<vSegs {
                let v = Float(j) / Float(vSegs) * 2.0 * Float.pi
                let cv = cos(v), sv = sin(v)
                let n = simd_normalize(SIMD3<Float>(cu * cv, sv, su * cv))
                rp.append(center + n * minorR)
                rn.append(n)
            }
            pts.append(rp)
            norms.append(rn)
        }

        var m = RTMeshData()
        for i in 0..<uSegs {
            let iNext = (i + 1) % uSegs
            for j in 0..<vSegs {
                let jNext = (j + 1) % vSegs
                m.addTri(pts[i][j], pts[iNext][j], pts[iNext][jNext], norms[i][j], norms[iNext][j], norms[iNext][jNext])
                m.addTri(pts[i][j], pts[iNext][jNext], pts[i][jNext], norms[i][j], norms[iNext][jNext], norms[i][jNext])
            }
        }
        return m
    }

    private static func makeIcosphereMesh(subdivisions: Int, radius: Float) -> RTMeshData {
        let t: Float = (1.0 + sqrt(5.0)) * 0.5
        let baseVerts: [SIMD3<Float>] = [
            SIMD3(-1, t, 0), SIMD3(1, t, 0), SIMD3(-1, -t, 0), SIMD3(1, -t, 0),
            SIMD3(0, -1, t), SIMD3(0, 1, t), SIMD3(0, -1, -t), SIMD3(0, 1, -t),
            SIMD3(t, 0, -1), SIMD3(t, 0, 1), SIMD3(-t, 0, -1), SIMD3(-t, 0, 1)
        ].map { simd_normalize($0) }

        let baseFaces: [(Int, Int, Int)] = [
            (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
            (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
            (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
            (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)
        ]

        var tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = baseFaces.map {
            (baseVerts[$0.0], baseVerts[$0.1], baseVerts[$0.2])
        }

        for _ in 0..<subdivisions {
            var next: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
            next.reserveCapacity(tris.count * 4)
            for (a, b, c) in tris {
                let ab = simd_normalize(a + b)
                let bc = simd_normalize(b + c)
                let ca = simd_normalize(c + a)
                next.append((a, ab, ca))
                next.append((b, bc, ab))
                next.append((c, ca, bc))
                next.append((ab, bc, ca))
            }
            tris = next
        }

        var m = RTMeshData()
        for (a, b, c) in tris {
            m.addTri(a * radius, b * radius, c * radius, a, b, c)
        }
        return m
    }

    // MARK: - Port Atrium RTX Metal Shaders (Glass Refraction + Multi-Bounce Reflections + Soft Area Shadows + Bloom)

    private static let rtShaderMSL = """
    #include <metal_stdlib>
    using namespace metal;
    using namespace metal::raytracing;

    struct RTSceneArgs {
        instance_acceleration_structure accel;
    };

    struct TriVertexNormals {
        float4 n0;
        float4 n1;
        float4 n2;
    };

    struct InstanceMeta {
        float4x4 curModel;
        float4x4 invCurModel;
        float4x4 prevModel;
        float4x4 normalMat;
        uint triOffset;
        uint materialId;
        uint pad0;
        uint pad1;
    };

    struct SceneUniforms {
        float time;
        float prevTime;
        float2 jitter;
        float2 renderSize;
        float2 outSize;
        float4 camPos;
        float4 camRight;
        float4 camUp;
        float4 camForward;
        float4 prevCamPos;
        float4 prevCamRight;
        float4 prevCamUp;
        float4 prevCamForward;
        float4 keyLightPos;
        float4 carLightA;
        float4 carLightB;
        float4 heroCarPos;
        int viewMode;
        int rtEffects;
        float splitX;
        uint frameIndex;
    };

    static float hash21(float2 p) {
        p = fract(p * float2(123.34f, 456.21f));
        p += dot(p, p + 45.32f);
        return fract(p.x * p.y);
    }

    static float vnoise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        f = f * f * (3.0f - 2.0f * f);
        float a = hash21(i);
        float b = hash21(i + float2(1.0f, 0.0f));
        float c = hash21(i + float2(0.0f, 1.0f));
        float d = hash21(i + float2(1.0f, 1.0f));
        return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
    }

    static float fbm(float2 p) {
        float v = 0.0f;
        float a = 0.5f;
        for (int k = 0; k < 4; k++) {
            v += a * vnoise(p);
            p = p * 2.05f + float2(13.7f, 7.3f);
            a *= 0.5f;
        }
        return v;
    }

    static float3 sampleAtriumSky(float3 rd) {
        float h = clamp(rd.y * 1.3f + 0.15f, 0.0f, 1.0f);
        float3 col = mix(float3(0.020f, 0.028f, 0.044f), float3(0.075f, 0.125f, 0.195f), h);
        // Architectural skylight luminous ceiling bars (high-contrast reflections on chrome & marble!)
        float bar1 = smoothstep(0.09f, 0.01f, abs(rd.y - 0.68f)) * smoothstep(0.75f, 0.15f, abs(rd.x));
        float bar2 = smoothstep(0.055f, 0.008f, abs(rd.y - 0.42f)) * smoothstep(0.25f, 0.85f, abs(rd.x));
        float horizonGlow = exp(-abs(rd.y - 0.08f) * 14.0f);
        col += float3(1.15f, 1.05f, 0.92f) * bar1 * 1.45f;
        col += float3(0.22f, 0.85f, 0.78f) * bar2 * 0.95f;
        col += float3(0.18f, 0.42f, 0.34f) * horizonGlow * 0.45f;
        return col;
    }

    static void evaluateMaterial(
        uint matId,
        float3 wp,
        float3 lp,
        float3 worldN,
        float t,
        thread float3 &albedo,
        thread float3 &emissive,
        thread float3 &metalTint,
        thread float &reflectivity,
        thread float &shininess,
        thread int &isGlass)
    {
        emissive = float3(0.0f);
        metalTint = float3(1.0f);
        isGlass = 0;

        if (matId == 0u) {
            // Nero Marquina dark veined polished marble + warm brushed brass inlay seams
            float2 gp = wp.xz;
            float n = fbm(gp * 0.95f);
            float vein = pow(1.0f - abs(sin(gp.x * 1.7f + gp.y * 1.1f + n * 5.8f)), 10.0f);
            float2 tile = fract(gp * 0.55f);
            float seam = step(0.978f, max(tile.x, tile.y));
            float distFade = exp(-length(gp) * 0.068f);

            float3 marble = mix(float3(0.032f, 0.038f, 0.048f), float3(0.085f, 0.095f, 0.115f), n);
            marble = mix(marble, float3(0.42f, 0.46f, 0.52f), vein * 0.55f);
            marble = mix(marble, float3(0.76f, 0.58f, 0.24f), seam * 0.85f * distFade);
            float rad = length(gp - float2(0.0f, 0.4f));
            float auraRing = smoothstep(0.075f, 0.008f, abs(rad - 1.56f));
            albedo = marble;
            emissive = float3(0.46f, 0.88f, 0.08f) * auraRing * 1.85f;
            reflectivity = mix(0.48f, 0.74f, smoothstep(0.28f, 0.72f, n)) * distFade;
            shininess = 110.0f;
        } else if (matId == 1u) {
            if (wp.z > 5.85f) {
                float vGrad = clamp((wp.y - 0.2f) / 3.8f, 0.0f, 1.0f);
                float scan = 0.84f + 0.16f * sin(wp.y * 18.0f - t * 2.4f);
                float3 pCol = mix(float3(0.25f, 0.84f, 0.18f), float3(0.14f, 0.76f, 0.98f), vGrad);
                float edgeGlow = smoothstep(1.58f, 1.12f, abs(wp.x));
                albedo = float3(0.05f);
                emissive = pCol * (1.55f + 0.55f * edgeGlow) * scan;
                reflectivity = 0.15f;
                shininess = 32.0f;
            } else if (wp.y > 4.86f && abs(wp.x) < 3.4f) {
                float under = (worldN.y < -0.5f && abs(wp.x) < 2.85f) ? 1.0f : 0.0f;
                albedo = float3(0.09f, 0.10f, 0.12f);
                emissive = float3(1.55f, 1.38f, 1.08f) * under;
                reflectivity = 0.25f;
                shininess = 48.0f;
            } else if (wp.y < 0.34f && length(wp.xz - float2(0.0f, 0.4f)) < 1.65f) {
                float r = length(wp.xz - float2(0.0f, 0.4f));
                float strip = smoothstep(0.032f, 0.005f, abs(wp.y - 0.145f))
                            + smoothstep(0.045f, 0.01f, abs(r - 1.03f)) * step(0.28f, wp.y);
                albedo = float3(0.055f, 0.062f, 0.074f);
                emissive = float3(0.46f, 0.88f, 0.06f) * clamp(strip, 0.0f, 1.0f) * 2.1f;
                reflectivity = 0.48f;
                shininess = 90.0f;
            } else if (abs(wp.z - 5.2f) < 0.35f && abs(wp.x) > 1.45f && abs(wp.x) < 2.25f) {
                albedo = float3(0.32f, 0.24f, 0.14f);
                metalTint = float3(0.96f, 0.78f, 0.46f);
                reflectivity = 0.68f;
                shininess = 96.0f;
            } else {
                float flute = 0.88f + 0.12f * sin(atan2(wp.z, wp.x) * 24.0f);
                float band = smoothstep(0.06f, 0.01f, abs(wp.y - 0.37f)) + smoothstep(0.06f, 0.01f, abs(wp.y - 4.64f));
                albedo = float3(0.11f, 0.12f, 0.14f) * flute;
                emissive = float3(0.95f, 0.72f, 0.34f) * clamp(band, 0.0f, 1.0f) * 0.45f;
                reflectivity = 0.22f;
                shininess = 42.0f;
            }
        } else if (matId == 2u) {
            // Hero 2,304-tri Liquid-Chrome Twisted Trefoil Torus Knot
            float ridge = 0.90f + 0.10f * sin((lp.x + lp.y + lp.z) * 22.0f);
            albedo = float3(0.24f, 0.26f, 0.30f) * ridge;
            metalTint = float3(0.94f, 0.96f, 1.00f);
            reflectivity = 0.88f;
            shininess = 180.0f;
        } else if (matId == 3u) {
            // Outer Brushed-Gold Astrolabe Ring
            albedo = float3(0.55f, 0.40f, 0.16f);
            metalTint = float3(1.00f, 0.80f, 0.42f);
            reflectivity = 0.82f;
            shininess = 140.0f;
        } else if (matId == 4u) {
            // Inner Anodized Titanium-Emerald Ring
            albedo = float3(0.16f, 0.34f, 0.18f);
            metalTint = float3(0.56f, 0.96f, 0.35f);
            emissive = float3(0.22f, 0.52f, 0.05f) * 0.35f;
            reflectivity = 0.76f;
            shininess = 128.0f;
        } else if (matId == 5u) {
            // Optical Crystal Glass Orb #1
            albedo = float3(0.06f, 0.09f, 0.11f);
            metalTint = float3(0.93f, 0.98f, 1.00f);
            reflectivity = 0.92f;
            shininess = 220.0f;
            isGlass = 1;
        } else if (matId == 6u) {
            // Optical Emerald-Sapphire Crystal Orb #2
            albedo = float3(0.05f, 0.12f, 0.10f);
            metalTint = float3(0.76f, 0.99f, 0.88f);
            reflectivity = 0.90f;
            shininess = 220.0f;
            isGlass = 1;
        } else {
            // Orbiting Warm Amber Energy Key-Light Orb
            albedo = float3(1.0f, 0.92f, 0.76f);
            emissive = float3(3.6f, 2.75f, 1.55f);
            reflectivity = 0.0f;
            shininess = 32.0f;
        }
    }

    static float3 shadeDirect(
        float3 wp,
        float3 rd,
        float3 N,
        float3 albedo,
        float3 emissive,
        float3 metalTint,
        float shininess,
        float3 keyPos,
        float shadowKey)
    {
        float3 toKey = keyPos - wp;
        float distK = length(toKey);
        float3 Lk = toKey / max(distK, 1e-4f);
        float attK = 1.0f / (1.0f + 0.045f * distK * distK);
        float NdotLk = max(dot(N, Lk), 0.0f);
        float3 Hk = normalize(Lk - rd);
        float specK = pow(max(dot(N, Hk), 0.0f), shininess);
        float3 keyColor = float3(1.45f, 1.24f, 0.96f) * attK * 2.4f;
        float3 directK = (albedo * NdotLk + metalTint * specK * 0.85f) * keyColor * shadowKey;

        float3 portalPos = float3(0.0f, 2.1f, 5.8f);
        float3 toP = portalPos - wp;
        float distP = length(toP);
        float3 Lp = toP / max(distP, 1e-4f);
        float attP = 1.0f / (1.0f + 0.055f * distP * distP);
        float NdotLp = max(dot(N, Lp), 0.0f);
        float3 Hp = normalize(Lp - rd);
        float specP = pow(max(dot(N, Hp), 0.0f), shininess * 0.65f);
        float3 portalCol = float3(0.32f, 0.88f, 0.76f) * attP * 1.45f;
        float3 directP = (albedo * NdotLp + metalTint * specP * 0.45f) * portalCol;

        float hemi = N.y * 0.5f + 0.5f;
        float3 ambient = albedo * mix(float3(0.06f, 0.08f, 0.09f), float3(0.16f, 0.21f, 0.28f), hemi);
        return ambient + directK + directP + emissive;
    }

    kernel void trace_rt_atrium(
        constant RTSceneArgs &args [[buffer(0)]],
        device const TriVertexNormals *triNormals [[buffer(1)]],
        constant InstanceMeta *instances [[buffer(2)]],
        constant SceneUniforms &u [[buffer(3)]],
        texture2d<half, access::write> colorTex [[texture(0)]],
        texture2d<float, access::write> depthTex [[texture(1)]],
        texture2d<half, access::write> motionTex [[texture(2)]],
        uint2 gid [[thread_position_in_grid]])
    {
        if (gid.x >= uint(u.renderSize.x) || gid.y >= uint(u.renderSize.y)) return;

        float aspect = u.renderSize.x / max(u.renderSize.y, 1.0f);
        float tanHalfFov = 0.56f;
        float2 uvUnj = (float2(gid) + 0.5f) / u.renderSize;
        float2 uv = (float2(gid) + 0.5f + u.jitter) / u.renderSize;
        float2 ndc = float2(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f);

        float3 ro = u.camPos.xyz;
        float3 rd = normalize(
            u.camForward.xyz
            + u.camRight.xyz * (ndc.x * aspect * tanHalfFov)
            + u.camUp.xyz * (ndc.y * tanHalfFov)
        );

        float3 toLantern = u.keyLightPos.xyz - ro;
        float tL = max(dot(toLantern, rd), 0.0f);
        float distRayL = length(toLantern - rd * tL);
        float lanternGlow = exp(-distRayL * 4.2f) * 0.42f;

        float3 accum = float3(0.0f);
        float3 throughput = float3(1.0f);
        float firstDepth = 1.0f;
        float2 firstMV = float2(0.0f);
        int maxBounces = (u.rtEffects != 0) ? 3 : 1;

        intersector<triangle_data, instancing> inter;
        intersector<triangle_data, instancing> shadowInter;
        shadowInter.accept_any_intersection(true);

        for (int bounce = 0; bounce < maxBounces; bounce++) {
            ray r;
            r.origin = ro;
            r.direction = rd;
            r.min_distance = 0.004f;
            r.max_distance = 48.0f;

            auto res = inter.intersect(r, args.accel, 0xff);
            if (res.type != intersection_type::triangle) {
                float3 sky = sampleAtriumSky(rd);
                if (bounce == 0) sky += float3(1.25f, 0.92f, 0.50f) * lanternGlow;
                accum += throughput * sky;
                break;
            }

            uint iid = min(res.instance_id, 7u);
            InstanceMeta inst = instances[iid];
            TriVertexNormals tn = triNormals[inst.triOffset + res.primitive_id];
            float2 b = res.triangle_barycentric_coord;
            float w0 = 1.0f - b.x - b.y;
            float3 localN = normalize(tn.n0.xyz * w0 + tn.n1.xyz * b.x + tn.n2.xyz * b.y);
            float3 worldN = normalize((inst.normalMat * float4(localN, 0.0f)).xyz);
            if (dot(worldN, rd) > 0.0f) worldN = -worldN;

            float3 hitPos = ro + rd * res.distance;
            float3 localPos = (inst.invCurModel * float4(hitPos, 1.0f)).xyz;

            if (bounce == 0) {
                firstDepth = clamp(res.distance / 48.0f, 0.001f, 0.999f);
                float3 prevWpos = (inst.prevModel * float4(localPos, 1.0f)).xyz;
                float3 relPrev = prevWpos - u.prevCamPos.xyz;
                float pz = dot(relPrev, u.prevCamForward.xyz);
                if (pz > 0.08f) {
                    float px = dot(relPrev, u.prevCamRight.xyz) / (pz * aspect * tanHalfFov);
                    float py = dot(relPrev, u.prevCamUp.xyz) / (pz * tanHalfFov);
                    float2 prevUv = float2((px + 1.0f) * 0.5f, (1.0f - py) * 0.5f);
                    firstMV = (prevUv - uvUnj) * u.renderSize;
                }
            }

            float3 albedo, emissive, metalTint;
            float reflectivity, shininess;
            int isGlass;
            evaluateMaterial(inst.materialId, hitPos, localPos, worldN, u.time,
                             albedo, emissive, metalTint, reflectivity, shininess, isGlass);

            float fog = exp(-res.distance * 0.032f);
            float3 skyFog = sampleAtriumSky(rd);

            // Real Optical Crystal Glass (Snell Refraction + Fresnel Reflection glint!)
            if (u.rtEffects != 0 && isGlass != 0 && bounce + 1 < maxBounces) {
                float NdotV = max(dot(worldN, -rd), 0.0f);
                float fresnel = 0.08f + 0.92f * pow(1.0f - NdotV, 4.0f);
                float3 reflEnv = sampleAtriumSky(reflect(rd, worldN));
                float3 toK = normalize(u.keyLightPos.xyz - hitPos);
                float glint = pow(max(dot(worldN, normalize(toK - rd)), 0.0f), 200.0f) * 2.4f;
                accum += throughput * (reflEnv * fresnel * 1.15f + float3(1.0f, 0.96f, 0.88f) * glint);

                // Snell refraction entry & exit through crystal orb
                float3 refrIn = refract(rd, worldN, 1.0f / 1.52f);
                float3 orbCenter = inst.curModel[3].xyz;
                float3 exitEst = hitPos + refrIn * (2.0f * max(dot(orbCenter - hitPos, refrIn), 0.22f));
                float3 exitN = normalize(exitEst - orbCenter);
                float3 refrOut = refract(refrIn, -exitN, 1.52f);
                if (length(refrOut) < 0.01f) refrOut = reflect(refrIn, -exitN);

                throughput *= metalTint * (1.0f - fresnel * 0.65f);
                ro = exitEst + exitN * 0.014f;
                rd = normalize(refrOut);
                continue;
            }

            // Soft area-light RT shadow ray
            float shadow = 1.0f;
            if (u.rtEffects != 0 && inst.materialId != 7u) {
                float h1 = hash21(float2(gid) + float2(float(u.frameIndex & 63u) * 1.73f, 3.17f));
                float h2 = hash21(float2(gid) + float2(7.11f, float(u.frameIndex & 63u) * 2.31f));
                float ang = h1 * 6.283185f;
                float rad = (bounce == 0) ? (sqrt(h2) * 0.14f) : 0.0f;
                float3 jitterLight = u.keyLightPos.xyz + float3(cos(ang) * rad, (h2 - 0.5f) * rad, sin(ang) * rad);
                float3 toL = jitterLight - hitPos;
                float lDist = length(toL);
                ray sr;
                sr.origin = hitPos + worldN * 0.008f;
                sr.direction = toL / max(lDist, 1e-4f);
                sr.min_distance = 0.004f;
                sr.max_distance = max(lDist - 0.24f, 0.02f);
                if (shadowInter.intersect(sr, args.accel, 0xff).type == intersection_type::triangle) {
                    shadow = 0.14f;
                }
            }

            float3 direct = shadeDirect(hitPos, rd, worldN, albedo, emissive, metalTint, shininess, u.keyLightPos.xyz, shadow);
            if (bounce == 0 && tL < res.distance && inst.materialId != 7u) {
                direct += float3(1.25f, 0.92f, 0.50f) * lanternGlow * 0.72f;
            }

            if (u.rtEffects != 0 && reflectivity > 0.04f && bounce + 1 < maxBounces) {
                float NdotV = max(dot(worldN, -rd), 0.0f);
                float fresnel = clamp(reflectivity + (1.0f - reflectivity) * pow(1.0f - NdotV, 4.0f) * 0.68f, 0.0f, 0.94f);
                accum += throughput * mix(skyFog, direct * (1.0f - fresnel * 0.85f), fog);
                throughput *= metalTint * fresnel * fog;
                ro = hitPos + worldN * 0.008f;
                rd = reflect(rd, worldN);
                if (max(throughput.x, max(throughput.y, throughput.z)) < 0.03f) break;
            } else {
                if (u.rtEffects != 0 && reflectivity > 0.08f) {
                    float3 skyEnv = sampleAtriumSky(reflect(rd, worldN)) * metalTint;
                    direct = mix(direct, skyEnv, reflectivity * 0.45f);
                }
                accum += throughput * mix(skyFog, direct, fog);
                break;
            }
        }

        colorTex.write(half4(half3(accum), 1.0h), gid);
        depthTex.write(firstDepth, gid);
        motionTex.write(half4(half(firstMV.x), half(firstMV.y), 0.0h, 0.0h), gid);
    }
    """

    private static let baseShadersMSL = """
    #include <metal_stdlib>
    using namespace metal;

    struct SceneUniforms {
        float time;
        float prevTime;
        float2 jitter;
        float2 renderSize;
        float2 outSize;
        float4 camPos;
        float4 camRight;
        float4 camUp;
        float4 camForward;
        float4 prevCamPos;
        float4 prevCamRight;
        float4 prevCamUp;
        float4 prevCamForward;
        float4 keyLightPos;
        float4 carLightA;
        float4 carLightB;
        float4 heroCarPos;
        int viewMode;
        int rtEffects;
        float splitX;
        uint frameIndex;
    };

    kernel void render_analytic(
        texture2d<half, access::write> colorTex [[texture(0)]],
        texture2d<float, access::write> depthTex [[texture(1)]],
        texture2d<half, access::write> motionTex [[texture(2)]],
        constant SceneUniforms &u [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]])
    {
        if (gid.x >= uint(u.renderSize.x) || gid.y >= uint(u.renderSize.y)) return;
        float2 uv = (float2(gid) + 0.5f + u.jitter) / u.renderSize;
        float3 col = mix(float3(0.03f, 0.04f, 0.06f), float3(0.10f, 0.16f, 0.22f), 1.0f - uv.y);
        colorTex.write(half4(half3(col), 1.0h), gid);
        depthTex.write(1.0f, gid);
        motionTex.write(half4(0.0h), gid);
    }

    struct VSOut { float4 pos [[position]]; float2 uv; };

    vertex VSOut blit_vs(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VSOut o;
        o.pos = float4(p * 2.0f - 1.0f, 0.0f, 1.0f);
        o.uv = float2(p.x, 1.0f - p.y);
        return o;
    }

    static float blitHash21(float2 p) {
        p = fract(p * float2(127.1f, 311.7f));
        p += dot(p, p + 34.53f);
        return fract(p.x * p.y);
    }

    // 3-depth-layer razor-sharp full-res post-DLSS cinema rain with randomized wind-slanted streaks & tapered heads
    static float computeCinemaRainLayer(float2 px, float t, float cellW, float cellH, float speed, float streakLen, float halfW, float slant, float layerSeed) {
        float2 rp = float2(px.x + px.y * slant, px.y);
        float col = floor(rp.x / cellW);
        float colHash1 = blitHash21(float2(col, layerSeed * 19.3f));
        float colHash2 = blitHash21(float2(col + 31.7f, layerSeed * 7.1f));
        float speedVar = mix(0.82f, 1.22f, colHash1);
        float yScroll = rp.y - t * speed * speedVar + colHash2 * 2400.0f;
        float row = floor(yScroll / cellH);

        float dropSeed = blitHash21(float2(col * 1.13f, row + layerSeed * 137.0f));
        if (dropSeed < 0.44f) return 0.0f;

        float hX = blitHash21(float2(col + 13.0f, row * 2.3f + layerSeed));
        float hY = blitHash21(float2(col + 57.0f, row * 3.7f + layerSeed));
        float hL = blitHash21(float2(col + 89.0f, row * 1.9f + layerSeed));

        float lx = rp.x - col * cellW;
        float ly = yScroll - row * cellH;

        float dropX = mix(0.14f, 0.86f, hX) * cellW;
        float len = streakLen * mix(0.68f, 1.32f, hL);
        float headY = mix(len + 4.0f, cellH - 4.0f, hY);
        // dy = 0 at bright leading droplet head (bottom), dy = 1 at soft fading motion-blur tail (top)
        float dy = (headY - ly) / max(len, 1.0f);
        if (dy < 0.0f || dy > 1.0f) return 0.0f;

        float curHalfW = halfW * mix(1.05f, 0.42f, dy);
        float cross = smoothstep(curHalfW + 0.75f, 0.0f, abs(lx - dropX));
        float tail = pow(1.0f - dy, 1.45f) * smoothstep(0.0f, 0.08f, dy);
        return cross * tail * mix(0.65f, 1.15f, dropSeed);
    }

    fragment float4 blit_fs(
        VSOut in [[stage_in]],
        texture2d<half> mainTex [[texture(0)]],
        texture2d<half> lowTex [[texture(1)]],
        texture2d<half> bloomTex [[texture(2)]],
        constant SceneUniforms &u [[buffer(0)]])
    {
        constexpr sampler sLin(filter::linear, address::clamp_to_edge);
        constexpr sampler sNear(filter::nearest, address::clamp_to_edge);

        float3 hiCol = float3(mainTex.sample(sLin, in.uv).rgb);
        float3 loCol = float3(lowTex.sample(sNear, in.uv).rgb);
        float3 wideBloom = float3(bloomTex.sample(sLin, in.uv).rgb);

        // Subtle anamorphic horizontal neon streak from the pre-blurred bloom map
        float2 bOff = float2(14.0f / max(u.outSize.x, 1.0f), 0.0f);
        float3 streak = (float3(bloomTex.sample(sLin, in.uv - bOff).rgb)
                       + float3(bloomTex.sample(sLin, in.uv + bOff).rgb)) * 0.5f;
        float3 bloom = wideBloom * 0.52f + streak * 0.16f;

        // Post-DLSS full-resolution 1440x810 3-layer cinema rain for Neo-Kyoto (u.carLightA.w > 0.5)
        float3 rainContrib = float3(0.0f);
        if (u.carLightA.w > 0.5f) {
            float2 px = in.uv * u.outSize;
            float rFar  = computeCinemaRainLayer(px, u.time, 16.0f, 128.0f,  720.0f, 28.0f, 0.50f, 0.11f, 1.0f);
            float rMid  = computeCinemaRainLayer(px, u.time, 28.0f, 205.0f, 1180.0f, 48.0f, 0.72f, 0.13f, 2.0f);
            float rNear = computeCinemaRainLayer(px, u.time, 52.0f, 320.0f, 1840.0f, 82.0f, 0.98f, 0.15f, 3.0f);
            float rainSum = rFar * 0.24f + rMid * 0.42f + rNear * 0.62f;
            // Raindrops catch nearby streetlamp, headlight & neon illumination directly from bloomTex!
            float3 rainLight = float3(0.36f, 0.44f, 0.54f) + wideBloom * 2.4f;
            float bottomFade = smoothstep(1.02f, 0.80f, in.uv.y);
            rainContrib = rainLight * rainSum * (0.62f + 0.38f * bottomFade);
        }

        float3 col = hiCol + bloom + rainContrib;
        if (u.viewMode == 3) {
            col = loCol;
        } else if (u.viewMode == 0) {
            col = (in.uv.x < u.splitX) ? (hiCol + bloom + rainContrib) : (loCol + rainContrib * 0.55f);
            float line = smoothstep(0.0020f, 0.0004f, abs(in.uv.x - u.splitX));
            col = mix(col, float3(0.46f, 0.88f, 0.08f), line);
        }

        // ACES Filmic Tone Mapping + subtle cinematic vignette + sRGB gamma
        col = (col * (2.51f * col + 0.03f)) / (col * (2.43f * col + 0.59f) + 0.14f);
        float2 vq = in.uv * 2.0f - 1.0f;
        float vig = 1.0f - dot(vq, vq) * 0.14f;
        col *= clamp(vig, 0.72f, 1.0f);
        col = pow(clamp(col, 0.0f, 1.0f), float3(1.0f / 2.2f));
        return float4(col, 1.0f);
    }
    """
}
