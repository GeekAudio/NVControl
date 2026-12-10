import AppKit
import Metal
import MetalFX
import QuartzCore
import simd

enum GPUDemoMode: Int, CaseIterable, Sendable {
    case dlssSplit = 0
    case rtDlss = 1
    case rtNative = 2
    case rawLowRes = 3
}

private struct TriVertexNormals {
    var n0: SIMD4<Float>
    var n1: SIMD4<Float>
    var n2: SIMD4<Float>
}

private struct InstanceMeta {
    var curModel: simd_float4x4
    var invCurModel: simd_float4x4
    var prevModel: simd_float4x4
    var normalMat: simd_float4x4
    var triOffset: UInt32
    var materialId: UInt32
    var pad0: UInt32 = 0
    var pad1: UInt32 = 0
}

private struct SceneUniforms {
    var time: Float
    var prevTime: Float
    var jitter: SIMD2<Float>
    var renderSize: SIMD2<Float>
    var outSize: SIMD2<Float>
    var camPos: SIMD4<Float>
    var camRight: SIMD4<Float>
    var camUp: SIMD4<Float>
    var camForward: SIMD4<Float>
    var prevCamPos: SIMD4<Float>
    var prevCamRight: SIMD4<Float>
    var prevCamUp: SIMD4<Float>
    var prevCamForward: SIMD4<Float>
    var keyLightPos: SIMD4<Float>
    var viewMode: Int32      // 0=split, 1=rt+dlss, 2=rt native, 3=raw 270p
    var rtEffects: Int32     // 1=full reflections+refraction+shadows, 0=primary only
    var splitX: Float
    var frameIndex: UInt32
}

private struct CameraBasis {
    var pos: SIMD3<Float>
    var right: SIMD3<Float>
    var up: SIMD3<Float>
    var forward: SIMD3<Float>

    static func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>) -> CameraBasis {
        let f = simd_normalize(target - eye)
        let r = simd_normalize(simd_cross(f, SIMD3<Float>(0, 1, 0)))
        let u = simd_cross(r, f)
        return CameraBasis(pos: eye, right: r, up: u, forward: f)
    }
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
    private static let lowW = 480
    private static let lowH = 270
    private static let outW = 1440
    private static let outH = 810
    private static let maxInFlight = 3
    private static let instanceCount = 8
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
    private var modeSegment: NSSegmentedControl?
    private var rtToggleButton: NSButton?
    private var benchButton: NSButton?
    private var timer: Timer?

    private var isVietnamese: Bool = true
    private var mode: GPUDemoMode = .dlssSplit
    private var rtEffectsEnabled: Bool = true
    private var manualSplit: Bool = false
    private var manualSplitX: Float = 0.5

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

    // Metal / Ray Tracing / DLSS state
    private var device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var rtPSO: MTLComputePipelineState?
    private var fallbackPSO: MTLComputePipelineState?
    private var blitPSO: MTLRenderPipelineState?
    private var scaler: MTLFXTemporalScaler?
    private var scalerClassName: String = "Unavailable"
    private var usingBVHRayTracing: Bool = false
    private var totalTriangles: Int = 0
    private var instanceTriOffsets: [UInt32] = []

    private var blasList: [MTLAccelerationStructure] = []
    private var tlasList: [MTLAccelerationStructure] = []
    private var tlasScratches: [MTLBuffer] = []
    private var tlasArgBufs: [MTLBuffer] = []
    private var triNormalsBuf: MTLBuffer?
    private var instBuffers: [MTLBuffer] = []
    private var metaBuffers: [MTLBuffer] = []

    private var lowColorTex: MTLTexture?
    private var lowDepthTex: MTLTexture?
    private var lowMotionTex: MTLTexture?
    private var dlssOutTex: MTLTexture?
    private var nativeColorTex: MTLTexture?
    private var nativeDepthTex: MTLTexture?
    private var nativeMotionTex: MTLTexture?

    private let frameSemaphore = DispatchSemaphore(value: maxInFlight)
    private var ringIndex: Int = 0
    private var frameIndex: UInt32 = 0
    private var startTime: Double = 0
    private var prevTime: Double = 0
    private var prevModels: [simd_float4x4] = Array(repeating: matrix_identity_float4x4, count: instanceCount)
    private var prevCamera: CameraBasis = CameraBasis.lookAt(eye: SIMD3(0, 2.0, -5.2), target: SIMD3(0, 1.35, 0.5))
    private var fpsAccumStart: Double = 0
    private var fpsFrames: Int = 0
    private var raysAccum: Double = 0
    private var lastErrorMessage: String?

    func present(mode initialMode: GPUDemoMode, isVietnamese: Bool) {
        self.isVietnamese = isVietnamese
        self.mode = initialMode
        self.rtEffectsEnabled = true
        self.manualSplit = false
        self.userOrbitActive = false
        self.benchmarkActive = false

        if let existing = window {
            scoreOverlay?.isHidden = true
            modeSegment?.selectedSegment = initialMode.rawValue
            rtToggleButton?.state = .on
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
        let frame = NSRect(x: 0, y: 0, width: 1280, height: 788)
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
        win.minSize = NSSize(width: 1020, height: 640)
        win.center()

        guard let root = win.contentView else { return }
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(red: 0.055, green: 0.063, blue: 0.075, alpha: 1.0).cgColor

        let barHeight: CGFloat = 68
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
        status.frame = NSRect(x: 16, y: 36, width: 540, height: 20)
        status.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        status.textColor = NSColor(white: 0.94, alpha: 1.0)
        status.autoresizingMask = [.width]
        topBar.addSubview(status)
        statusLabel = status

        let hint = NSTextField(labelWithString: "")
        hint.frame = NSRect(x: 16, y: 12, width: 540, height: 18)
        hint.font = .systemFont(ofSize: 11, weight: .regular)
        hint.textColor = NSColor(white: 0.60, alpha: 1.0)
        hint.autoresizingMask = [.width]
        topBar.addSubview(hint)
        hintLabel = hint

        let benchBtn = NSButton(title: "", target: self, action: #selector(toggleBenchmarkRun(_:)))
        benchBtn.bezelStyle = .rounded
        benchBtn.frame = NSRect(x: frame.width - 708, y: 19, width: 152, height: 28)
        benchBtn.autoresizingMask = [.minXMargin]
        benchBtn.font = .systemFont(ofSize: 11.5, weight: .semibold)
        benchBtn.contentTintColor = NSColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 1.0)
        topBar.addSubview(benchBtn)
        benchButton = benchBtn

        let rtBtn = NSButton(checkboxWithTitle: "", target: self, action: #selector(rtToggleChanged(_:)))
        rtBtn.state = rtEffectsEnabled ? .on : .off
        rtBtn.frame = NSRect(x: frame.width - 548, y: 21, width: 146, height: 24)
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
        seg.frame = NSRect(x: frame.width - 394, y: 19, width: 378, height: 28)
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
        window?.title = isVietnamese
            ? "NVControl — Port Atrium RTX · NVIDIA DLSS 4 & Metal BVH Ray Tracing"
            : "NVControl — Port Atrium RTX · NVIDIA DLSS 4 & Metal BVH Ray Tracing"

        rtToggleButton?.title = isVietnamese ? "Phản chiếu & Kính RT" : "RT Mirror & Glass"

        if benchmarkActive {
            benchButton?.title = isVietnamese ? "Dừng Benchmark" : "Stop Benchmark"
        } else {
            benchButton?.title = isVietnamese ? "Chạy Benchmark (15s)" : "Run Benchmark (15s)"
        }

        let labels: [String] = isVietnamese
            ? ["Chia đôi", "RT + DLSS 4", "RT Gốc", "Gốc 270p"]
            : ["Split", "RT + DLSS 4", "Native RT", "Raw 270p"]
        for (idx, text) in labels.enumerated() {
            modeSegment?.setLabel(text, forSegment: idx)
        }
        scoreDismissBtn?.title = isVietnamese ? "Đóng bảng điểm" : "Close"
        updateHintLine()
    }

    private func updateHintLine() {
        let rtTag = usingBVHRayTracing
            ? (isVietnamese ? "Port Atrium BVH (\(totalTriangles) tam giác · Kính khúc xạ + Gương + Bóng mềm)" : "Port Atrium BVH (\(totalTriangles) tris · Refractive Glass + Mirror + Soft Shadows)")
            : (isVietnamese ? "Chế độ dự phòng" : "Fallback mode")

        if benchmarkActive {
            hintLabel?.stringValue = isVietnamese
                ? "Đang chạy bài đo chuẩn 15 giây với đường bay camera cố định… · \(rtTag)"
                : "Running deterministic 15-second benchmark flythrough… · \(rtTag)"
            return
        }

        switch mode {
        case .dlssSplit:
            hintLabel?.stringValue = isVietnamese
                ? "TRÁI: NVIDIA DLSS 4 (1440×810) | PHẢI: Gốc 480×270 · Kéo chuột soi vạch, nhấp đúp tự quét · \(rtTag)"
                : "LEFT: NVIDIA DLSS 4 (1440×810) | RIGHT: Raw 480×270 · Drag divider, double-click auto-sweep · \(rtTag)"
        case .rtDlss:
            hintLabel?.stringValue = isVietnamese
                ? "Kéo chuột xoay camera tự do, cuộn để zoom, nhấp đúp bay tự động · \(rtTag)"
                : "Drag to orbit camera, scroll to zoom, double-click for cinematic flythrough · \(rtTag)"
        case .rtNative:
            hintLabel?.stringValue = isVietnamese
                ? "Ray Tracing gốc 1440×810 (9× số tia) · Kéo chuột xoay camera, bấm 'Chạy Benchmark' để chấm điểm · \(rtTag)"
                : "Native 1440×810 Ray Tracing (9× rays) · Drag to orbit, click 'Run Benchmark' to score · \(rtTag)"
        case .rawLowRes:
            hintLabel?.stringValue = isVietnamese
                ? "Đầu vào 480×270 chưa qua DLSS · Kéo chuột xoay camera tự do · \(rtTag)"
                : "Raw 480×270 input without DLSS · Drag to orbit camera · \(rtTag)"
        }
    }

    @objc private func modeSegmentChanged(_ sender: NSSegmentedControl) {
        if let next = GPUDemoMode(rawValue: sender.selectedSegment) {
            if benchmarkActive {
                benchmarkActive = false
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
        benchmarkActive = true
        benchmarkStartTime = CACurrentMediaTime()
        benchmarkFrameTimesMs.removeAll(keepingCapacity: true)
        benchmarkPeakMrays = 0
        updateLocalizedChrome()
    }

    private func finishBenchmark() {
        benchmarkActive = false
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
            : "RT + NVIDIA DLSS 4 (480×270 → 1440×810)"

        scoreTitleLabel?.stringValue = isVietnamese
            ? "KẾT QUẢ PORT ATRIUM RTX · \(modeName)"
            : "PORT ATRIUM RTX SCORE · \(modeName)"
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
        modeSegment = nil
        rtToggleButton = nil
        benchButton = nil
        window = nil
        scaler = nil
        blasList.removeAll()
        tlasList.removeAll()
        tlasScratches.removeAll()
        tlasArgBufs.removeAll()
        triNormalsBuf = nil
        instBuffers.removeAll()
        metaBuffers.removeAll()
        lowColorTex = nil
        lowDepthTex = nil
        lowMotionTex = nil
        dlssOutTex = nil
        nativeColorTex = nil
        nativeDepthTex = nil
        nativeMotionTex = nil
        rtPSO = nil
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
        } catch {
            lastErrorMessage = "Shader error: \(error.localizedDescription)"
            return false
        }

        usingBVHRayTracing = false
        if dev.supportsRaytracing {
            if setupRayTracingBVH(device: dev, queue: q) {
                usingBVHRayTracing = true
            }
        }
        fputs("[NVControl-GPUDemo] device=\(dev.name) bvhRT=\(usingBVHRayTracing) tris=\(totalTriangles)\n", stderr)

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

    private func setupRayTracingBVH(device dev: MTLDevice, queue q: MTLCommandQueue) -> Bool {
        do {
            let rtLib = try dev.makeLibrary(source: Self.rtShaderMSL, options: nil)
            guard let fn = rtLib.makeFunction(name: "trace_rt_atrium") else { return false }
            rtPSO = try dev.makeComputePipelineState(function: fn)
        } catch {
            fputs("[NVControl-GPUDemo] RT shader/PSO error: \(error.localizedDescription)\n", stderr)
            return false
        }

        // 8 architectural & sculpture meshes for Port Atrium RTX (~4,000+ triangles)
        let floorMesh = Self.makeFloorMesh(halfSize: 16.0)                         // 0: Wet Nero Marquina marble floor
        let hallMesh = Self.makeAtriumArchitectureMesh()                           // 1: Colonnade, arches, sanctuary wall, stepped pedestal
        let knotMesh = Self.makeTrefoilTorusKnotMesh(uSegs: 96, vSegs: 12)         // 2: 2,304-tri liquid-chrome trefoil sculpture
        let outerRingMesh = Self.makeTorusRingMesh(majorR: 1.62, minorR: 0.048, uSegs: 48, vSegs: 8) // 3: Brushed gold outer astrolabe ring
        let innerRingMesh = Self.makeTorusRingMesh(majorR: 1.30, minorR: 0.042, uSegs: 40, vSegs: 8) // 4: Titanium emerald inner ring
        let glassOrbMesh1 = Self.makeIcosphereMesh(subdivisions: 2, radius: 0.44)  // 5: Refractive crystal glass orb #1
        let glassOrbMesh2 = Self.makeIcosphereMesh(subdivisions: 2, radius: 0.36)  // 6: Refractive sapphire crystal orb #2
        let lanternMesh = Self.makeIcosphereMesh(subdivisions: 1, radius: 0.16)    // 7: Glowing warm energy key-light orb

        let meshes = [floorMesh, hallMesh, knotMesh, outerRingMesh, innerRingMesh, glassOrbMesh1, glassOrbMesh2, lanternMesh]
        var allNormals: [TriVertexNormals] = []
        var computedOffsets: [UInt32] = []
        var builtBlases: [MTLAccelerationStructure] = []
        var blasDescs: [MTLPrimitiveAccelerationStructureDescriptor] = []
        var blasScratches: [MTLBuffer] = []
        var retainedVertexBufs: [MTLBuffer] = []

        for mesh in meshes {
            computedOffsets.append(UInt32(allNormals.count))
            allNormals.append(contentsOf: mesh.normals)
            let vBytes = mesh.vertices.count * MemoryLayout<SIMD3<Float>>.stride
            guard let vb = dev.makeBuffer(bytes: mesh.vertices, length: vBytes, options: .storageModeShared) else {
                return false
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
                return false
            }
            builtBlases.append(blas)
            blasDescs.append(primDesc)
            blasScratches.append(scratch)
        }

        totalTriangles = allNormals.count
        instanceTriOffsets = computedOffsets
        guard let normBuf = dev.makeBuffer(
            bytes: allNormals,
            length: allNormals.count * MemoryLayout<TriVertexNormals>.stride,
            options: .storageModeShared
        ) else {
            return false
        }
        triNormalsBuf = normBuf
        blasList = builtBlases

        guard let bcb = q.makeCommandBuffer(),
              let bce = bcb.makeAccelerationStructureCommandEncoder() else {
            return false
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
        if bcb.error != nil { return false }

        let instStride = MemoryLayout<MTLAccelerationStructureInstanceDescriptor>.stride
        let metaStride = MemoryLayout<InstanceMeta>.stride
        instBuffers = (0..<Self.maxInFlight).compactMap { _ in
            dev.makeBuffer(length: instStride * Self.instanceCount, options: .storageModeShared)
        }
        metaBuffers = (0..<Self.maxInFlight).compactMap { _ in
            dev.makeBuffer(length: metaStride * Self.instanceCount, options: .storageModeShared)
        }
        guard instBuffers.count == Self.maxInFlight, metaBuffers.count == Self.maxInFlight else {
            return false
        }

        let tlasDesc = MTLInstanceAccelerationStructureDescriptor()
        tlasDesc.instancedAccelerationStructures = builtBlases
        tlasDesc.instanceCount = Self.instanceCount
        tlasDesc.instanceDescriptorBuffer = instBuffers[0]

        let tSizes = dev.accelerationStructureSizes(descriptor: tlasDesc)
        var builtTlas: [MTLAccelerationStructure] = []
        var builtScratches: [MTLBuffer] = []
        var builtArgs: [MTLBuffer] = []
        for _ in 0..<Self.maxInFlight {
            guard let tlasObj = dev.makeAccelerationStructure(size: tSizes.accelerationStructureSize),
                  let tScratch = dev.makeBuffer(length: max(tSizes.buildScratchBufferSize, 256), options: .storageModePrivate) else {
                return false
            }
            var rid = tlasObj.gpuResourceID
            guard let argBuf = dev.makeBuffer(bytes: &rid, length: MemoryLayout<MTLResourceID>.size, options: .storageModeShared) else {
                return false
            }
            builtTlas.append(tlasObj)
            builtScratches.append(tScratch)
            builtArgs.append(argBuf)
        }
        self.tlasList = builtTlas
        self.tlasScratches = builtScratches
        self.tlasArgBufs = builtArgs
        return true
    }

    // MARK: - Animation, Cinematic Flythrough & Frame Loop

    private func startRenderLoop() {
        startTime = CACurrentMediaTime()
        lastFrameTimestamp = startTime
        prevTime = 0
        fpsAccumStart = startTime
        fpsFrames = 0
        raysAccum = 0
        frameIndex = 0
        prevModels = computeInstanceModels(t: 0)
        prevCamera = computeCamera(t: 0)

        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.renderFrame()
            }
        }
    }

    private func computeKeyLightPos(t: Float) -> SIMD3<Float> {
        let a = t * 0.42
        return SIMD3<Float>(cos(a) * 2.55, 3.25 + sin(t * 0.85) * 0.32, 0.4 + sin(a) * 2.15)
    }

    private func computeInstanceModels(t: Float) -> [simd_float4x4] {
        let center = SIMD3<Float>(0.0, 1.58, 0.4)
        // 0: Marble floor (static)
        let floorM = matrix_identity_float4x4
        // 1: Atrium hall architecture + pedestal (static)
        let hallM = matrix_identity_float4x4
        // 2: Liquid-chrome twisted trefoil sculpture
        let knotPos = center + SIMD3<Float>(0, sin(t * 1.15) * 0.08, 0)
        let knotM = Self.makeTranslation(knotPos) * Self.makeRotationY(t * 0.45) * Self.makeRotationX(0.32 + sin(t * 0.55) * 0.14)
        // 3: Outer brushed-gold astrolabe ring
        let outerM = Self.makeTranslation(center) * Self.makeRotationY(t * 0.34) * Self.makeRotationX(0.65 + sin(t * 0.48) * 0.28) * Self.makeRotationZ(t * 0.25)
        // 4: Inner titanium-emerald ring
        let innerM = Self.makeTranslation(center) * Self.makeRotationY(-t * 0.52) * Self.makeRotationZ(1.05 + cos(t * 0.62) * 0.22) * Self.makeRotationX(t * 0.38)
        // 5: Crystal glass orb #1 (orbits smoothly around the pedestal so refraction glides across columns & sculpture!)
        let a1 = t * 0.55
        let orb1Pos = SIMD3<Float>(cos(a1) * 2.18, 1.08 + sin(t * 1.35) * 0.20, 0.4 + sin(a1) * 1.85)
        let orb1M = Self.makeTranslation(orb1Pos)
        // 6: Sapphire crystal glass orb #2
        let a2 = t * 0.55 + Float.pi
        let orb2Pos = SIMD3<Float>(cos(a2) * 2.05, 1.82 + cos(t * 1.1) * 0.22, 0.4 + sin(a2) * 1.72)
        let orb2M = Self.makeTranslation(orb2Pos)
        // 7: Glowing warm energy lantern at key light position
        let lanternM = Self.makeTranslation(computeKeyLightPos(t: t))

        return [floorM, hallM, knotM, outerRingM(outerM), innerM, orb1M, orb2M, lanternM]
    }

    private func outerRingM(_ m: simd_float4x4) -> simd_float4x4 { m }

    private func computeCamera(t: Float) -> CameraBasis {
        let target = SIMD3<Float>(0.0, 1.48, 0.4)
        if userOrbitActive && !benchmarkActive && mode != .dlssSplit {
            let x = sin(userYaw) * cos(userPitch) * userDistance
            let y = max(0.38, 1.48 + sin(userPitch) * userDistance)
            let z = 0.4 - cos(userYaw) * cos(userPitch) * userDistance
            return CameraBasis.lookAt(eye: SIMD3<Float>(x, y, z), target: target)
        }

        // 3DMark-style sweeping cinematic flythrough through the colonnade & low over wet marble reflections!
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
        guard let view = metalView,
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
        let jx: Float = isNativeMode ? 0.0 : (Self.halton((frameIndex % 16) + 1, base: 2) - 0.5)
        let jy: Float = isNativeMode ? 0.0 : (Self.halton((frameIndex % 16) + 1, base: 3) - 0.5)

        let curModels = computeInstanceModels(t: t)
        let curCam = computeCamera(t: t)
        let keyLight = computeKeyLightPos(t: t)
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
            viewMode: Int32(mode.rawValue),
            rtEffects: rtEffectsEnabled ? 1 : 0,
            splitX: splitX,
            frameIndex: frameIndex
        )

        let targetColor = isNativeMode ? natCol : lowCol
        let targetDepth = isNativeMode ? natDep : lowDep
        let targetMotion = isNativeMode ? natMot : lowMot

        if usingBVHRayTracing,
           let rtPipeline = rtPSO,
           slot < tlasList.count,
           slot < tlasScratches.count,
           slot < tlasArgBufs.count,
           let normBuf = triNormalsBuf {
            let tlasObj = tlasList[slot]
            let tScratch = tlasScratches[slot]
            let argBuf = tlasArgBufs[slot]

            let instPtr = instBuffers[slot].contents().bindMemory(to: MTLAccelerationStructureInstanceDescriptor.self, capacity: Self.instanceCount)
            let metaPtr = metaBuffers[slot].contents().bindMemory(to: InstanceMeta.self, capacity: Self.instanceCount)

            for i in 0..<Self.instanceCount {
                let m = curModels[i]
                var d = MTLAccelerationStructureInstanceDescriptor()
                d.transformationMatrix = Self.packed4x3(from: m)
                d.options = .opaque
                d.mask = 0xff
                d.intersectionFunctionTableOffset = 0
                d.accelerationStructureIndex = UInt32(i)
                instPtr[i] = d

                let inv = m.inverse
                metaPtr[i] = InstanceMeta(
                    curModel: m,
                    invCurModel: inv,
                    prevModel: prevModels[i],
                    normalMat: inv.transpose,
                    triOffset: instanceTriOffsets[i],
                    materialId: UInt32(i)
                )
            }

            let tlasDesc = MTLInstanceAccelerationStructureDescriptor()
            tlasDesc.instancedAccelerationStructures = blasList
            tlasDesc.instanceCount = Self.instanceCount
            tlasDesc.instanceDescriptorBuffer = instBuffers[slot]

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
                for b in blasList {
                    ce.useResource(b, usage: .read)
                }
                ce.useResource(tlasObj, usage: .read)
                ce.setBuffer(argBuf, offset: 0, index: 0)
                ce.setBuffer(normBuf, offset: 0, index: 1)
                ce.setBuffer(metaBuffers[slot], offset: 0, index: 2)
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
            sc.reset = (frameIndex == 0)
            sc.jitterOffsetX = -jx
            sc.jitterOffsetY = -jy
            sc.encode(commandBuffer: cb)
        }

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = drawable.texture
        rpd.colorAttachments[0].loadAction = .dontCare
        rpd.colorAttachments[0].storeAction = .store
        if let re = cb.makeRenderCommandEncoder(descriptor: rpd) {
            re.setRenderPipelineState(blit)
            re.setFragmentTexture(isNativeMode ? natCol : dlssOut, index: 0)
            re.setFragmentTexture(lowCol, index: 1)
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
        let avgRaysPerPixel: Double = rtEffectsEnabled ? 3.8 : 1.0
        raysAccum += Double(rW * rH) * avgRaysPerPixel

        let elapsed = now - fpsAccumStart
        if elapsed >= 0.30 {
            let fps = Double(fpsFrames) / elapsed
            let avgMs = 1000.0 / max(fps, 0.1)
            let mrays = (raysAccum / elapsed) / 1_000_000.0
            if benchmarkActive && mrays > benchmarkPeakMrays {
                benchmarkPeakMrays = mrays
            }
            let resTag: String = isNativeMode ? "1440×810 Native" : "480×270 → 1440×810 (3×)"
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

    // MARK: - Math & High-Poly Architectural / Sculpture Mesh Builders

    private static func halton(_ idx: UInt32, base: UInt32) -> Float {
        var i = idx
        var f: Float = 1.0
        var r: Float = 0.0
        while i > 0 {
            f /= Float(base)
            r += f * Float(i % base)
            i /= base
        }
        return r
    }

    private static func makeTranslation(_ v: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(v.x, v.y, v.z, 1)
        )
    }

    private static func makeRotationX(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, c, s, 0),
            SIMD4<Float>(0, -s, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    private static func makeRotationY(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(c, 0, -s, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(s, 0, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    private static func makeRotationZ(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(c, s, 0, 0),
            SIMD4<Float>(-s, c, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    private static func packed4x3(from m: simd_float4x4) -> MTLPackedFloat4x3 {
        MTLPackedFloat4x3(columns: (
            MTLPackedFloat3Make(m.columns.0.x, m.columns.0.y, m.columns.0.z),
            MTLPackedFloat3Make(m.columns.1.x, m.columns.1.y, m.columns.1.z),
            MTLPackedFloat3Make(m.columns.2.x, m.columns.2.y, m.columns.2.z),
            MTLPackedFloat3Make(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        ))
    }

    private struct MeshData {
        var vertices: [SIMD3<Float>] = []
        var normals: [TriVertexNormals] = []

        mutating func addTri(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ na: SIMD3<Float>, _ nb: SIMD3<Float>, _ nc: SIMD3<Float>) {
            vertices.append(contentsOf: [a, b, c])
            normals.append(TriVertexNormals(n0: SIMD4(na, 0), n1: SIMD4(nb, 0), n2: SIMD4(nc, 0)))
        }

        mutating func addFlatQuad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>) {
            let n = simd_normalize(simd_cross(b - a, c - a))
            addTri(a, b, c, n, n, n)
            addTri(a, c, d, n, n, n)
        }

        mutating func addBox(center: SIMD3<Float>, halfExtents h: SIMD3<Float>) {
            let minP = center - h
            let maxP = center + h
            let p000 = SIMD3(minP.x, minP.y, minP.z)
            let p100 = SIMD3(maxP.x, minP.y, minP.z)
            let p110 = SIMD3(maxP.x, maxP.y, minP.z)
            let p010 = SIMD3(minP.x, maxP.y, minP.z)
            let p001 = SIMD3(minP.x, minP.y, maxP.z)
            let p101 = SIMD3(maxP.x, minP.y, maxP.z)
            let p111 = SIMD3(maxP.x, maxP.y, maxP.z)
            let p011 = SIMD3(minP.x, maxP.y, maxP.z)

            addFlatQuad(p001, p101, p111, p011) // +Z
            addFlatQuad(p100, p000, p010, p110) // -Z
            addFlatQuad(p011, p111, p110, p010) // +Y
            addFlatQuad(p000, p100, p101, p001) // -Y
            addFlatQuad(p101, p100, p110, p111) // +X
            addFlatQuad(p000, p001, p011, p010) // -X
        }

        mutating func addCylinder(centerXZ: SIMD2<Float>, y0: Float, y1: Float, r0: Float, r1: Float, sides: Int, capTop: Bool) {
            for i in 0..<sides {
                let a0 = Float(i) / Float(sides) * 2.0 * Float.pi
                let a1 = Float(i + 1) / Float(sides) * 2.0 * Float.pi
                let c0 = cos(a0), s0 = sin(a0)
                let c1 = cos(a1), s1 = sin(a1)
                let n0 = SIMD3<Float>(c0, 0, s0)
                let n1 = SIMD3<Float>(c1, 0, s1)
                let b0 = SIMD3<Float>(centerXZ.x + c0 * r0, y0, centerXZ.y + s0 * r0)
                let b1 = SIMD3<Float>(centerXZ.x + c1 * r0, y0, centerXZ.y + s1 * r0)
                let t0 = SIMD3<Float>(centerXZ.x + c0 * r1, y1, centerXZ.y + s0 * r1)
                let t1 = SIMD3<Float>(centerXZ.x + c1 * r1, y1, centerXZ.y + s1 * r1)
                addTri(b0, b1, t1, n0, n1, n1)
                addTri(b0, t1, t0, n0, n1, n0)
                if capTop {
                    let topCenter = SIMD3<Float>(centerXZ.x, y1, centerXZ.y)
                    let up = SIMD3<Float>(0, 1, 0)
                    addTri(topCenter, t1, t0, up, up, up)
                }
            }
        }
    }

    private static func makeFloorMesh(halfSize s: Float) -> MeshData {
        var m = MeshData()
        let up = SIMD3<Float>(0, 1, 0)
        m.addTri(SIMD3(-s, 0, -s), SIMD3(s, 0, -s), SIMD3(s, 0, s), up, up, up)
        m.addTri(SIMD3(-s, 0, -s), SIMD3(s, 0, s), SIMD3(-s, 0, s), up, up, up)
        return m
    }

    private static func makeAtriumArchitectureMesh() -> MeshData {
        var m = MeshData()

        // 1. Stepped circular dark-basalt hero pedestal at (0, 0, 0.4)
        m.addCylinder(centerXZ: SIMD2(0, 0.4), y0: 0.0, y1: 0.14, r0: 1.52, r1: 1.44, sides: 32, capTop: true)
        m.addCylinder(centerXZ: SIMD2(0, 0.4), y0: 0.14, y1: 0.30, r0: 1.12, r1: 1.06, sides: 32, capTop: true)

        // 2. Six grand architectural fluted columns lining left & right gallery colonnades
        let colZ: [Float] = [-2.6, 0.4, 3.4]
        for z in colZ {
            for side in [-1.0 as Float, 1.0 as Float] {
                let x = side * 3.85
                // Plinth base + capital
                m.addBox(center: SIMD3(x, 0.18, z), halfExtents: SIMD3(0.42, 0.18, 0.42))
                m.addCylinder(centerXZ: SIMD2(x, z), y0: 0.36, y1: 4.65, r0: 0.29, r1: 0.25, sides: 14, capTop: false)
                m.addBox(center: SIMD3(x, 4.78, z), halfExtents: SIMD3(0.44, 0.14, 0.44))
            }
            // Overhead architectural transverse beam connecting left & right column
            m.addBox(center: SIMD3(0.0, 5.05, z), halfExtents: SIMD3(4.35, 0.16, 0.24))
        }

        // 3. Longitudinal side cornice beams & skylight louvers
        for side in [-1.0 as Float, 1.0 as Float] {
            m.addBox(center: SIMD3(side * 3.85, 5.05, 0.4), halfExtents: SIMD3(0.32, 0.18, 4.6))
        }
        // Subtle low side gallery curbs for richer floor reflections
        for side in [-1.0 as Float, 1.0 as Float] {
            m.addBox(center: SIMD3(side * 4.95, 0.55, 0.4), halfExtents: SIMD3(0.18, 0.55, 5.4))
        }

        // 4. Grand sanctuary back architectural wall (z = 5.4) with framed glowing portal & vertical bronze fins
        m.addBox(center: SIMD3(-3.3, 2.65, 5.5), halfExtents: SIMD3(1.9, 2.65, 0.22))
        m.addBox(center: SIMD3(3.3, 2.65, 5.5), halfExtents: SIMD3(1.9, 2.65, 0.22))
        m.addBox(center: SIMD3(0.0, 4.55, 5.5), halfExtents: SIMD3(1.5, 0.75, 0.22))
        // Recessed glowing sanctuary portal slab behind the archway
        m.addBox(center: SIMD3(0.0, 2.1, 6.15), halfExtents: SIMD3(1.55, 2.1, 0.12))
        // Vertical sculptural fins flanking the portal
        for finX in [-2.05, -1.65, 1.65, 2.05] as [Float] {
            m.addBox(center: SIMD3(finX, 2.35, 5.20), halfExtents: SIMD3(0.07, 2.35, 0.26))
        }

        return m
    }

    private static func makeTrefoilTorusKnotMesh(uSegs: Int, vSegs: Int) -> MeshData {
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

        var m = MeshData()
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

    private static func makeTorusRingMesh(majorR: Float, minorR: Float, uSegs: Int, vSegs: Int) -> MeshData {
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

        var m = MeshData()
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

    private static func makeIcosphereMesh(subdivisions: Int, radius: Float) -> MeshData {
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

        var m = MeshData()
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

    struct MatProps {
        float3 albedo;
        float3 emissive;
        float3 metalTint;
        float reflectivity;
        float shininess;
        bool isGlass;
        float3 glassTint;
    };

    static MatProps evaluateMaterial(uint matId, float3 wp, float3 lp, float3 worldN, float t) {
        MatProps m;
        m.emissive = float3(0.0f);
        m.metalTint = float3(1.0f);
        m.isGlass = false;
        m.glassTint = float3(1.0f);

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
            // Subtle warm brass tile inlay
            marble = mix(marble, float3(0.76f, 0.58f, 0.24f), seam * 0.85f * distFade);
            // Circular pedestal aura reflection ring
            float rad = length(gp - float2(0.0f, 0.4f));
            float auraRing = smoothstep(0.075f, 0.008f, abs(rad - 1.56f));
            m.albedo = marble;
            m.emissive = float3(0.46f, 0.88f, 0.08f) * auraRing * 1.85f;
            m.reflectivity = mix(0.46f, 0.72f, smoothstep(0.28f, 0.72f, n)) * distFade;
            m.shininess = 110.0f;
        } else if (matId == 1u) {
            // Architectural colonnade, stepped basalt pedestal, sanctuary portal & luminous strips
            if (wp.z > 5.85f) {
                // Luminous emerald-cyan architectural sanctuary portal wall
                float vGrad = clamp((wp.y - 0.2f) / 3.8f, 0.0f, 1.0f);
                float scan = 0.82f + 0.18f * sin(wp.y * 18.0f - t * 2.4f);
                float3 pCol = mix(float3(0.25f, 0.82f, 0.18f), float3(0.14f, 0.76f, 0.96f), vGrad);
                float edgeGlow = smoothstep(1.58f, 1.12f, abs(wp.x));
                m.albedo = float3(0.05f);
                m.emissive = pCol * (1.55f + 0.55f * edgeGlow) * scan;
                m.reflectivity = 0.15f;
                m.shininess = 32.0f;
            } else if (wp.y > 4.86f && abs(wp.x) < 3.4f) {
                // Overhead skylight beams with underside warm architectural strip lights
                bool under = worldN.y < -0.5f && abs(wp.x) < 2.85f;
                m.albedo = float3(0.09f, 0.10f, 0.12f);
                m.emissive = under ? float3(1.55f, 1.38f, 1.08f) : float3(0.0f);
                m.reflectivity = 0.25f;
                m.shininess = 48.0f;
            } else if (wp.y < 0.34f && length(wp.xz - float2(0.0f, 0.4f)) < 1.65f) {
                // Stepped dark-granite hero pedestal with inlaid NVIDIA green light ring
                float r = length(wp.xz - float2(0.0f, 0.4f));
                float strip = smoothstep(0.032f, 0.005f, abs(wp.y - 0.145f))
                            + smoothstep(0.045f, 0.01f, abs(r - 1.03f)) * step(0.28f, wp.y);
                m.albedo = float3(0.055f, 0.062f, 0.074f);
                m.emissive = float3(0.46f, 0.88f, 0.06f) * clamp(strip, 0.0f, 1.0f) * 2.1f;
                m.reflectivity = 0.48f;
                m.shininess = 90.0f;
            } else if (abs(wp.z - 5.2f) < 0.35f && abs(wp.x) > 1.45f && abs(wp.x) < 2.25f) {
                // Brushed bronze portal fins
                m.albedo = float3(0.32f, 0.24f, 0.14f);
                m.metalTint = float3(0.96f, 0.78f, 0.46f);
                m.reflectivity = 0.68f;
                m.shininess = 96.0f;
            } else {
                // Fluted dark architectural travertine stone columns & walls with subtle warm vertical uplight accent
                float flute = 0.88f + 0.12f * sin(atan2(wp.z, wp.x) * 24.0f);
                float band = smoothstep(0.06f, 0.01f, abs(wp.y - 0.37f)) + smoothstep(0.06f, 0.01f, abs(wp.y - 4.64f));
                m.albedo = float3(0.11f, 0.12f, 0.14f) * flute;
                m.emissive = float3(0.95f, 0.72f, 0.34f) * clamp(band, 0.0f, 1.0f) * 0.45f;
                m.reflectivity = 0.22f;
                m.shininess = 42.0f;
            }
        } else if (matId == 2u) {
            // Hero 2,304-tri Liquid-Chrome Twisted Trefoil Torus Knot
            float ridge = 0.90f + 0.10f * sin((lp.x + lp.y + lp.z) * 22.0f);
            m.albedo = float3(0.24f, 0.26f, 0.30f) * ridge;
            m.metalTint = float3(0.94f, 0.96f, 1.00f);
            m.reflectivity = 0.88f;
            m.shininess = 180.0f;
        } else if (matId == 3u) {
            // Outer Brushed-Gold Astrolabe Ring
            m.albedo = float3(0.55f, 0.40f, 0.16f);
            m.metalTint = float3(1.00f, 0.80f, 0.42f);
            m.reflectivity = 0.82f;
            m.shininess = 140.0f;
        } else if (matId == 4u) {
            // Inner Anodized Titanium-Emerald Ring with glowing accent core
            m.albedo = float3(0.16f, 0.34f, 0.18f);
            m.metalTint = float3(0.56f, 0.96f, 0.35f);
            m.emissive = float3(0.22f, 0.52f, 0.05f) * 0.35f;
            m.reflectivity = 0.76f;
            m.shininess = 128.0f;
        } else if (matId == 5u) {
            // Optical Crystal Glass Orb #1 (clear diamond-crown glass, Snell refraction!)
            m.albedo = float3(0.06f, 0.09f, 0.11f);
            m.reflectivity = 0.92f;
            m.shininess = 220.0f;
            m.isGlass = true;
            m.glassTint = float3(0.93f, 0.98f, 1.00f);
        } else if (matId == 6u) {
            // Optical Emerald-Sapphire Crystal Orb #2
            m.albedo = float3(0.05f, 0.12f, 0.10f);
            m.reflectivity = 0.90f;
            m.shininess = 220.0f;
            m.isGlass = true;
            m.glassTint = float3(0.76f, 0.99f, 0.88f);
        } else {
            // Orbiting Warm Amber Energy Key-Light Orb
            m.albedo = float3(1.0f, 0.92f, 0.76f);
            m.emissive = float3(3.6f, 2.75f, 1.55f);
            m.reflectivity = 0.0f;
            m.shininess = 32.0f;
        }
        return m;
    }

    static float3 shadeDirect(
        float3 wp,
        float3 rd,
        float3 N,
        MatProps m,
        float3 keyPos,
        float shadowKey)
    {
        // Primary moving warm studio key light
        float3 toKey = keyPos - wp;
        float distK = length(toKey);
        float3 Lk = toKey / max(distK, 1e-4f);
        float attK = 1.0f / (1.0f + 0.045f * distK * distK);
        float NdotLk = max(dot(N, Lk), 0.0f);
        float3 Hk = normalize(Lk - rd);
        float specK = pow(max(dot(N, Hk), 0.0f), m.shininess);
        float3 keyColor = float3(1.45f, 1.24f, 0.96f) * attK * 2.4f;
        float3 directK = (m.albedo * NdotLk + m.metalTint * specK * 0.85f) * keyColor * shadowKey;

        // Secondary sanctuary cyan-emerald portal fill light from (0, 2.1, 5.8)
        float3 portalPos = float3(0.0f, 2.1f, 5.8f);
        float3 toP = portalPos - wp;
        float distP = length(toP);
        float3 Lp = toP / max(distP, 1e-4f);
        float attP = 1.0f / (1.0f + 0.055f * distP * distP);
        float NdotLp = max(dot(N, Lp), 0.0f);
        float3 Hp = normalize(Lp - rd);
        float specP = pow(max(dot(N, Hp), 0.0f), m.shininess * 0.65f);
        float3 portalCol = float3(0.32f, 0.88f, 0.76f) * attP * 1.45f;
        float3 directP = (m.albedo * NdotLp + m.metalTint * specP * 0.45f) * portalCol;

        // Hemisphere ambient GI
        float hemi = N.y * 0.5f + 0.5f;
        float3 ambient = m.albedo * mix(float3(0.06f, 0.08f, 0.09f), float3(0.16f, 0.21f, 0.28f), hemi);
        return ambient + directK + directP + m.emissive;
    }

    static float3 traceBounceShade(
        ray r,
        constant RTSceneArgs &args,
        device const TriVertexNormals *triNormals,
        constant InstanceMeta *instances,
        constant SceneUniforms &u)
    {
        intersector<triangle_data, instancing> inter;
        auto res = inter.intersect(r, args.accel, 0xff);
        if (res.type != intersection_type::triangle) {
            return sampleAtriumSky(r.direction);
        }

        uint iid = min(res.instance_id, 7u);
        InstanceMeta inst = instances[iid];
        TriVertexNormals tn = triNormals[inst.triOffset + res.primitive_id];
        float2 b = res.triangle_barycentric_coord;
        float w0 = 1.0f - b.x - b.y;
        float3 localN = normalize(tn.n0.xyz * w0 + tn.n1.xyz * b.x + tn.n2.xyz * b.y);
        float3 worldN = normalize((inst.normalMat * float4(localN, 0.0f)).xyz);
        if (dot(worldN, r.direction) > 0.0f) worldN = -worldN;

        float3 hitPos = r.origin + r.direction * res.distance;
        float3 localPos = (inst.invCurModel * float4(hitPos, 1.0f)).xyz;
        MatProps m = evaluateMaterial(inst.materialId, hitPos, localPos, worldN, u.time);

        float sh = 1.0f;
        if (inst.materialId != 7u) {
            float3 toK = u.keyLightPos.xyz - hitPos;
            float dK = length(toK);
            ray sr;
            sr.origin = hitPos + worldN * 0.008f;
            sr.direction = toK / max(dK, 1e-4f);
            sr.min_distance = 0.004f;
            sr.max_distance = max(dK - 0.24f, 0.02f);
            intersector<triangle_data, instancing> sInter;
            sInter.accept_any_intersection(true);
            if (sInter.intersect(sr, args.accel, 0xff).type == intersection_type::triangle) {
                sh = 0.16f;
            }
        }

        float3 col = shadeDirect(hitPos, r.direction, worldN, m, u.keyLightPos.xyz, sh);
        if (m.reflectivity > 0.08f) {
            float3 skyEnv = sampleAtriumSky(reflect(r.direction, worldN)) * m.metalTint;
            col = mix(col, skyEnv, m.reflectivity * 0.48f);
        }
        float fog = exp(-res.distance * 0.036f);
        return mix(sampleAtriumSky(r.direction), col, fog);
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
        float tanHalfFov = 0.56f; // ~58 deg vertical cinematic lens
        float2 uvUnj = (float2(gid) + 0.5f) / u.renderSize;
        float2 uv = (float2(gid) + 0.5f + u.jitter) / u.renderSize;
        float2 ndc = float2(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f);

        float3 ro = u.camPos.xyz;
        float3 rd = normalize(
            u.camForward.xyz
            + u.camRight.xyz * (ndc.x * aspect * tanHalfFov)
            + u.camUp.xyz * (ndc.y * tanHalfFov)
        );

        ray r;
        r.origin = ro;
        r.direction = rd;
        r.min_distance = 0.004f;
        r.max_distance = 48.0f;

        intersector<triangle_data, instancing> inter;
        auto res = inter.intersect(r, args.accel, 0xff);

        // Subtle atmospheric halo around orbiting warm lantern even in open air
        float3 toLantern = u.keyLightPos.xyz - ro;
        float tL = max(dot(toLantern, rd), 0.0f);
        float distRayL = length(toLantern - rd * tL);
        float lanternGlow = exp(-distRayL * 4.2f) * 0.42f;

        if (res.type != intersection_type::triangle) {
            float3 sky = sampleAtriumSky(rd) + float3(1.25f, 0.92f, 0.50f) * lanternGlow;
            colorTex.write(half4(half3(sky), 1.0h), gid);
            depthTex.write(1.0f, gid);
            motionTex.write(half4(0.0h), gid);
            return;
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
        MatProps mat = evaluateMaterial(inst.materialId, hitPos, localPos, worldN, u.time);

        // Soft area-light RT shadow (jittered within spherical lantern radius so DLSS temporally smooths into soft penumbra!)
        float shadow = 1.0f;
        if (u.rtEffects != 0 && inst.materialId != 7u && !mat.isGlass) {
            float h1 = hash21(float2(gid) + float2(float(u.frameIndex & 63u) * 1.73f, 3.17f));
            float h2 = hash21(float2(gid) + float2(7.11f, float(u.frameIndex & 63u) * 2.31f));
            float ang = h1 * 6.283185f;
            float rad = sqrt(h2) * 0.14f;
            float3 jitterLight = u.keyLightPos.xyz + float3(cos(ang) * rad, (h2 - 0.5f) * 0.14f, sin(ang) * rad);
            float3 toL = jitterLight - hitPos;
            float lDist = length(toL);
            ray sr;
            sr.origin = hitPos + worldN * 0.008f;
            sr.direction = toL / max(lDist, 1e-4f);
            sr.min_distance = 0.004f;
            sr.max_distance = max(lDist - 0.24f, 0.02f);
            intersector<triangle_data, instancing> shadowInter;
            shadowInter.accept_any_intersection(true);
            if (shadowInter.intersect(sr, args.accel, 0xff).type == intersection_type::triangle) {
                shadow = 0.14f;
            }
        }

        float3 col = shadeDirect(hitPos, rd, worldN, mat, u.keyLightPos.xyz, shadow);

        if (u.rtEffects != 0 && mat.isGlass) {
            // Real Optical Crystal Glass: Snell Refraction + Schlick Fresnel Mirror Reflection!
            float NdotV = max(dot(worldN, -rd), 0.0f);
            float fresnel = 0.06f + 0.94f * pow(1.0f - NdotV, 4.5f);

            // Mirror reflection ray
            ray reflR;
            reflR.origin = hitPos + worldN * 0.008f;
            reflR.direction = reflect(rd, worldN);
            reflR.min_distance = 0.004f;
            reflR.max_distance = 44.0f;
            float3 reflCol = traceBounceShade(reflR, args, triNormals, instances, u);

            // Refracted ray entering & exiting crystal orb (IOR 1.52 -> curved lens distortion!)
            float3 refrIn = refract(rd, worldN, 1.0f / 1.52f);
            // Approximate exit bending through spherical crystal volume for vivid real-time refraction
            float3 orbCenter = inst.curModel[3].xyz;
            float3 exitEst = hitPos + refrIn * (2.0f * max(dot(orbCenter - hitPos, refrIn), 0.22f));
            float3 exitN = normalize(exitEst - orbCenter);
            float3 refrOut = refract(refrIn, -exitN, 1.52f);
            if (length(refrOut) < 0.01f) refrOut = reflect(refrIn, -exitN);

            ray refrR;
            refrR.origin = exitEst + exitN * 0.012f;
            refrR.direction = normalize(refrOut);
            refrR.min_distance = 0.005f;
            refrR.max_distance = 44.0f;
            float3 refrCol = traceBounceShade(refrR, args, triNormals, instances, u) * mat.glassTint;

            // Subtle specular glint on glass surface
            float3 toK = normalize(u.keyLightPos.xyz - hitPos);
            float glint = pow(max(dot(worldN, normalize(toK - rd)), 0.0f), 220.0f) * 2.2f;
            col = mix(refrCol, reflCol, clamp(fresnel, 0.08f, 0.94f)) + float3(1.0f, 0.96f, 0.88f) * glint;
        } else if (u.rtEffects != 0 && mat.reflectivity > 0.02f) {
            // Real RT glossy/mirror reflection bounce
            ray reflR;
            reflR.origin = hitPos + worldN * 0.008f;
            reflR.direction = reflect(rd, worldN);
            reflR.min_distance = 0.004f;
            reflR.max_distance = 44.0f;
            float3 reflCol = traceBounceShade(reflR, args, triNormals, instances, u) * mat.metalTint;

            float NdotV = max(dot(worldN, -rd), 0.0f);
            float fresnel = mat.reflectivity + (1.0f - mat.reflectivity) * pow(1.0f - NdotV, 4.2f) * 0.70f;
            col = mix(col, reflCol, clamp(fresnel, 0.0f, 0.94f));
        }

        // Volumetric lantern glow if lantern is in front of hit point
        if (tL < res.distance && inst.materialId != 7u) {
            col += float3(1.25f, 0.92f, 0.50f) * lanternGlow * 0.72f;
        }

        float fog = exp(-res.distance * 0.032f);
        col = mix(sampleAtriumSky(rd), col, fog);

        // Exact per-object + camera screen-space motion vector for crystal-clear DLSS 4
        float3 prevWpos = (inst.prevModel * float4(localPos, 1.0f)).xyz;
        float3 relPrev = prevWpos - u.prevCamPos.xyz;
        float pz = dot(relPrev, u.prevCamForward.xyz);
        float2 mv = float2(0.0f);
        if (pz > 0.08f) {
            float px = dot(relPrev, u.prevCamRight.xyz) / (pz * aspect * tanHalfFov);
            float py = dot(relPrev, u.prevCamUp.xyz) / (pz * tanHalfFov);
            float2 prevUv = float2((px + 1.0f) * 0.5f, (1.0f - py) * 0.5f);
            mv = (prevUv - uvUnj) * u.renderSize;
        }

        colorTex.write(half4(half3(col), 1.0h), gid);
        depthTex.write(clamp(res.distance / 48.0f, 0.001f, 0.999f), gid);
        motionTex.write(half4(half(mv.x), half(mv.y), 0.0h, 0.0h), gid);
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

    static float3 extractGlow(float3 c) {
        float lum = dot(c, float3(0.2126f, 0.7152f, 0.0722f));
        return c * max(lum - 0.85f, 0.0f) / max(lum, 1e-4f);
    }

    fragment float4 blit_fs(
        VSOut in [[stage_in]],
        texture2d<half> mainTex [[texture(0)]],
        texture2d<half> lowTex [[texture(1)]],
        constant SceneUniforms &u [[buffer(0)]])
    {
        constexpr sampler sLin(filter::linear, address::clamp_to_edge);
        constexpr sampler sNear(filter::nearest, address::clamp_to_edge);

        float3 hiCol = float3(mainTex.sample(sLin, in.uv).rgb);
        float3 loCol = float3(lowTex.sample(sNear, in.uv).rgb);

        // Subtle cinematic HDR bloom around emissive portal, pedestal ring, lantern & chrome highlights
        float2 texel = 1.0f / u.outSize;
        float3 bloom = float3(0.0f);
        const float2 offs[8] = {
            float2(-3.0f, -1.5f), float2(3.0f, -1.5f), float2(-3.0f, 1.5f), float2(3.0f, 1.5f),
            float2(0.0f, -4.5f), float2(0.0f, 4.5f), float2(-5.5f, 0.0f), float2(5.5f, 0.0f)
        };
        for (int k = 0; k < 8; k++) {
            float3 s = float3(mainTex.sample(sLin, in.uv + offs[k] * texel).rgb);
            bloom += extractGlow(s);
        }
        bloom *= (0.28f / 8.0f);

        float3 col = hiCol + bloom;
        if (u.viewMode == 3) {
            col = loCol;
        } else if (u.viewMode == 0) {
            col = (in.uv.x < u.splitX) ? (hiCol + bloom) : loCol;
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
