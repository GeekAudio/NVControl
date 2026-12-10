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
    var prevCamPos: SIMD4<Float>
    var lightPos: SIMD4<Float>
    var viewMode: Int32
    var rtEffects: Int32
    var splitX: Float
    var pad: Float = 0
}

private final class InteractiveMetalView: NSView {
    let metalLayer = CAMetalLayer()
    var onSplitDrag: ((Float, Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = metalLayer
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func reportDrag(_ event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let norm = Float(pt.x / max(1.0, bounds.width))
        onSplitDrag?(min(max(norm, 0.02), 0.98), false)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onSplitDrag?(0.5, true)
        } else {
            reportDrag(event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        reportDrag(event)
    }
}

@MainActor
final class GPUDemoWindowController: NSObject, NSWindowDelegate {
    private static let lowW = 480
    private static let lowH = 270
    private static let outW = 1440
    private static let outH = 810
    private static let maxInFlight = 3

    private var window: NSWindow?
    private var metalView: InteractiveMetalView?
    private var statusLabel: NSTextField?
    private var hintLabel: NSTextField?
    private var modeSegment: NSSegmentedControl?
    private var rtToggleButton: NSButton?
    private var timer: Timer?

    private var isVietnamese: Bool = true
    private var mode: GPUDemoMode = .dlssSplit
    private var rtEffectsEnabled: Bool = true
    private var manualSplit: Bool = false
    private var manualSplitX: Float = 0.5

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
    private var instanceTriOffsets: [UInt32] = [0, 0, 0, 0]

    private var blasList: [MTLAccelerationStructure] = []
    private var tlas: MTLAccelerationStructure?
    private var tlasScratch: MTLBuffer?
    private var tlasArgBuf: MTLBuffer?
    private var triNormalsBuf: MTLBuffer?
    private var instBuffers: [MTLBuffer] = []
    private var metaBuffers: [MTLBuffer] = []

    // Low-res (480x270) textures for DLSS input
    private var lowColorTex: MTLTexture?
    private var lowDepthTex: MTLTexture?
    private var lowMotionTex: MTLTexture?
    // Full-res (1440x810) textures for DLSS output and Native RT output
    private var dlssOutTex: MTLTexture?
    private var nativeColorTex: MTLTexture?
    private var nativeDepthTex: MTLTexture?
    private var nativeMotionTex: MTLTexture?

    private let frameSemaphore = DispatchSemaphore(value: maxInFlight)
    private var ringIndex: Int = 0
    private var frameIndex: UInt32 = 0
    private var startTime: Double = 0
    private var prevTime: Double = 0
    private var prevModels: [simd_float4x4] = Array(repeating: matrix_identity_float4x4, count: 4)
    private var fpsAccumStart: Double = 0
    private var fpsFrames: Int = 0
    private var raysAccum: Double = 0
    private var lastErrorMessage: String?

    func present(mode initialMode: GPUDemoMode, isVietnamese: Bool) {
        self.isVietnamese = isVietnamese
        self.mode = initialMode
        self.rtEffectsEnabled = true
        self.manualSplit = false

        if let existing = window {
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
            alert.messageText = isVietnamese ? "Không thể khởi tạo GPU Demo" : "Unable to Initialize GPU Demo"
            alert.informativeText = lastErrorMessage ?? (isVietnamese ? "Không tìm thấy thiết bị Metal tương thích." : "No compatible Metal device was found.")
            alert.runModal()
            return
        }

        buildWindow()
        startRenderLoop()
    }

    func updateLanguage(isVietnamese: Bool) {
        self.isVietnamese = isVietnamese
        updateLocalizedChrome()
    }

    // MARK: - Window & Controls

    private func buildWindow() {
        let frame = NSRect(x: 0, y: 0, width: 1200, height: 744)
        let win = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.delegate = self
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(red: 0.067, green: 0.075, blue: 0.086, alpha: 1.0)
        win.minSize = NSSize(width: 960, height: 600)
        win.center()

        guard let root = win.contentView else { return }
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(red: 0.067, green: 0.075, blue: 0.086, alpha: 1.0).cgColor

        let barHeight: CGFloat = 68
        let topBar = NSView(frame: NSRect(x: 0, y: frame.height - barHeight, width: frame.width, height: barHeight))
        topBar.autoresizingMask = [.width, .minYMargin]
        topBar.wantsLayer = true
        topBar.layer?.backgroundColor = NSColor(red: 0.098, green: 0.106, blue: 0.122, alpha: 1.0).cgColor

        let hairline = NSView(frame: NSRect(x: 0, y: 0, width: frame.width, height: 1))
        hairline.autoresizingMask = [.width]
        hairline.wantsLayer = true
        hairline.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        topBar.addSubview(hairline)

        let status = NSTextField(labelWithString: "")
        status.frame = NSRect(x: 16, y: 36, width: 640, height: 20)
        status.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        status.textColor = NSColor(white: 0.94, alpha: 1.0)
        status.autoresizingMask = [.width]
        topBar.addSubview(status)
        statusLabel = status

        let hint = NSTextField(labelWithString: "")
        hint.frame = NSRect(x: 16, y: 12, width: 640, height: 18)
        hint.font = .systemFont(ofSize: 11, weight: .regular)
        hint.textColor = NSColor(white: 0.62, alpha: 1.0)
        hint.autoresizingMask = [.width]
        topBar.addSubview(hint)
        hintLabel = hint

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
        view.onSplitDrag = { [weak self] normX, autoSweep in
            guard let self else { return }
            self.manualSplit = !autoSweep
            self.manualSplitX = normX
            if self.mode != .dlssSplit {
                self.mode = .dlssSplit
                self.modeSegment?.selectedSegment = GPUDemoMode.dlssSplit.rawValue
            }
        }
        root.addSubview(view)
        metalView = view

        window = win
        updateLocalizedChrome()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func updateLocalizedChrome() {
        window?.title = isVietnamese
            ? "NVControl — Demo trực tiếp NVIDIA DLSS 4 & Metal Ray Tracing"
            : "NVControl — Live NVIDIA DLSS 4 & Metal Ray Tracing Showcase"

        rtToggleButton?.title = isVietnamese ? "Phản chiếu & Bóng RT" : "RT Reflections"

        let labels: [String] = isVietnamese
            ? ["Chia đôi", "RT + DLSS 4", "RT Gốc", "Gốc 270p"]
            : ["Split", "RT + DLSS 4", "Native RT", "Raw 270p"]
        for (idx, text) in labels.enumerated() {
            modeSegment?.setLabel(text, forSegment: idx)
        }
        updateHintLine()
    }

    private func updateHintLine() {
        let rtTag = usingBVHRayTracing
            ? (isVietnamese ? "Metal BVH Ray Tracing thật (\(totalTriangles) tam giác, 4 thực thể động)" : "Real Metal BVH Ray Tracing (\(totalTriangles) tris, 4 dynamic instances)")
            : (isVietnamese ? "Chế độ Ray-Marching dự phòng (GPU không hỗ trợ BVH)" : "Analytic fallback mode (GPU lacks BVH RT)")

        switch mode {
        case .dlssSplit:
            hintLabel?.stringValue = isVietnamese
                ? "TRÁI: NVIDIA DLSS 4 (1440×810) | PHẢI: Gốc 480×270 · Kéo chuột để soi từng vùng, nhấp đúp tự quét · \(rtTag)"
                : "LEFT: NVIDIA DLSS 4 (1440×810) | RIGHT: Raw 480×270 · Drag divider to inspect, double-click auto-sweep · \(rtTag)"
        case .rtDlss:
            hintLabel?.stringValue = isVietnamese
                ? "Toàn màn hình: Ray Tracing 480×270 → DLSS 4 1440×810 (nhanh gấp nhiều lần RT gốc) · \(rtTag)"
                : "Fullscreen: 480×270 Ray Tracing → DLSS 4 1440×810 · \(rtTag)"
        case .rtNative:
            hintLabel?.stringValue = isVietnamese
                ? "Toàn màn hình: Ray Tracing gốc ở độ phân giải đầy đủ 1440×810 (9× số tia, không DLSS) · \(rtTag)"
                : "Fullscreen: Native 1440×810 Ray Tracing (9× rays, no upscaling) · \(rtTag)"
        case .rawLowRes:
            hintLabel?.stringValue = isVietnamese
                ? "Toàn màn hình: Đầu vào gốc 480×270 (tắt DLSS để so sánh trực tiếp độ sắc nét) · \(rtTag)"
                : "Fullscreen: Raw 480×270 input (DLSS disabled for direct clarity comparison) · \(rtTag)"
        }
    }

    @objc private func modeSegmentChanged(_ sender: NSSegmentedControl) {
        if let next = GPUDemoMode(rawValue: sender.selectedSegment) {
            mode = next
            updateHintLine()
        }
    }

    @objc private func rtToggleChanged(_ sender: NSButton) {
        rtEffectsEnabled = (sender.state == .on)
    }

    func windowWillClose(_ notification: Notification) {
        teardown()
    }

    private func teardown() {
        timer?.invalidate()
        timer = nil
        metalView = nil
        statusLabel = nil
        hintLabel = nil
        modeSegment = nil
        rtToggleButton = nil
        window = nil
        scaler = nil
        blasList.removeAll()
        tlas = nil
        tlasScratch = nil
        tlasArgBuf = nil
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

        // 1. Compile blit + analytic fallback shaders first (always supported)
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

        // 2. Build Real Metal BVH Acceleration Structures (BLAS + TLAS) & compile Ray Tracing shader
        usingBVHRayTracing = false
        if dev.supportsRaytracing {
            if setupRayTracingBVH(device: dev, queue: q) {
                usingBVHRayTracing = true
            }
        }
        fputs("[NVControl-GPUDemo] device=\(dev.name) bvhRT=\(usingBVHRayTracing) tris=\(totalTriangles)\n", stderr)

        // 3. Create MetalFX Temporal Scaler (intercepted by NVMTLDLSSScaler -> NVIDIA DLSS 4!)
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

        // 4. Allocate textures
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
        // Compile RT compute kernel using argument-buffer instance_acceleration_structure
        do {
            let rtLib = try dev.makeLibrary(source: Self.rtShaderMSL, options: nil)
            guard let fn = rtLib.makeFunction(name: "trace_rt_scene") else { return false }
            rtPSO = try dev.makeComputePipelineState(function: fn)
        } catch {
            fputs("[NVControl-GPUDemo] RT shader/PSO error: \(error.localizedDescription)\n", stderr)
            return false
        }

        // Build 4 triangle meshes: floor (2 tris), geodesic sphere (320 tris), cube (12 tris), diamond octahedron (8 tris)
        let floorMesh = Self.makeFloorMesh(halfSize: 28.0)
        let sphereMesh = Self.makeIcosphereMesh(subdivisions: 2, radius: 0.88)
        let cubeMesh = Self.makeCubeMesh(halfExtent: 0.36)
        let diamondMesh = Self.makeOctahedronMesh(radius: 0.44, heightScale: 1.35)

        let meshes = [floorMesh, sphereMesh, cubeMesh, diamondMesh]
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

        // Build all 4 BLASes once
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

        // Allocate TLAS + 3-slot ring buffers for dynamic per-frame transforms
        let instStride = MemoryLayout<MTLAccelerationStructureInstanceDescriptor>.stride
        let metaStride = MemoryLayout<InstanceMeta>.stride
        instBuffers = (0..<Self.maxInFlight).compactMap { _ in
            dev.makeBuffer(length: instStride * 4, options: .storageModeShared)
        }
        metaBuffers = (0..<Self.maxInFlight).compactMap { _ in
            dev.makeBuffer(length: metaStride * 4, options: .storageModeShared)
        }
        guard instBuffers.count == Self.maxInFlight, metaBuffers.count == Self.maxInFlight else {
            return false
        }

        let tlasDesc = MTLInstanceAccelerationStructureDescriptor()
        tlasDesc.instancedAccelerationStructures = builtBlases
        tlasDesc.instanceCount = 4
        tlasDesc.instanceDescriptorBuffer = instBuffers[0]

        let tSizes = dev.accelerationStructureSizes(descriptor: tlasDesc)
        guard let tlasObj = dev.makeAccelerationStructure(size: tSizes.accelerationStructureSize),
              let tScratch = dev.makeBuffer(length: max(tSizes.buildScratchBufferSize, 256), options: .storageModePrivate) else {
            return false
        }
        self.tlas = tlasObj
        self.tlasScratch = tScratch

        var rid = tlasObj.gpuResourceID
        guard let argBuf = dev.makeBuffer(bytes: &rid, length: MemoryLayout<MTLResourceID>.size, options: .storageModeShared) else {
            return false
        }
        self.tlasArgBuf = argBuf
        return true
    }

    // MARK: - Animation & Frame Rendering

    private func startRenderLoop() {
        startTime = CACurrentMediaTime()
        prevTime = 0
        fpsAccumStart = startTime
        fpsFrames = 0
        raysAccum = 0
        frameIndex = 0
        prevModels = computeInstanceModels(t: 0)

        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.renderFrame()
            }
        }
    }

    private func computeInstanceModels(t: Float) -> [simd_float4x4] {
        // 0: Studio floor (identity)
        let floorM = matrix_identity_float4x4

        // 1: Center floating geodesic chrome sphere
        let spherePos = SIMD3<Float>(0.0, 1.06 + sin(t * 1.45) * 0.11, 0.25)
        let sphereM = Self.makeTranslation(spherePos) * Self.makeRotationY(t * 0.65)

        // 2: Orbiting glossy obsidian-gold cube
        let ca = t * 0.85
        let cubePos = SIMD3<Float>(cos(ca) * 1.88, 0.72 + sin(t * 2.1) * 0.16, 0.25 + sin(ca) * 1.45)
        let cubeM = Self.makeTranslation(cubePos) * Self.makeRotationY(t * 1.35) * Self.makeRotationX(t * 0.92)

        // 3: Orbiting glowing emerald crystal diamond
        let da = t * 0.85 + Float.pi
        let diaPos = SIMD3<Float>(cos(da) * 1.82, 0.96 + cos(t * 1.8) * 0.18, 0.25 + sin(da) * 1.38)
        let diaM = Self.makeTranslation(diaPos) * Self.makeRotationY(-t * 1.65) * Self.makeRotationZ(0.22 * sin(t * 1.1))

        return [floorM, sphereM, cubeM, diaM]
    }

    private func cameraPosition(t: Float) -> SIMD3<Float> {
        SIMD3<Float>(sin(t * 0.38) * 0.85, 1.62 + sin(t * 0.55) * 0.12, -3.75)
    }

    private func renderFrame() {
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
        let t = Float(now - startTime)
        let pt = Float(prevTime)
        let slot = ringIndex % Self.maxInFlight
        ringIndex += 1

        let isNativeMode = (mode == .rtNative)
        let rW = isNativeMode ? Self.outW : Self.lowW
        let rH = isNativeMode ? Self.outH : Self.lowH
        let jx: Float = isNativeMode ? 0.0 : (Self.halton((frameIndex % 16) + 1, base: 2) - 0.5)
        let jy: Float = isNativeMode ? 0.0 : (Self.halton((frameIndex % 16) + 1, base: 3) - 0.5)

        let curModels = computeInstanceModels(t: t)
        let triOffsets = instanceTriOffsets
        let camPos = cameraPosition(t: t)
        let prevCam = cameraPosition(t: pt)
        let lightPos = SIMD3<Float>(cos(t * 0.52) * 3.8, 5.2, -2.4 + sin(t * 0.52) * 2.2)

        let splitX: Float = manualSplit ? manualSplitX : (0.5 + 0.34 * sin(t * 0.72))

        var uniforms = SceneUniforms(
            time: t,
            prevTime: pt,
            jitter: SIMD2<Float>(jx, jy),
            renderSize: SIMD2<Float>(Float(rW), Float(rH)),
            outSize: SIMD2<Float>(Float(Self.outW), Float(Self.outH)),
            camPos: SIMD4<Float>(camPos, 1.0),
            prevCamPos: SIMD4<Float>(prevCam, 1.0),
            lightPos: SIMD4<Float>(lightPos, 1.0),
            viewMode: Int32(mode.rawValue),
            rtEffects: rtEffectsEnabled ? 1 : 0,
            splitX: splitX
        )

        let targetColor = isNativeMode ? natCol : lowCol
        let targetDepth = isNativeMode ? natDep : lowDep
        let targetMotion = isNativeMode ? natMot : lowMot

        if usingBVHRayTracing,
           let rtPipeline = rtPSO,
           let tlasObj = tlas,
           let tScratch = tlasScratch,
           let argBuf = tlasArgBuf,
           let normBuf = triNormalsBuf {
            // Update 4 dynamic TLAS instance descriptors & InstanceMeta
            let instPtr = instBuffers[slot].contents().bindMemory(to: MTLAccelerationStructureInstanceDescriptor.self, capacity: 4)
            let metaPtr = metaBuffers[slot].contents().bindMemory(to: InstanceMeta.self, capacity: 4)

            for i in 0..<4 {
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
                    triOffset: triOffsets[i],
                    materialId: UInt32(i)
                )
            }

            let tlasDesc = MTLInstanceAccelerationStructureDescriptor()
            tlasDesc.instancedAccelerationStructures = blasList
            tlasDesc.instanceCount = 4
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

        // Run NVIDIA DLSS 4 (MetalFX Temporal Scaler) whenever DLSS output is visible
        if !isNativeMode, mode != .rawLowRes, let sc = scaler {
            sc.reset = (frameIndex == 0)
            sc.jitterOffsetX = -jx
            sc.jitterOffsetY = -jy
            sc.encode(commandBuffer: cb)
        }

        // Composite & tone-map to drawable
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
        prevTime = Double(t)
        frameIndex &+= 1
        fpsFrames += 1
        // Primary ray + shadow ray + reflection ray + secondary shadow ray (~3.2 rays/px when RT effects ON, 1 ray/px when OFF)
        let avgRaysPerPixel: Double = rtEffectsEnabled ? 3.2 : 1.0
        raysAccum += Double(rW * rH) * avgRaysPerPixel

        let elapsed = now - fpsAccumStart
        if elapsed >= 0.35 {
            let fps = Double(fpsFrames) / elapsed
            let mrays = (raysAccum / elapsed) / 1_000_000.0
            let resTag: String = isNativeMode ? "1440×810 Native" : "480×270 → 1440×810 (3×)"
            let dlssTag: String = isNativeMode
                ? (isVietnamese ? "DLSS Tắt" : "DLSS Off")
                : scalerClassName
            let rtTag: String = usingBVHRayTracing
                ? (rtEffectsEnabled ? String(format: "BVH RT %.1f MRays/s", mrays) : String(format: "BVH Primary %.1f MRays/s", mrays))
                : "Analytic Fallback"
            statusLabel?.stringValue = String(format: "%@  ·  %@  ·  %.0f FPS  ·  %@", dlssTag, rtTag, fps, resTag)
            fpsFrames = 0
            raysAccum = 0
            fpsAccumStart = now
        }
    }

    // MARK: - Math & Procedural Triangle Meshes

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
        var vertices: [SIMD3<Float>]
        var normals: [TriVertexNormals]
    }

    private static func makeFloorMesh(halfSize s: Float) -> MeshData {
        let verts: [SIMD3<Float>] = [
            SIMD3(-s, 0, -s), SIMD3(s, 0, -s), SIMD3(s, 0, s),
            SIMD3(-s, 0, -s), SIMD3(s, 0, s), SIMD3(-s, 0, s)
        ]
        let up = SIMD4<Float>(0, 1, 0, 0)
        return MeshData(vertices: verts, normals: [
            TriVertexNormals(n0: up, n1: up, n2: up),
            TriVertexNormals(n0: up, n1: up, n2: up)
        ])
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

        var verts: [SIMD3<Float>] = []
        var norms: [TriVertexNormals] = []
        verts.reserveCapacity(tris.count * 3)
        norms.reserveCapacity(tris.count)
        for (a, b, c) in tris {
            verts.append(a * radius)
            verts.append(b * radius)
            verts.append(c * radius)
            norms.append(TriVertexNormals(
                n0: SIMD4<Float>(a, 0),
                n1: SIMD4<Float>(b, 0),
                n2: SIMD4<Float>(c, 0)
            ))
        }
        return MeshData(vertices: verts, normals: norms)
    }

    private static func makeCubeMesh(halfExtent s: Float) -> MeshData {
        let faces: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (SIMD3(-s, -s, s), SIMD3(s, -s, s), SIMD3(s, s, s), SIMD3(-s, s, s), SIMD3(0, 0, 1)),
            (SIMD3(s, -s, -s), SIMD3(-s, -s, -s), SIMD3(-s, s, -s), SIMD3(s, s, -s), SIMD3(0, 0, -1)),
            (SIMD3(-s, s, s), SIMD3(s, s, s), SIMD3(s, s, -s), SIMD3(-s, s, -s), SIMD3(0, 1, 0)),
            (SIMD3(-s, -s, -s), SIMD3(s, -s, -s), SIMD3(s, -s, s), SIMD3(-s, -s, s), SIMD3(0, -1, 0)),
            (SIMD3(s, -s, s), SIMD3(s, -s, -s), SIMD3(s, s, -s), SIMD3(s, s, s), SIMD3(1, 0, 0)),
            (SIMD3(-s, -s, -s), SIMD3(-s, -s, s), SIMD3(-s, s, s), SIMD3(-s, s, -s), SIMD3(-1, 0, 0))
        ]
        var verts: [SIMD3<Float>] = []
        var norms: [TriVertexNormals] = []
        for (a, b, c, d, n) in faces {
            let n4 = SIMD4<Float>(n, 0)
            verts.append(contentsOf: [a, b, c, a, c, d])
            norms.append(TriVertexNormals(n0: n4, n1: n4, n2: n4))
            norms.append(TriVertexNormals(n0: n4, n1: n4, n2: n4))
        }
        return MeshData(vertices: verts, normals: norms)
    }

    private static func makeOctahedronMesh(radius r: Float, heightScale h: Float) -> MeshData {
        let top = SIMD3<Float>(0, r * h, 0)
        let bot = SIMD3<Float>(0, -r * h, 0)
        let p0 = SIMD3<Float>(r, 0, 0)
        let p1 = SIMD3<Float>(0, 0, r)
        let p2 = SIMD3<Float>(-r, 0, 0)
        let p3 = SIMD3<Float>(0, 0, -r)

        let rawTris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (top, p0, p1), (top, p1, p2), (top, p2, p3), (top, p3, p0),
            (bot, p1, p0), (bot, p2, p1), (bot, p3, p2), (bot, p0, p3)
        ]
        var verts: [SIMD3<Float>] = []
        var norms: [TriVertexNormals] = []
        for (a, b, c) in rawTris {
            let n = simd_normalize(simd_cross(b - a, c - a))
            let n4 = SIMD4<Float>(n, 0)
            verts.append(contentsOf: [a, b, c])
            norms.append(TriVertexNormals(n0: n4, n1: n4, n2: n4))
        }
        return MeshData(vertices: verts, normals: norms)
    }

    // MARK: - Metal Shaders (Real BVH Ray Tracing + Fallback + Split-Screen Blit)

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
        float4 prevCamPos;
        float4 lightPos;
        int viewMode;
        int rtEffects;
        float splitX;
        float pad;
    };

    static float3 sampleSky(float3 rd, float3 lightDir) {
        float h = clamp(rd.y * 1.45f + 0.18f, 0.0f, 1.0f);
        float3 col = mix(float3(0.035f, 0.048f, 0.068f), float3(0.10f, 0.15f, 0.21f), h);
        // Subtle architectural studio horizon light strips (great mirror reflection cue!)
        float strip1 = smoothstep(0.045f, 0.0f, abs(rd.y - 0.34f)) * smoothstep(0.25f, 0.9f, abs(rd.x));
        float strip2 = smoothstep(0.025f, 0.0f, abs(rd.y - 0.16f));
        col += float3(0.55f, 0.72f, 0.90f) * strip1 * 0.45f;
        col += float3(0.46f, 0.78f, 0.06f) * strip2 * 0.32f;
        float sun = pow(max(dot(rd, lightDir), 0.0f), 96.0f);
        col += float3(1.15f, 1.12f, 0.98f) * sun * 1.6f;
        return col;
    }

    static void evaluateMaterial(
        uint matId,
        float3 worldPos,
        float3 localPos,
        float3 localN,
        float t,
        thread float3 &albedo,
        thread float &reflectivity,
        thread float &shininess,
        thread float3 &emissive)
    {
        emissive = float3(0.0f);
        if (matId == 0u) {
            // Studio tiled dark floor with NVIDIA green precision grid lines
            float2 gp = worldPos.xz;
            int cx = int(floor(gp.x * 1.5f));
            int cz = int(floor(gp.y * 1.5f));
            float chk = float((cx ^ cz) & 1);
            float2 f = fract(gp * 1.5f);
            float thin = step(0.955f, max(f.x, f.y));
            float distFade = exp(-length(worldPos.xz) * 0.085f);
            albedo = mix(float3(0.075f, 0.088f, 0.105f), float3(0.22f, 0.25f, 0.29f), chk * 0.72f);
            albedo = mix(albedo, float3(0.46f, 0.78f, 0.05f), thin * 0.65f * distFade);
            emissive = float3(0.46f, 0.78f, 0.05f) * thin * 0.14f * distFade;
            reflectivity = mix(0.26f, 0.48f, chk) * distFade;
            shininess = 56.0f;
        } else if (matId == 1u) {
            // Center geodesic titanium-chrome sphere with fine glowing meridian rings
            float ang = atan2(localN.z, localN.x);
            float lat = asin(clamp(localN.y, -1.0f, 1.0f));
            float bands = step(0.0f, sin(ang * 14.0f) * sin(lat * 18.0f));
            float eq = smoothstep(0.055f, 0.01f, abs(localN.y));
            albedo = mix(float3(0.14f, 0.16f, 0.20f), float3(0.76f, 0.80f, 0.85f), bands * 0.72f);
            albedo = mix(albedo, float3(0.46f, 0.78f, 0.05f), eq);
            emissive = float3(0.46f, 0.78f, 0.05f) * eq * 0.55f;
            reflectivity = 0.74f;
            shininess = 96.0f;
        } else if (matId == 2u) {
            // Orbiting brushed obsidian & gold-trimmed cube
            float3 a = abs(localPos);
            float edge = step(0.305f, max(min(a.x, a.y), max(min(a.y, a.z), min(a.z, a.x))));
            albedo = mix(float3(0.12f, 0.13f, 0.16f), float3(0.95f, 0.74f, 0.26f), edge);
            emissive = float3(0.95f, 0.68f, 0.18f) * edge * 0.28f;
            reflectivity = mix(0.62f, 0.82f, edge);
            shininess = 84.0f;
        } else {
            // Orbiting faceted NVIDIA emerald crystal diamond
            albedo = float3(0.26f, 0.78f, 0.16f);
            emissive = float3(0.16f, 0.50f, 0.04f) * (0.35f + 0.15f * sin(t * 3.0f));
            reflectivity = 0.80f;
            shininess = 128.0f;
        }
    }

    static float3 shadeHit(
        float3 hitPos,
        float3 rd,
        float3 worldN,
        float3 localPos,
        float3 localN,
        uint matId,
        float t,
        float3 lightPos,
        float shadowFactor,
        thread float &outReflectivity)
    {
        float3 albedo, emissive;
        float refl, shin;
        evaluateMaterial(matId, hitPos, localPos, localN, t, albedo, refl, shin, emissive);
        outReflectivity = refl;

        float3 toLight = lightPos - hitPos;
        float lightDist = length(toLight);
        float3 L = toLight / max(lightDist, 1e-4f);
        float NdotL = max(dot(worldN, L), 0.0f);
        float3 H = normalize(L - rd);
        float spec = pow(max(dot(worldN, H), 0.0f), shin);
        float3 ambient = albedo * float3(0.16f, 0.19f, 0.23f);
        float3 direct = (albedo * NdotL + float3(0.95f, 0.98f, 1.0f) * spec * 0.65f) * shadowFactor * 1.15f;
        return ambient + direct + emissive;
    }

    kernel void trace_rt_scene(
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

        float2 uvUnj = (float2(gid) + 0.5f) / u.renderSize;
        float2 uv = (float2(gid) + 0.5f + u.jitter) / u.renderSize;
        float2 ndc = float2(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f);

        float3 ro = u.camPos.xyz;
        float3 rd = normalize(float3(ndc.x * 1.48f, ndc.y * 0.83f - 0.16f, 1.68f));
        float3 lightDirSky = normalize(u.lightPos.xyz);

        ray r;
        r.origin = ro;
        r.direction = rd;
        r.min_distance = 0.002f;
        r.max_distance = 60.0f;

        intersector<triangle_data, instancing> inter;
        auto res = inter.intersect(r, args.accel, 0xff);

        if (res.type != intersection_type::triangle) {
            float3 sky = sampleSky(rd, lightDirSky);
            colorTex.write(half4(half3(sky), 1.0h), gid);
            depthTex.write(1.0f, gid);
            motionTex.write(half4(0.0h), gid);
            return;
        }

        uint iid = min(res.instance_id, 3u);
        InstanceMeta inst = instances[iid];
        TriVertexNormals tn = triNormals[inst.triOffset + res.primitive_id];
        float2 b = res.triangle_barycentric_coord;
        float w0 = 1.0f - b.x - b.y;
        float3 localN = normalize(tn.n0.xyz * w0 + tn.n1.xyz * b.x + tn.n2.xyz * b.y);
        float3 worldN = normalize((inst.normalMat * float4(localN, 0.0f)).xyz);
        if (dot(worldN, rd) > 0.0f) worldN = -worldN;

        float3 hitPos = ro + rd * res.distance;
        float3 localPos = (inst.invCurModel * float4(hitPos, 1.0f)).xyz;

        // Real RT shadow ray
        float shadow = 1.0f;
        if (u.rtEffects != 0) {
            float3 toL = u.lightPos.xyz - hitPos;
            float lDist = length(toL);
            ray sr;
            sr.origin = hitPos + worldN * 0.006f;
            sr.direction = toL / max(lDist, 1e-4f);
            sr.min_distance = 0.002f;
            sr.max_distance = max(lDist - 0.02f, 0.01f);
            intersector<triangle_data, instancing> shadowInter;
            shadowInter.accept_any_intersection(true);
            auto sres = shadowInter.intersect(sr, args.accel, 0xff);
            if (sres.type == intersection_type::triangle) {
                shadow = 0.14f;
            }
        }

        float reflStrength = 0.0f;
        float3 col = shadeHit(hitPos, rd, worldN, localPos, localN, inst.materialId, u.time, u.lightPos.xyz, shadow, reflStrength);

        // Real RT multi-bounce reflection ray
        if (u.rtEffects != 0 && reflStrength > 0.02f) {
            float3 reflDir = reflect(rd, worldN);
            ray rr;
            rr.origin = hitPos + worldN * 0.006f;
            rr.direction = reflDir;
            rr.min_distance = 0.002f;
            rr.max_distance = 55.0f;

            auto rres = inter.intersect(rr, args.accel, 0xff);
            float3 reflCol;
            if (rres.type == intersection_type::triangle) {
                uint riid = min(rres.instance_id, 3u);
                InstanceMeta rinst = instances[riid];
                TriVertexNormals rtn = triNormals[rinst.triOffset + rres.primitive_id];
                float2 rb = rres.triangle_barycentric_coord;
                float rw0 = 1.0f - rb.x - rb.y;
                float3 rLocalN = normalize(rtn.n0.xyz * rw0 + rtn.n1.xyz * rb.x + rtn.n2.xyz * rb.y);
                float3 rWorldN = normalize((rinst.normalMat * float4(rLocalN, 0.0f)).xyz);
                if (dot(rWorldN, reflDir) > 0.0f) rWorldN = -rWorldN;
                float3 rHitPos = rr.origin + reflDir * rres.distance;
                float3 rLocalPos = (rinst.invCurModel * float4(rHitPos, 1.0f)).xyz;

                // Secondary shadow ray inside reflection
                float rShadow = 1.0f;
                float3 rToL = u.lightPos.xyz - rHitPos;
                float rLDist = length(rToL);
                ray rsr;
                rsr.origin = rHitPos + rWorldN * 0.006f;
                rsr.direction = rToL / max(rLDist, 1e-4f);
                rsr.min_distance = 0.002f;
                rsr.max_distance = max(rLDist - 0.02f, 0.01f);
                intersector<triangle_data, instancing> shadowInter2;
                shadowInter2.accept_any_intersection(true);
                auto rsres = shadowInter2.intersect(rsr, args.accel, 0xff);
                if (rsres.type == intersection_type::triangle) {
                    rShadow = 0.18f;
                }

                float bounce2Refl = 0.0f;
                reflCol = shadeHit(rHitPos, reflDir, rWorldN, rLocalPos, rLocalN, rinst.materialId, u.time, u.lightPos.xyz, rShadow, bounce2Refl);
                float3 sky2 = sampleSky(reflect(reflDir, rWorldN), lightDirSky);
                reflCol = mix(reflCol, sky2, bounce2Refl * 0.42f);
                float rFog = exp(-rres.distance * 0.045f);
                reflCol = mix(sampleSky(reflDir, lightDirSky), reflCol, rFog);
            } else {
                reflCol = sampleSky(reflDir, lightDirSky);
            }

            float NdotV = max(dot(worldN, -rd), 0.0f);
            float fresnel = reflStrength + (1.0f - reflStrength) * pow(1.0f - NdotV, 4.0f) * 0.65f;
            col = mix(col, reflCol, clamp(fresnel, 0.0f, 0.92f));
        }

        // Distance atmospheric fog to match sky seamlessly
        float fog = exp(-res.distance * 0.042f);
        col = mix(sampleSky(rd, lightDirSky), col, fog);

        // Exact per-object screen-space motion vector for zero-ghosting DLSS 4
        float3 prevWpos = (inst.prevModel * float4(localPos, 1.0f)).xyz;
        float3 d = prevWpos - u.prevCamPos.xyz;
        float2 mv = float2(0.0f);
        if (d.z > 0.1f) {
            float pnx = (d.x / d.z) * (1.68f / 1.48f);
            float pny = ((d.y / d.z) + 0.16f) / 0.83f;
            float2 prevUv = float2((pnx + 1.0f) * 0.5f, (1.0f - pny) * 0.5f);
            mv = (prevUv - uvUnj) * u.renderSize;
        }

        colorTex.write(half4(half3(col), 1.0h), gid);
        depthTex.write(clamp(res.distance / 60.0f, 0.001f, 0.999f), gid);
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
        float4 prevCamPos;
        float4 lightPos;
        int viewMode;
        int rtEffects;
        float splitX;
        float pad;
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
        float2 ndc = float2(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f);
        float3 ro = u.camPos.xyz;
        float3 rd = normalize(float3(ndc.x * 1.48f, ndc.y * 0.83f - 0.16f, 1.68f));
        float3 sc = float3(0.0f, 1.06f + sin(u.time * 1.45f) * 0.11f, 0.25f);
        float3 oc = ro - sc;
        float b = dot(oc, rd);
        float c = dot(oc, oc) - 0.88f * 0.88f;
        float h = b * b - c;
        float3 col = mix(float3(0.04f, 0.05f, 0.07f), float3(0.11f, 0.16f, 0.22f), clamp(rd.y * 1.5f + 0.2f, 0.0f, 1.0f));
        float depth = 1.0f;
        if (h > 0.0f) {
            float ts = -b - sqrt(h);
            if (ts > 0.05f) {
                float3 p = ro + rd * ts;
                float3 n = normalize(p - sc);
                float diff = max(dot(n, normalize(u.lightPos.xyz - p)), 0.1f);
                col = float3(0.46f, 0.78f, 0.06f) * diff + 0.15f;
                depth = clamp(ts / 60.0f, 0.001f, 0.999f);
            }
        }
        colorTex.write(half4(half3(col), 1.0h), gid);
        depthTex.write(depth, gid);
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

        float3 col = hiCol;
        if (u.viewMode == 3) {
            col = loCol;
        } else if (u.viewMode == 0) {
            col = (in.uv.x < u.splitX) ? hiCol : loCol;
            float line = smoothstep(0.0022f, 0.0005f, abs(in.uv.x - u.splitX));
            col = mix(col, float3(0.46f, 0.85f, 0.08f), line);
        }

        // ACES-like filmic tone map + sRGB gamma
        col = (col * (2.51f * col + 0.03f)) / (col * (2.43f * col + 0.59f) + 0.14f);
        col = pow(clamp(col, 0.0f, 1.0f), float3(1.0f / 2.2f));
        return float4(col, 1.0f);
    }
    """
}
