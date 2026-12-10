import Foundation
import Metal
import simd

enum GPUDemoMode: Int, CaseIterable, Sendable {
    case dlssSplit = 0
    case rtDlss = 1
    case rtNative = 2
    case rawLowRes = 3
}

enum GPUDemoScene: Int, CaseIterable, Sendable {
    case neoKyoto = 0
    case portAtrium = 1
}

struct TriVertexNormals {
    // .xyz = smooth vertex normal; .w = packed per-triangle material metadata
    // n0.w = subMaterialId, n1.w = variant/seed/hue, n2.w = emissive/roughness hint
    var n0: SIMD4<Float>
    var n1: SIMD4<Float>
    var n2: SIMD4<Float>
}

struct InstanceMeta {
    var curModel: simd_float4x4
    var invCurModel: simd_float4x4
    var prevModel: simd_float4x4
    var normalMat: simd_float4x4
    var triOffset: UInt32
    var materialId: UInt32
    var pad0: UInt32 = 0
    var pad1: UInt32 = 0
}

struct SceneUniforms {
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
    var carLightA: SIMD4<Float>
    var carLightB: SIMD4<Float>
    var heroCarPos: SIMD4<Float>
    var viewMode: Int32      // 0=split, 1=rt+dlss, 2=rt native, 3=raw low-res
    var rtEffects: Int32     // 1=full reflections+shadows, 0=primary only
    var splitX: Float
    var frameIndex: UInt32
}

struct CameraBasis {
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

struct RTMeshData {
    var vertices: [SIMD3<Float>] = []
    var normals: [TriVertexNormals] = []

    mutating func addTri(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        _ na: SIMD3<Float>,
        _ nb: SIMD3<Float>,
        _ nc: SIMD3<Float>,
        subMat: Float = 0,
        paramA: Float = 0,
        paramB: Float = 0
    ) {
        vertices.append(contentsOf: [a, b, c])
        normals.append(TriVertexNormals(
            n0: SIMD4(na, subMat),
            n1: SIMD4(nb, paramA),
            n2: SIMD4(nc, paramB)
        ))
    }

    mutating func addFlatQuad(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        _ d: SIMD3<Float>,
        subMat: Float = 0,
        paramA: Float = 0,
        paramB: Float = 0
    ) {
        let e1 = b - a
        let e2 = c - a
        let cross = simd_cross(e1, e2)
        let len = simd_length(cross)
        let n = len > 1e-6 ? (cross / len) : SIMD3<Float>(0, 1, 0)
        addTri(a, b, c, n, n, n, subMat: subMat, paramA: paramA, paramB: paramB)
        addTri(a, c, d, n, n, n, subMat: subMat, paramA: paramA, paramB: paramB)
    }

    mutating func addBox(
        min bMin: SIMD3<Float>,
        max bMax: SIMD3<Float>,
        subMat: Float = 0,
        paramA: Float = 0,
        paramB: Float = 0
    ) {
        let x0 = bMin.x, y0 = bMin.y, z0 = bMin.z
        let x1 = bMax.x, y1 = bMax.y, z1 = bMax.z
        // +Y top
        addFlatQuad(SIMD3(x0, y1, z0), SIMD3(x0, y1, z1), SIMD3(x1, y1, z1), SIMD3(x1, y1, z0), subMat: subMat, paramA: paramA, paramB: paramB)
        // -Y bottom
        addFlatQuad(SIMD3(x0, y0, z0), SIMD3(x1, y0, z0), SIMD3(x1, y0, z1), SIMD3(x0, y0, z1), subMat: subMat, paramA: paramA, paramB: paramB)
        // -Z front
        addFlatQuad(SIMD3(x0, y0, z0), SIMD3(x0, y1, z0), SIMD3(x1, y1, z0), SIMD3(x1, y0, z0), subMat: subMat, paramA: paramA, paramB: paramB)
        // +Z back
        addFlatQuad(SIMD3(x1, y0, z1), SIMD3(x1, y1, z1), SIMD3(x0, y1, z1), SIMD3(x0, y0, z1), subMat: subMat, paramA: paramA, paramB: paramB)
        // -X left
        addFlatQuad(SIMD3(x0, y0, z1), SIMD3(x0, y1, z1), SIMD3(x0, y1, z0), SIMD3(x0, y0, z0), subMat: subMat, paramA: paramA, paramB: paramB)
        // +X right
        addFlatQuad(SIMD3(x1, y0, z0), SIMD3(x1, y1, z0), SIMD3(x1, y1, z1), SIMD3(x1, y0, z1), subMat: subMat, paramA: paramA, paramB: paramB)
    }

    /// Extruded tapered/sloped prism defined by 8 corners (front quad fl/fr/tr/tl and back quad fl/fr/tr/tl)
    mutating func addHexahedron(
        fBL: SIMD3<Float>, fBR: SIMD3<Float>, fTR: SIMD3<Float>, fTL: SIMD3<Float>,
        bBL: SIMD3<Float>, bBR: SIMD3<Float>, bTR: SIMD3<Float>, bTL: SIMD3<Float>,
        subMat: Float,
        topSubMat: Float? = nil,
        frontSubMat: Float? = nil,
        backSubMat: Float? = nil,
        sideSubMat: Float? = nil,
        paramA: Float = 0,
        paramB: Float = 0
    ) {
        let sTop = topSubMat ?? subMat
        let sFront = frontSubMat ?? subMat
        let sBack = backSubMat ?? subMat
        let sSide = sideSubMat ?? subMat
        // Top
        addFlatQuad(fTL, bTL, bTR, fTR, subMat: sTop, paramA: paramA, paramB: paramB)
        // Bottom
        addFlatQuad(fBL, fBR, bBR, bBL, subMat: subMat, paramA: paramA, paramB: paramB)
        // Front (-Z)
        addFlatQuad(fBL, fTL, fTR, fBR, subMat: sFront, paramA: paramA, paramB: paramB)
        // Back (+Z)
        addFlatQuad(bBR, bTR, bTL, bBL, subMat: sBack, paramA: paramA, paramB: paramB)
        // Left (-X)
        addFlatQuad(bBL, bTL, fTL, fBL, subMat: sSide, paramA: paramA, paramB: paramB)
        // Right (+X)
        addFlatQuad(fBR, fTR, bTR, bBR, subMat: sSide, paramA: paramA, paramB: paramB)
    }

    mutating func addCylinderY(
        center: SIMD3<Float>,
        radius: Float,
        height: Float,
        segments: Int,
        subMat: Float = 0,
        paramA: Float = 0,
        paramB: Float = 0
    ) {
        let y0 = center.y
        let y1 = center.y + height
        for i in 0..<segments {
            let a0 = Float(i) / Float(segments) * Float.pi * 2.0
            let a1 = Float(i + 1) / Float(segments) * Float.pi * 2.0
            let n0 = SIMD3<Float>(cos(a0), 0, sin(a0))
            let n1 = SIMD3<Float>(cos(a1), 0, sin(a1))
            let p00 = SIMD3<Float>(center.x + n0.x * radius, y0, center.z + n0.z * radius)
            let p10 = SIMD3<Float>(center.x + n1.x * radius, y0, center.z + n1.z * radius)
            let p01 = SIMD3<Float>(center.x + n0.x * radius, y1, center.z + n0.z * radius)
            let p11 = SIMD3<Float>(center.x + n1.x * radius, y1, center.z + n1.z * radius)
            addTri(p00, p01, p11, n0, n0, n1, subMat: subMat, paramA: paramA, paramB: paramB)
            addTri(p00, p11, p10, n0, n1, n1, subMat: subMat, paramA: paramA, paramB: paramB)
        }
    }

    mutating func addWheelX(
        center: SIMD3<Float>,
        radius: Float,
        width: Float,
        segments: Int,
        tireMat: Float,
        rimMat: Float
    ) {
        let x0 = center.x - width * 0.5
        let x1 = center.x + width * 0.5
        let rimR = radius * 0.62
        let capPos = SIMD3<Float>(1, 0, 0)
        let capNeg = SIMD3<Float>(-1, 0, 0)
        for i in 0..<segments {
            let a0 = Float(i) / Float(segments) * Float.pi * 2.0
            let a1 = Float(i + 1) / Float(segments) * Float.pi * 2.0
            let c0 = cos(a0), s0 = sin(a0)
            let c1 = cos(a1), s1 = sin(a1)
            let n0 = SIMD3<Float>(0, s0, c0)
            let n1 = SIMD3<Float>(0, s1, c1)
            let t00 = SIMD3<Float>(x0, center.y + s0 * radius, center.z + c0 * radius)
            let t10 = SIMD3<Float>(x0, center.y + s1 * radius, center.z + c1 * radius)
            let t01 = SIMD3<Float>(x1, center.y + s0 * radius, center.z + c0 * radius)
            let t11 = SIMD3<Float>(x1, center.y + s1 * radius, center.z + c1 * radius)
            // Tread
            addTri(t00, t01, t11, n0, n0, n1, subMat: tireMat)
            addTri(t00, t11, t10, n0, n1, n1, subMat: tireMat)

            // Outer & inner glowing rim caps
            let r0_pos = SIMD3<Float>(x1 + 0.01, center.y + s0 * rimR, center.z + c0 * rimR)
            let r1_pos = SIMD3<Float>(x1 + 0.01, center.y + s1 * rimR, center.z + c1 * rimR)
            let hubPos = SIMD3<Float>(x1 + 0.02, center.y, center.z)
            addTri(hubPos, r0_pos, r1_pos, capPos, capPos, capPos, subMat: rimMat, paramA: 0.4)

            let r0_neg = SIMD3<Float>(x0 - 0.01, center.y + s0 * rimR, center.z + c0 * rimR)
            let r1_neg = SIMD3<Float>(x0 - 0.01, center.y + s1 * rimR, center.z + c1 * rimR)
            let hubNeg = SIMD3<Float>(x0 - 0.02, center.y, center.z)
            addTri(hubNeg, r1_neg, r0_neg, capNeg, capNeg, capNeg, subMat: rimMat, paramA: 0.4)
        }
    }
}

enum RTMath {
    static func halton(_ idx: UInt32, base: UInt32) -> Float {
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

    static func makeTranslation(_ v: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(v.x, v.y, v.z, 1)
        )
    }

    static func makeRotationX(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, c, s, 0),
            SIMD4<Float>(0, -s, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    static func makeRotationY(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(c, 0, -s, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(s, 0, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    static func makeRotationZ(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(c, s, 0, 0),
            SIMD4<Float>(-s, c, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    static func packed4x3(from m: simd_float4x4) -> MTLPackedFloat4x3 {
        MTLPackedFloat4x3(columns: (
            MTLPackedFloat3Make(m.columns.0.x, m.columns.0.y, m.columns.0.z),
            MTLPackedFloat3Make(m.columns.1.x, m.columns.1.y, m.columns.1.z),
            MTLPackedFloat3Make(m.columns.2.x, m.columns.2.y, m.columns.2.z),
            MTLPackedFloat3Make(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        ))
    }
}

// MARK: - Neo-Kyoto Rain RTX (AAA Cyberpunk Night Boulevard Game Scene)
// Sub-material codes encoded in TriVertexNormals.n0.w:
//   0 = Wet rain-slicked asphalt boulevard (puddles + animated raindrop ripples + crosswalk + yellow dividers)
//   1 = Wet concrete sidewalks, curbs, storm drains
//   2 = Megacity skyscraper facade (procedural parallax lit interior windows + concrete ribs)
//   3 = Glowing Electric Cyan neon sign / holographic lettering
//   4 = Glowing Hot Magenta / Cyberpunk Pink neon sign
//   5 = Glowing NVIDIA Emerald Green neon / holographic accents
//   6 = Glowing Warm Tokyo Amber / Streetlamp emitter / Ramen storefront glow
//   7 = Dark gunmetal structural steel, trusses, lamp poles, tires, splitters, AC units
//   8 = Sculpted metallic Cyber-Supercar paint (per-instance color via InstanceMeta.materialId)
//   9 = Reflective tinted automotive glass & storefront display glass
//  10 = Blazing LED Car Headlights / Searchlight emitter
//  11 = Full-width Crimson-Red LED Taillight bar / Aviation beacon
//  12 = Giant Animated Holographic Skybridge Billboard screen
//  13 = Illuminated Monorail passenger windows & cyber-trim

enum NeoKyotoSceneBuilder {
    static let instanceCount = 9

    /// Returns 7 BLAS meshes + mapping from each of the 9 TLAS instances to its BLAS index:
    ///   0: Wet Boulevard & Sidewalks
    ///   1: Megacity Skyscrapers & Storefronts
    ///   2: Overhead Skybridges & Holographic Billboard
    ///   3: Streetlamps & 3D Neon Signs
    ///   4: Hero Ferrari 458 Italia (242k real tris, CC BY 4.0)
    ///   5, 6, 7: Live Traffic Khronos Concept Hypercars (165k real tris instanced 3x, CC BY 4.0)
    ///   8: Overhead Illuminated Cyber-Monorail Train
    static func buildMeshes() -> (blasMeshes: [RTMeshData], instanceBlasIndices: [Int]) {
        let road = makeBoulevardAndSidewalks()           // BLAS 0 -> Instance 0
        let city = makeMegacitySkyscrapers()             // BLAS 1 -> Instance 1
        let bridges = makeSkybridgesAndMonolith()        // BLAS 2 -> Instance 2
        let streetProps = makeStreetlampsAndNeonSigns()  // BLAS 3 -> Instance 3
        let ferrari = NVMeshLoader.loadBundledMesh(named: "ferrari_458") ?? makeCyberSupercarMesh()   // BLAS 4 -> Instance 4
        let concept = NVMeshLoader.loadBundledMesh(named: "car_concept") ?? makeCyberSupercarMesh()   // BLAS 5 -> Instances 5, 6, 7
        let monorail = makeMonorailTrainMesh()           // BLAS 6 -> Instance 8

        return (
            blasMeshes: [road, city, bridges, streetProps, ferrari, concept, monorail],
            instanceBlasIndices: [0, 1, 2, 3, 4, 5, 5, 5, 6]
        )
    }

    // MARK: - Instance Animation & Game Camera

    struct DynamicFrameState {
        var models: [simd_float4x4]
        var spinnerPos: SIMD3<Float>
        var carLightA: SIMD4<Float>
        var carLightB: SIMD4<Float>
        var heroCarPos: SIMD4<Float>
    }

    static func computeDynamicState(t: Float) -> DynamicFrameState {
        let id = matrix_identity_float4x4

        // Hero Ferrari 458 Italia (Instance 4): commanding 3/4 stance in right lane near illuminated crosswalk
        let heroYaw: Float = -0.18
        let heroBob: Float = sin(t * 2.2) * 0.004
        let heroPos = SIMD3<Float>(1.65, heroBob, 4.4)
        let heroM = RTMath.makeTranslation(heroPos) * RTMath.makeRotationY(heroYaw)

        // Oncoming Concept Hypercar #1 (Instance 5): fast left lane (-Z direction, headlights sweeping toward camera!)
        let span: Float = 86.0
        let z1 = 56.0 - (t * 14.0).truncatingRemainder(dividingBy: span)
        let car1Pos = SIMD3<Float>(-3.20, 0.0, z1)
        let car1M = RTMath.makeTranslation(car1Pos) * RTMath.makeRotationY(Float.pi)

        // Oncoming Concept Hypercar #2 (Instance 6): staggered 43m behind Car #1
        let z2 = 56.0 - ((t * 14.0 + 43.0).truncatingRemainder(dividingBy: span))
        let car2Pos = SIMD3<Float>(-3.20, 0.0, z2)
        let car2M = RTMath.makeTranslation(car2Pos) * RTMath.makeRotationY(Float.pi)

        // Center-lane Fast Passing Concept Hypercar #3 (Instance 7): speeding forward (+Z) past our Ferrari!
        let z3 = -24.0 + (t * 11.5).truncatingRemainder(dividingBy: span)
        let car3Pos = SIMD3<Float>(-0.72, 0.0, z3)
        let car3M = RTMath.makeTranslation(car3Pos)

        // Overhead Cyber-Monorail Train (Instance 8): gliding smoothly across the skybridge at z = +18.2
        let monoX = -32.0 + (t * 7.2).truncatingRemainder(dividingBy: 64.0)
        let monoPos = SIMD3<Float>(monoX, 8.55, 18.2)
        let monoM = RTMath.makeTranslation(monoPos)

        // Soft ambient overhead cyan/emerald street accent tracking the monorail above the intersection
        let skyAccentPos = SIMD3<Float>(min(max(monoX, -9.0), 9.0), 7.6, 17.5)

        return DynamicFrameState(
            models: [id, id, id, id, heroM, car1M, car2M, car3M, monoM],
            spinnerPos: skyAccentPos,
            carLightA: SIMD4<Float>(car1Pos.x, 0.65, car1Pos.z - 2.15, 1.0),
            carLightB: SIMD4<Float>(car2Pos.x, 0.65, car2Pos.z - 2.15, 1.0),
            heroCarPos: SIMD4<Float>(heroPos.x, heroPos.y, heroPos.z, heroYaw)
        )
    }

    static func computeCamera(
        t: Float,
        benchmarkActive: Bool,
        benchmarkDuration: Double,
        userOrbitActive: Bool,
        userYaw: Float,
        userPitch: Float,
        userDistance: Float,
        mode: GPUDemoMode
    ) -> CameraBasis {
        let heroAnchor = SIMD3<Float>(1.55, 0.72, 4.4)
        if userOrbitActive && !benchmarkActive && mode != .dlssSplit {
            let dist = max(2.8, min(userDistance * 1.15, 13.0))
            let x = heroAnchor.x + sin(userYaw) * cos(userPitch) * dist
            let y = max(0.45, heroAnchor.y + sin(userPitch) * dist)
            let z = heroAnchor.z - cos(userYaw) * cos(userPitch) * dist
            return CameraBasis.lookAt(eye: SIMD3<Float>(x, y, z), target: heroAnchor + SIMD3<Float>(-0.25, 0.15, 0.4))
        }

        // Photorealistic automotive showcase / Gran Turismo & Need for Speed cinematic orbit:
        // Low mirror-puddle rear-3/4 glide showcasing Ferrari 458 curves & taillights ->
        // sweeping around the sleek driver-side fender & alloy wheels as oncoming hypercar headlights flash past ->
        // rising into a dramatic neon street-canyon vista toward the skybridge & monorail!
        let u: Float = benchmarkActive
            ? (t / Float(benchmarkDuration))
            : ((t * 0.048).truncatingRemainder(dividingBy: 1.0))
        let theta = u * Float.pi * 2.0

        let eyeX = -0.35 + sin(theta) * 2.95 + sin(theta * 2.0) * 0.40
        let eyeY = 1.08 + 0.82 * pow(0.5 - 0.5 * cos(theta), 1.5) + 0.18 * sin(theta * 2.0)
        let eyeZ = -1.65 + sin(theta * 0.5) * 3.85 - cos(theta) * 1.35

        let targetX = 0.85 + sin(theta) * 0.55
        let targetY = 0.92 + 0.95 * pow(0.5 - 0.5 * cos(theta), 1.8)
        let targetZ = 6.8 + sin(theta * 0.5) * 6.5

        return CameraBasis.lookAt(
            eye: SIMD3<Float>(eyeX, max(0.58, eyeY), eyeZ),
            target: SIMD3<Float>(targetX, targetY, targetZ)
        )
    }

    // MARK: - Procedural Game World Geometry Builders

    private static func makeBoulevardAndSidewalks() -> RTMeshData {
        var m = RTMeshData()
        // Wet asphalt boulevard (x: -5.6..+5.6, z: -30..+78)
        m.addFlatQuad(
            SIMD3(-5.6, 0.0, -30.0),
            SIMD3(-5.6, 0.0, 78.0),
            SIMD3(5.6, 0.0, 78.0),
            SIMD3(5.6, 0.0, -30.0),
            subMat: 0
        )
        // Left raised sidewalk + curb step
        m.addBox(min: SIMD3(-11.0, -0.05, -30.0), max: SIMD3(-5.6, 0.22, 78.0), subMat: 1)
        // Right raised sidewalk + curb step
        m.addBox(min: SIMD3(5.6, -0.05, -30.0), max: SIMD3(11.0, 0.22, 78.0), subMat: 1)
        // Storm drain grates along both gutters
        for i in 0..<8 {
            let z = -12.0 + Float(i) * 11.0
            m.addBox(min: SIMD3(-5.55, 0.005, z - 0.45), max: SIMD3(-5.05, 0.025, z + 0.45), subMat: 7)
            m.addBox(min: SIMD3(5.05, 0.005, z - 0.45), max: SIMD3(5.55, 0.025, z + 0.45), subMat: 7)
        }
        return m
    }

    private static func makeMegacitySkyscrapers() -> RTMeshData {
        var m = RTMeshData()

        struct TowerSpec {
            let side: Float     // -1 left, +1 right
            let z0: Float
            let z1: Float
            let width: Float
            let height: Float
            let seed: Float
            let shopGlowMat: Float
            let crownMat: Float
        }

        let towers: [TowerSpec] = [
            // Left street canyon (7 stepped skyscrapers)
            TowerSpec(side: -1, z0: -22.0, z1: -10.5, width: 7.5, height: 22.0, seed: 1.1, shopGlowMat: 6, crownMat: 3),
            TowerSpec(side: -1, z0: -9.8,  z1: 2.2,   width: 8.0, height: 28.0, seed: 2.3, shopGlowMat: 3, crownMat: 4),
            TowerSpec(side: -1, z0: 2.9,   z1: 14.2,  width: 8.5, height: 34.0, seed: 3.7, shopGlowMat: 6, crownMat: 5),
            TowerSpec(side: -1, z0: 15.0,  z1: 26.8,  width: 8.5, height: 31.0, seed: 4.9, shopGlowMat: 4, crownMat: 3),
            TowerSpec(side: -1, z0: 27.6,  z1: 40.5,  width: 9.0, height: 38.0, seed: 6.2, shopGlowMat: 3, crownMat: 4),
            TowerSpec(side: -1, z0: 41.4,  z1: 56.0,  width: 9.5, height: 42.0, seed: 7.5, shopGlowMat: 5, crownMat: 3),
            TowerSpec(side: -1, z0: 56.8,  z1: 72.0,  width: 10.0, height: 36.0, seed: 8.8, shopGlowMat: 6, crownMat: 5),
            // Right street canyon (7 stepped skyscrapers)
            TowerSpec(side: 1,  z0: -22.0, z1: -9.5,  width: 7.5, height: 24.0, seed: 1.7, shopGlowMat: 4, crownMat: 5),
            TowerSpec(side: 1,  z0: -8.8,  z1: 3.4,   width: 8.2, height: 30.0, seed: 2.9, shopGlowMat: 6, crownMat: 3),
            TowerSpec(side: 1,  z0: 4.1,   z1: 15.6,  width: 8.6, height: 36.0, seed: 4.1, shopGlowMat: 3, crownMat: 4),
            TowerSpec(side: 1,  z0: 16.4,  z1: 28.5,  width: 8.5, height: 29.0, seed: 5.4, shopGlowMat: 6, crownMat: 5),
            TowerSpec(side: 1,  z0: 29.3,  z1: 42.2,  width: 9.0, height: 40.0, seed: 6.8, shopGlowMat: 4, crownMat: 3),
            TowerSpec(side: 1,  z0: 43.0,  z1: 57.0,  width: 9.5, height: 35.0, seed: 8.1, shopGlowMat: 3, crownMat: 4),
            TowerSpec(side: 1,  z0: 57.8,  z1: 72.0,  width: 10.0, height: 44.0, seed: 9.3, shopGlowMat: 5, crownMat: 6)
        ]

        for tw in towers {
            let xNear: Float = tw.side * 7.65
            let xFar: Float = tw.side * (7.65 + tw.width)
            let xMin = min(xNear, xFar)
            let xMax = max(xNear, xFar)
            let midZ = (tw.z0 + tw.z1) * 0.5

            // Main skyscraper body with parallax interior windows (subMat 2)
            m.addBox(min: SIMD3(xMin, 0.22, tw.z0), max: SIMD3(xMax, tw.height, tw.z1), subMat: 2, paramA: tw.seed)

            // Stepped upper penthouse setback (adds realistic AAA skyline silhouette)
            let setZ0 = tw.z0 + 1.6
            let setZ1 = tw.z1 - 1.6
            let setXNear = tw.side * 8.45
            let setXMin = min(setXNear, xFar)
            let setXMax = max(setXNear, xFar)
            m.addBox(min: SIMD3(setXMin, tw.height, setZ0), max: SIMD3(setXMax, tw.height + 5.5, setZ1), subMat: 2, paramA: tw.seed + 3.1)

            // Luminous architectural crown strip near rooftop
            let stripX0 = tw.side < 0 ? (xNear - 0.12) : (xNear - 0.16)
            let stripX1 = tw.side < 0 ? (xNear + 0.16) : (xNear + 0.12)
            m.addBox(
                min: SIMD3(stripX0, tw.height - 0.65, tw.z0 + 0.3),
                max: SIMD3(stripX1, tw.height - 0.25, tw.z1 - 0.3),
                subMat: tw.crownMat,
                paramA: tw.seed,
                paramB: 1.4
            )

            // Horizontal dark steel balcony/cornice ledges every 6m
            var ledgeY: Float = 4.2
            while ledgeY < min(tw.height - 2.0, 22.0) {
                let lx0 = tw.side < 0 ? (xNear - 0.2) : (xNear - 0.45)
                let lx1 = tw.side < 0 ? (xNear + 0.45) : (xNear + 0.2)
                m.addBox(min: SIMD3(lx0, ledgeY, tw.z0 - 0.08), max: SIMD3(lx1, ledgeY + 0.26, tw.z1 + 0.08), subMat: 7)
                ledgeY += 6.2
            }

            // Ground-floor recessed reflective storefront glass + interior warm/neon shop bay!
            let shopX0 = tw.side < 0 ? (xNear - 0.10) : (xNear - 0.14)
            let shopX1 = tw.side < 0 ? (xNear + 0.14) : (xNear + 0.10)
            m.addBox(min: SIMD3(shopX0, 0.45, tw.z0 + 1.0), max: SIMD3(shopX1, 3.25, tw.z1 - 1.0), subMat: 9, paramA: tw.shopGlowMat, paramB: tw.seed)

            // Cantilevered steel & neon rain awning over the sidewalk storefront
            let awnX0 = tw.side < 0 ? xNear : (xNear - 1.55)
            let awnX1 = tw.side < 0 ? (xNear + 1.55) : xNear
            m.addBox(min: SIMD3(awnX0, 3.45, tw.z0 + 0.5), max: SIMD3(awnX1, 3.68, tw.z1 - 0.5), subMat: 7)
            // Glowing neon trim strip along awning lip
            let lipX0 = tw.side < 0 ? (awnX1 - 0.08) : awnX0
            let lipX1 = tw.side < 0 ? awnX1 : (awnX0 + 0.08)
            m.addBox(min: SIMD3(lipX0, 3.44, tw.z0 + 0.7), max: SIMD3(lipX1, 3.55, tw.z1 - 0.7), subMat: tw.shopGlowMat, paramA: tw.seed, paramB: 1.5)

            // Rooftop spire antenna & blinking red beacon
            let antX = tw.side * 9.8
            m.addCylinderY(center: SIMD3(antX, tw.height + 5.5, midZ), radius: 0.10, height: 6.5, segments: 6, subMat: 7)
            m.addBox(
                min: SIMD3(antX - 0.18, tw.height + 11.8, midZ - 0.18),
                max: SIMD3(antX + 0.18, tw.height + 12.2, midZ + 0.18),
                subMat: 11,
                paramA: tw.seed
            )
        }

        // Massive Distant Megastructure Monolith Tower closing the far end of the boulevard (z = 74..94)
        m.addBox(min: SIMD3(-15.5, 0.0, 74.0), max: SIMD3(15.5, 58.0, 92.0), subMat: 2, paramA: 12.7)
        m.addBox(min: SIMD3(-9.5, 58.0, 76.5), max: SIMD3(9.5, 76.0, 89.5), subMat: 2, paramA: 14.2)
        // Twin dramatic vertical emerald & cyan light pillars running up the distant monolith
        m.addBox(min: SIMD3(-4.2, 1.5, 73.6), max: SIMD3(-3.4, 56.0, 74.1), subMat: 5, paramA: 1.0, paramB: 1.8)
        m.addBox(min: SIMD3(3.4, 1.5, 73.6), max: SIMD3(4.2, 56.0, 74.1), subMat: 3, paramA: 2.0, paramB: 1.8)
        m.addBox(min: SIMD3(-10.0, 26.0, 73.6), max: SIMD3(10.0, 26.9, 74.1), subMat: 4, paramA: 3.0, paramB: 1.8)
        m.addBox(min: SIMD3(-7.0, 44.0, 73.6), max: SIMD3(7.0, 44.8, 74.1), subMat: 5, paramA: 4.0, paramB: 1.8)

        return m
    }

    private static func makeSkybridgesAndMonolith() -> RTMeshData {
        var m = RTMeshData()

        // Primary Overhead Monorail / Pedestrian Skybridge spanning the boulevard at z = +16.2..+20.2
        let bz0: Float = 16.2
        let bz1: Float = 20.2
        // Heavy structural deck & steel under-girders
        m.addBox(min: SIMD3(-8.4, 6.85, bz0), max: SIMD3(8.4, 7.65, bz1), subMat: 7)
        // Support steel columns anchored cleanly on sidewalks
        m.addBox(min: SIMD3(-7.6, 0.22, bz0 + 0.4), max: SIMD3(-6.75, 7.1, bz1 - 0.4), subMat: 7)
        m.addBox(min: SIMD3(6.75, 0.22, bz0 + 0.4), max: SIMD3(7.6, 7.1, bz1 - 0.4), subMat: 7)
        // Under-bridge warm & cyan navigation light strips (cast killer reflections onto wet road!)
        m.addBox(min: SIMD3(-5.6, 6.76, bz0 + 0.25), max: SIMD3(5.6, 6.86, bz0 + 0.50), subMat: 3, paramA: 0.5, paramB: 1.7)
        m.addBox(min: SIMD3(-5.6, 6.76, bz1 - 0.50), max: SIMD3(5.6, 6.86, bz1 - 0.25), subMat: 5, paramA: 1.5, paramB: 1.7)

        // Monorail track guideway rails on top of the skybridge (y = 7.65..8.15)
        m.addBox(min: SIMD3(-14.0, 7.65, 17.55), max: SIMD3(14.0, 8.05, 18.85), subMat: 7)

        // Giant Centerpiece Holographic Billboard mounted on the front face of the Skybridge!
        // Dark steel bezel frame
        m.addBox(min: SIMD3(-4.55, 7.25, bz0 - 0.34), max: SIMD3(4.55, 10.65, bz0 - 0.06), subMat: 7)
        // Animated Holographic Display Screen (subMat 12)
        m.addFlatQuad(
            SIMD3(-4.30, 7.48, bz0 - 0.36),
            SIMD3(-4.30, 10.42, bz0 - 0.36),
            SIMD3(4.30, 10.42, bz0 - 0.36),
            SIMD3(4.30, 7.48, bz0 - 0.36),
            subMat: 12,
            paramA: 1.0,
            paramB: 1.0
        )
        // Neon emerald top & bottom accent bars on the billboard frame
        m.addBox(min: SIMD3(-4.55, 10.65, bz0 - 0.38), max: SIMD3(4.55, 10.78, bz0 - 0.14), subMat: 5, paramA: 0.0, paramB: 2.0)
        m.addBox(min: SIMD3(-4.55, 7.12, bz0 - 0.38), max: SIMD3(4.55, 7.25, bz0 - 0.14), subMat: 3, paramA: 0.0, paramB: 1.8)

        // Secondary Distant Skybridge at z = +42.0..+45.5 (higher, y = 11.5..14.6) for deep canyon parallax!
        m.addBox(min: SIMD3(-8.6, 11.5, 42.0), max: SIMD3(8.6, 12.6, 45.5), subMat: 7)
        m.addBox(min: SIMD3(-8.4, 12.6, 42.3), max: SIMD3(8.4, 14.4, 45.2), subMat: 9, paramA: 6.0, paramB: 2.0)
        m.addBox(min: SIMD3(-8.6, 14.4, 42.0), max: SIMD3(8.6, 15.0, 45.5), subMat: 7)
        m.addBox(min: SIMD3(-6.8, 11.38, 42.0), max: SIMD3(6.8, 11.52, 42.35), subMat: 4, paramA: 2.2, paramB: 1.8)

        return m
    }

    private static func makeStreetlampsAndNeonSigns() -> RTMeshData {
        var m = RTMeshData()

        // 1) Row of sleek cantilevered modern streetlamps along both curbs (6 pairs = 12 lamps)
        for i in 0..<6 {
            let z = -6.0 + Float(i) * 11.5
            for side: Float in [-1.0, 1.0] {
                let px = side * 5.95
                // Base pedestal + tall pole
                m.addBox(min: SIMD3(px - 0.18, 0.22, z - 0.18), max: SIMD3(px + 0.18, 0.95, z + 0.18), subMat: 7)
                m.addCylinderY(center: SIMD3(px, 0.95, z), radius: 0.085, height: 5.15, segments: 6, subMat: 7)
                // Cantilever arm reaching over the wet asphalt road
                let ax0 = side < 0 ? px : (px - 1.85)
                let ax1 = side < 0 ? (px + 1.85) : px
                m.addBox(min: SIMD3(ax0, 5.96, z - 0.08), max: SIMD3(ax1, 6.12, z + 0.08), subMat: 7)
                // Lamp head housing + bright warm/cool LED emitter
                let lx = side < 0 ? (ax1 - 0.28) : (ax0 + 0.28)
                m.addBox(min: SIMD3(lx - 0.34, 5.88, z - 0.18), max: SIMD3(lx + 0.34, 5.98, z + 0.18), subMat: 7)
                m.addBox(min: SIMD3(lx - 0.28, 5.80, z - 0.13), max: SIMD3(lx + 0.28, 5.88, z + 0.13), subMat: 6, paramA: Float(i), paramB: 2.6)
            }
        }

        // 2) Curbside safety bollards & glowing cyberpunk street vending kiosks on sidewalks
        for i in 0..<10 {
            let z = -8.0 + Float(i) * 6.4
            for side: Float in [-1.0, 1.0] {
                let bx = side * 5.82
                m.addCylinderY(center: SIMD3(bx, 0.22, z), radius: 0.075, height: 0.72, segments: 6, subMat: 7)
                m.addBox(min: SIMD3(bx - 0.08, 0.80, z - 0.08), max: SIMD3(bx + 0.08, 0.87, z + 0.08), subMat: (i % 2 == 0) ? 5 : 3, paramA: Float(i), paramB: 1.4)
            }
        }
        let kioskSpecs: [(side: Float, z: Float, mat: Float)] = [
            (-1, 3.0, 3), (-1, 12.2, 4), (-1, 24.5, 6),
            (1, 0.5, 5), (1, 10.5, 6), (1, 22.8, 3)
        ]
        for k in kioskSpecs {
            let kx0: Float = k.side < 0 ? -7.55 : 6.75
            let kx1: Float = k.side < 0 ? -6.75 : 7.55
            m.addBox(min: SIMD3(kx0, 0.22, k.z - 0.75), max: SIMD3(kx1, 2.35, k.z + 0.75), subMat: 7)
            let sx0: Float = k.side < 0 ? (kx1 - 0.03) : (kx0 - 0.04)
            let sx1: Float = k.side < 0 ? (kx1 + 0.04) : (kx0 + 0.03)
            m.addBox(min: SIMD3(sx0, 0.92, k.z - 0.58), max: SIMD3(sx1, 2.10, k.z + 0.58), subMat: k.mat, paramA: k.z, paramB: 1.5)
        }

        // 3) Layered Protruding 3D Vertical & Horizontal Cyberpunk Neon Signs along both sides of the canyon!
        struct SignSpec {
            let side: Float
            let z: Float
            let y0: Float
            let y1: Float
            let reach: Float
            let mat: Float   // 3=Cyan, 4=Magenta, 5=NVIDIA Emerald, 6=Tokyo Amber
            let seed: Float
        }

        let signs: [SignSpec] = [
            // Foreground & Midground Left
            SignSpec(side: -1, z: 0.8,  y0: 4.3, y1: 9.6,  reach: 1.55, mat: 4, seed: 1.3),
            SignSpec(side: -1, z: 5.5,  y0: 5.2, y1: 11.4, reach: 1.85, mat: 3, seed: 2.7),
            SignSpec(side: -1, z: 9.8,  y0: 4.1, y1: 8.8,  reach: 1.50, mat: 6, seed: 3.4),
            SignSpec(side: -1, z: 13.6, y0: 6.4, y1: 13.8, reach: 1.90, mat: 5, seed: 4.2),
            SignSpec(side: -1, z: 22.8, y0: 4.5, y1: 10.8, reach: 1.75, mat: 4, seed: 5.5),
            SignSpec(side: -1, z: 29.0, y0: 5.8, y1: 14.0, reach: 1.95, mat: 3, seed: 6.1),
            SignSpec(side: -1, z: 36.2, y0: 4.6, y1: 11.5, reach: 1.80, mat: 6, seed: 7.4),
            SignSpec(side: -1, z: 48.0, y0: 6.0, y1: 15.5, reach: 2.10, mat: 5, seed: 8.6),
            // Foreground & Midground Right
            SignSpec(side: 1,  z: 2.2,  y0: 4.6, y1: 10.2, reach: 1.65, mat: 5, seed: 1.9),
            SignSpec(side: 1,  z: 7.2,  y0: 5.4, y1: 12.2, reach: 1.85, mat: 4, seed: 2.4),
            SignSpec(side: 1,  z: 11.8, y0: 4.2, y1: 9.0,  reach: 1.50, mat: 3, seed: 3.8),
            SignSpec(side: 1,  z: 14.8, y0: 7.0, y1: 14.4, reach: 1.90, mat: 6, seed: 4.6),
            SignSpec(side: 1,  z: 24.4, y0: 4.8, y1: 11.8, reach: 1.80, mat: 3, seed: 5.9),
            SignSpec(side: 1,  z: 31.5, y0: 6.0, y1: 14.6, reach: 2.00, mat: 5, seed: 6.7),
            SignSpec(side: 1,  z: 38.4, y0: 4.8, y1: 12.0, reach: 1.80, mat: 4, seed: 7.9),
            SignSpec(side: 1,  z: 50.5, y0: 6.5, y1: 16.0, reach: 2.10, mat: 6, seed: 9.1)
        ]

        for s in signs {
            let wallX = s.side * 7.65
            let outerX = s.side * (7.65 - s.reach)
            let x0 = min(wallX, outerX)
            let x1 = max(wallX, outerX)
            // Steel mounting struts
            m.addBox(min: SIMD3(x0, s.y0 + 0.5, s.z - 0.07), max: SIMD3(x1, s.y0 + 0.68, s.z + 0.07), subMat: 7)
            m.addBox(min: SIMD3(x0, s.y1 - 0.68, s.z - 0.07), max: SIMD3(x1, s.y1 - 0.5, s.z + 0.07), subMat: 7)
            // Sign steel housing frame (recessed slightly from wall)
            let fx0 = s.side < 0 ? (wallX + 0.25) : outerX
            let fx1 = s.side < 0 ? outerX : (wallX - 0.25)
            let minFX = min(fx0, fx1)
            let maxFX = max(fx0, fx1)
            m.addBox(min: SIMD3(minFX, s.y0, s.z - 0.14), max: SIMD3(maxFX, s.y1, s.z + 0.14), subMat: 7)
            // Dual-sided luminous neon sign faces (-Z facing camera & +Z facing back for reflections!)
            m.addBox(
                min: SIMD3(minFX + 0.10, s.y0 + 0.12, s.z - 0.17),
                max: SIMD3(maxFX - 0.10, s.y1 - 0.12, s.z + 0.17),
                subMat: s.mat,
                paramA: s.seed,
                paramB: 1.9
            )
        }

        return m
    }

    /// Sculpted Cyber-Sports Coupe (~650 triangles): wedge hood, cabin greenhouse, flared fenders,
    /// carbon splitter, GT wing, 4 wheels with glowing cyber-rims, dual LED headlights, full-width crimson taillight bar.
    /// Car faces +Z (front at z = +2.35, rear at z = -2.35).
    private static func makeCyberSupercarMesh() -> RTMeshData {
        var m = RTMeshData()

        // 1) Low carbon underbody & front splitter / rear diffuser (subMat 7)
        m.addBox(min: SIMD3(-0.98, 0.18, -2.28), max: SIMD3(0.98, 0.30, 2.34), subMat: 7)
        // Subtle glowing cyan/emerald cyber underbody strip along side sills
        m.addBox(min: SIMD3(-1.00, 0.20, -1.22), max: SIMD3(-0.96, 0.26, 1.22), subMat: 5, paramA: 0.3, paramB: 1.4)
        m.addBox(min: SIMD3(0.96, 0.20, -1.22), max: SIMD3(1.00, 0.26, 1.22), subMat: 5, paramA: 0.3, paramB: 1.4)

        // 2) Sculpted tapered front nose & sloped wedge hood (z: +0.60 .. +2.28)
        m.addHexahedron(
            fBL: SIMD3(-0.96, 0.28, 0.60), fBR: SIMD3(0.96, 0.28, 0.60),
            fTR: SIMD3(0.90, 0.84, 0.60),  fTL: SIMD3(-0.90, 0.84, 0.60),
            bBL: SIMD3(-0.88, 0.28, 2.28), bBR: SIMD3(0.88, 0.28, 2.28),
            bTR: SIMD3(0.80, 0.56, 2.24),  bTL: SIMD3(-0.80, 0.56, 2.24),
            subMat: 8
        )

        // 3) Mid-body sculpted door & side-skirt section (z: -1.15 .. +0.60)
        m.addHexahedron(
            fBL: SIMD3(-1.00, 0.28, -1.15), fBR: SIMD3(1.00, 0.28, -1.15),
            fTR: SIMD3(0.95, 0.90, -1.15),  fTL: SIMD3(-0.95, 0.90, -1.15),
            bBL: SIMD3(-0.96, 0.28, 0.60),  bBR: SIMD3(0.96, 0.28, 0.60),
            bTR: SIMD3(0.90, 0.84, 0.60),   bTL: SIMD3(-0.90, 0.84, 0.60),
            subMat: 8
        )

        // 4) Wide muscular rear haunches & fastback engine deck (z: -2.26 .. -1.15)
        m.addHexahedron(
            fBL: SIMD3(-0.98, 0.30, -2.26), fBR: SIMD3(0.98, 0.30, -2.26),
            fTR: SIMD3(0.92, 0.94, -2.22),  fTL: SIMD3(-0.92, 0.94, -2.22),
            bBL: SIMD3(-1.00, 0.28, -1.15), bBR: SIMD3(1.00, 0.28, -1.15),
            bTR: SIMD3(0.95, 0.90, -1.15),  bTL: SIMD3(-0.95, 0.90, -1.15),
            subMat: 8,
            frontSubMat: 7 // dark louvered rear fascia holding the glowing LED taillight bar
        )

        // 5) Aerodynamic Sloped Cabin Greenhouse (glass subMat 9 on windshields & side windows, painted roof subMat 8!)
        // Front sloped windshield + cockpit roof
        m.addHexahedron(
            fBL: SIMD3(-0.82, 0.88, -0.78), fBR: SIMD3(0.82, 0.88, -0.78),
            fTR: SIMD3(0.64, 1.28, -0.62),  fTL: SIMD3(-0.64, 1.28, -0.62),
            bBL: SIMD3(-0.80, 0.82, 0.72),  bBR: SIMD3(0.80, 0.82, 0.72),
            bTR: SIMD3(0.62, 1.26, 0.14),   bTL: SIMD3(-0.62, 1.26, 0.14),
            subMat: 8,
            topSubMat: 8,
            frontSubMat: 9,
            backSubMat: 9,
            sideSubMat: 9
        )
        // Sloped fastback rear glass louver deck
        m.addHexahedron(
            fBL: SIMD3(-0.78, 0.92, -1.96), fBR: SIMD3(0.78, 0.92, -1.96),
            fTR: SIMD3(0.74, 0.98, -1.92),  fTL: SIMD3(-0.74, 0.98, -1.92),
            bBL: SIMD3(-0.82, 0.88, -0.78), bBR: SIMD3(0.82, 0.88, -0.78),
            bTR: SIMD3(0.64, 1.28, -0.62),  bTL: SIMD3(-0.64, 1.28, -0.62),
            subMat: 9,
            topSubMat: 9,
            frontSubMat: 7,
            backSubMat: 9,
            sideSubMat: 8
        )

        // 6) Sculpted wide flared wheel-arch fenders
        for side: Float in [-1.0, 1.0] {
            let fx0: Float = side < 0 ? -1.04 : 0.88
            let fx1: Float = side < 0 ? -0.88 : 1.04
            m.addBox(min: SIMD3(fx0, 0.56, 0.92), max: SIMD3(fx1, 0.80, 1.84), subMat: 8)
            m.addBox(min: SIMD3(fx0, 0.60, -1.86), max: SIMD3(fx1, 0.90, -0.92), subMat: 8)
            // Sleek side mirrors
            let mx0: Float = side < 0 ? -1.08 : 0.90
            let mx1: Float = side < 0 ? -0.90 : 1.08
            m.addBox(min: SIMD3(mx0, 0.86, 0.34), max: SIMD3(mx1, 0.95, 0.52), subMat: 7)
        }

        // 7) Carbon GT Rear Wing Spoiler & Struts
        m.addBox(min: SIMD3(-0.56, 0.90, -2.14), max: SIMD3(-0.48, 1.18, -1.98), subMat: 7)
        m.addBox(min: SIMD3(0.48, 0.90, -2.14), max: SIMD3(0.56, 1.18, -1.98), subMat: 7)
        m.addBox(min: SIMD3(-0.98, 1.15, -2.26), max: SIMD3(0.98, 1.21, -1.96), subMat: 7)
        // Wing endplates
        m.addBox(min: SIMD3(-1.00, 1.06, -2.28), max: SIMD3(-0.96, 1.26, -1.94), subMat: 8)
        m.addBox(min: SIMD3(0.96, 1.06, -2.28), max: SIMD3(1.00, 1.26, -1.94), subMat: 8)

        // 8) Dual Blazing LED Headlights (+Z front, subMat 10)
        m.addBox(min: SIMD3(-0.78, 0.44, 2.23), max: SIMD3(-0.34, 0.54, 2.31), subMat: 10, paramA: 1.0, paramB: 2.5)
        m.addBox(min: SIMD3(0.34, 0.44, 2.23), max: SIMD3(0.78, 0.54, 2.31), subMat: 10, paramA: 1.0, paramB: 2.5)
        // Front central glowing intake grille strip
        m.addBox(min: SIMD3(-0.30, 0.34, 2.26), max: SIMD3(0.30, 0.40, 2.31), subMat: 3, paramA: 0.5, paramB: 1.2)

        // 9) Iconic Full-Width Glowing Crimson-Red Cyber Taillight Bar (-Z rear, subMat 11)
        m.addBox(min: SIMD3(-0.88, 0.68, -2.30), max: SIMD3(0.88, 0.79, -2.22), subMat: 11, paramA: 1.0, paramB: 2.8)
        m.addBox(min: SIMD3(-0.84, 0.54, -2.29), max: SIMD3(-0.46, 0.61, -2.23), subMat: 11, paramA: 0.8, paramB: 2.2)
        m.addBox(min: SIMD3(0.46, 0.54, -2.29), max: SIMD3(0.84, 0.61, -2.23), subMat: 11, paramA: 0.8, paramB: 2.2)
        // Rear diffuser vertical fins + twin exhaust glow
        for fx: Float in [-0.55, -0.22, 0.22, 0.55] {
            m.addBox(min: SIMD3(fx - 0.03, 0.18, -2.32), max: SIMD3(fx + 0.03, 0.36, -2.18), subMat: 7)
        }

        // 10) Four Wide Sports Wheels with subtle glowing cyber-rims
        m.addWheelX(center: SIMD3(-0.92, 0.34, 1.38), radius: 0.34, width: 0.26, segments: 12, tireMat: 7, rimMat: 3)
        m.addWheelX(center: SIMD3(0.92, 0.34, 1.38), radius: 0.34, width: 0.26, segments: 12, tireMat: 7, rimMat: 3)
        m.addWheelX(center: SIMD3(-0.94, 0.36, -1.38), radius: 0.36, width: 0.30, segments: 12, tireMat: 7, rimMat: 3)
        m.addWheelX(center: SIMD3(0.94, 0.36, -1.38), radius: 0.36, width: 0.30, segments: 12, tireMat: 7, rimMat: 3)

        return m
    }

    /// Sleek Flying Blade-Runner Patrol Spinner Cruiser (~200 tris)
    private static func makeHoverSpinnerMesh() -> RTMeshData {
        var m = RTMeshData()
        // Central armored fuselage
        m.addHexahedron(
            fBL: SIMD3(-0.72, -0.22, -1.75), fBR: SIMD3(0.72, -0.22, -1.75),
            fTR: SIMD3(0.54, 0.32, -1.45),   fTL: SIMD3(-0.54, 0.32, -1.45),
            bBL: SIMD3(-0.58, -0.18, 1.85),  bBR: SIMD3(0.58, -0.18, 1.85),
            bTR: SIMD3(0.42, 0.18, 1.65),    bTL: SIMD3(-0.42, 0.18, 1.65),
            subMat: 7,
            topSubMat: 9
        )
        // Twin outboard VTOL hover nacelles
        for side: Float in [-1.0, 1.0] {
            let nx0: Float = side < 0 ? -1.32 : 0.82
            let nx1: Float = side < 0 ? -0.82 : 1.32
            m.addBox(min: SIMD3(nx0, -0.28, -1.45), max: SIMD3(nx1, 0.14, 1.25), subMat: 7)
            // Glowing underside VTOL hover thrusters
            m.addBox(min: SIMD3(nx0 + 0.08, -0.34, -0.65), max: SIMD3(nx1 - 0.08, -0.26, 0.55), subMat: 3, paramA: 1.0, paramB: 2.6)
            // Rear plasma thruster exhausts
            m.addBox(min: SIMD3(nx0 + 0.10, -0.18, -1.52), max: SIMD3(nx1 - 0.10, 0.04, -1.44), subMat: 3, paramA: 2.0, paramB: 2.4)
        }
        // Front twin searchlight headlights
        m.addBox(min: SIMD3(-0.46, -0.06, 1.80), max: SIMD3(0.46, 0.08, 1.90), subMat: 10, paramA: 1.0, paramB: 2.8)
        // Police roof cyan + red strobe bar
        m.addBox(min: SIMD3(-0.42, 0.32, -0.18), max: SIMD3(-0.02, 0.44, 0.12), subMat: 3, paramA: 5.0, paramB: 3.0)
        m.addBox(min: SIMD3(0.02, 0.32, -0.18), max: SIMD3(0.42, 0.44, 0.12), subMat: 11, paramA: 5.0, paramB: 3.0)
        return m
    }

    /// 3-Car Articulated Illuminated Overhead Cyber-Monorail Train (oriented along X)
    private static func makeMonorailTrainMesh() -> RTMeshData {
        var m = RTMeshData()
        for carIdx in -1...1 {
            let cx = Float(carIdx) * 6.8
            // Sleek body shell
            m.addBox(min: SIMD3(cx - 3.15, -0.55, -0.85), max: SIMD3(cx + 3.15, 1.05, 0.85), subMat: 7)
            // Illuminated panoramic cabin windows facing both sides (-Z & +Z)
            m.addBox(min: SIMD3(cx - 2.75, 0.02, -0.90), max: SIMD3(cx + 2.75, 0.72, 0.90), subMat: 13, paramA: Float(carIdx), paramB: 1.9)
            // Signature NVIDIA-emerald glowing speed stripe along lower fuselage
            m.addBox(min: SIMD3(cx - 3.18, -0.35, -0.89), max: SIMD3(cx + 3.18, -0.22, 0.89), subMat: 5, paramA: Float(carIdx), paramB: 2.0)
        }
        // Lead headlight & tail light
        m.addBox(min: SIMD3(9.92, -0.10, -0.55), max: SIMD3(10.02, 0.25, 0.55), subMat: 10, paramA: 1.0, paramB: 2.4)
        m.addBox(min: SIMD3(-10.02, -0.10, -0.55), max: SIMD3(-9.92, 0.25, 0.55), subMat: 11, paramA: 1.0, paramB: 2.4)
        return m
    }

    // MARK: - Neo-Kyoto Rain RTX Metal BVH Shader (Strictly Mesa-NAK Safe: 2 intersect() sites, 0 bool structs!)

    static let rtShaderMSL = """
    #include <metal_stdlib>
    using namespace metal;
    using namespace metal::raytracing;

    struct RTSceneArgs {
        instance_acceleration_structure accel;
    };

    struct TriVertexNormals {
        float4 n0; // xyz = normal0, w = subMatId
        float4 n1; // xyz = normal1, w = paramA (seed/variant)
        float4 n2; // xyz = normal2, w = paramB (emissive boost)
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

    static float fbm3(float2 p) {
        float v = 0.0f;
        float a = 0.5f;
        for (int k = 0; k < 3; k++) {
            v += a * vnoise(p);
            p = p * 2.07f + float2(11.3f, 5.7f);
            a *= 0.5f;
        }
        return v;
    }

    static float3 sampleCyberNightSky(float3 rd, float t) {
        float h = clamp(rd.y * 1.45f + 0.08f, 0.0f, 1.0f);
        // Deep rainy indigo-slate night sky with neon city bounce on low clouds
        float3 col = mix(float3(0.032f, 0.048f, 0.082f), float3(0.008f, 0.012f, 0.024f), h);
        float2 cloudUV = rd.xz / max(rd.y + 0.18f, 0.12f);
        float clouds = fbm3(cloudUV * 0.55f + float2(t * 0.025f, t * 0.015f));
        float lowGlow = exp(-max(rd.y, 0.0f) * 3.8f);
        float3 neonBounce = mix(float3(0.16f, 0.04f, 0.20f), float3(0.03f, 0.16f, 0.22f), smoothstep(-0.4f, 0.4f, rd.x));
        col += neonBounce * lowGlow * (0.55f + 0.65f * clouds);
        // Subtle distant skyline haze glow straight down the boulevard (+Z)
        float downStreet = pow(max(dot(normalize(float3(rd.x, 0.0f, rd.z)), float3(0.0f, 0.0f, 1.0f)), 0.0f), 8.0f);
        col += float3(0.06f, 0.24f, 0.22f) * downStreet * lowGlow * 0.85f;
        return col;
    }

    // Subtle organic two-octave rainwater ripples on glossy wet asphalt puddles (non-grid-aligned)
    static float2 puddleRippleNormalOffset(float2 xz, float t) {
        float2 offset = float2(0.0f);
        // Octave 1: sparse natural raindrops
        {
            float2 p = xz * 1.05f;
            float2 cell = floor(p);
            float2 f = fract(p) - 0.5f;
            float h = hash21(cell);
            if (h > 0.35f) {
                float phase = fract(t * (0.55f + 0.35f * h) + h * 9.31f);
                float2 center = float2(hash21(cell + 17.3f) - 0.5f, hash21(cell + 43.1f) - 0.5f) * 0.52f;
                float2 d = f - center;
                float dist = length(d);
                float radius = phase * 0.44f;
                float ring = sin((dist - radius) * 34.0f) * exp(-abs(dist - radius) * 20.0f) * (1.0f - phase) * (1.0f - phase);
                offset += (d / max(dist, 0.002f)) * ring * 0.024f;
            }
        }
        // Octave 2: rotated offset layer so ripples never look grid-aligned
        {
            float2 rot = float2(xz.x * 0.8f - xz.y * 0.6f, xz.x * 0.6f + xz.y * 0.8f) * 1.62f + float2(7.3f, 2.1f);
            float2 cell = floor(rot);
            float2 f = fract(rot) - 0.5f;
            float h = hash21(cell + 11.7f);
            if (h > 0.48f) {
                float phase = fract(t * (0.68f + 0.32f * h) + h * 13.7f);
                float2 center = float2(hash21(cell + 29.5f) - 0.5f, hash21(cell + 61.9f) - 0.5f) * 0.50f;
                float2 d = f - center;
                float dist = length(d);
                float radius = phase * 0.38f;
                float ring = sin((dist - radius) * 40.0f) * exp(-abs(dist - radius) * 24.0f) * (1.0f - phase) * (1.0f - phase);
                offset += (d / max(dist, 0.002f)) * ring * 0.016f;
            }
        }
        return offset;
    }

    // Procedural Japanese-inspired cyberpunk glowing glyph & neon frame pattern for 3D signs
    static float3 neonSignPattern(float3 wp, float3 baseNeon, float seed, float t) {
        float2 uv = float2(wp.x + wp.z * 0.45f, wp.y);
        float2 g = floor(uv * float2(3.2f, 2.6f));
        float2 f = fract(uv * float2(3.2f, 2.6f));
        float cellRand = hash21(g + seed * 17.3f);
        // Geometric stroke bars resembling neon kanji/katakana blocks
        float hBar = smoothstep(0.14f, 0.04f, abs(f.y - 0.52f)) * step(0.18f, f.x) * step(f.x, 0.82f);
        float vBar = smoothstep(0.14f, 0.04f, abs(f.x - (0.35f + 0.30f * step(0.5f, cellRand)))) * step(0.16f, f.y) * step(f.y, 0.84f);
        float topBar = smoothstep(0.11f, 0.03f, abs(f.y - 0.78f)) * step(0.24f, f.x) * step(f.x, 0.76f) * step(0.38f, cellRand);
        float glyph = clamp(hBar + vBar + topBar, 0.0f, 1.0f);
        float scan = 0.88f + 0.12f * sin(wp.y * 28.0f - t * 4.5f + seed * 3.0f);
        // Occasional organic neon tube micro-flicker on 1 sign
        float flick = (fract(seed * 3.7f) > 0.78f) ? (0.80f + 0.20f * step(0.12f, fract(sin(t * 17.0f + seed) * 437.5f))) : 1.0f;
        return baseNeon * (0.38f + 1.55f * glyph) * scan * flick;
    }

    // Giant Holographic Skybridge Billboard ("NEO-KYOTO RTX" synthwave horizon + equalizer wave + pulsing HUD frame)
    static float3 evaluateBillboard(float3 wp, float t) {
        float2 uv = float2((wp.x + 4.30f) / 8.60f, (wp.y - 7.48f) / 2.94f);
        uv = clamp(uv, 0.0f, 1.0f);
        float3 bg = mix(float3(0.02f, 0.05f, 0.10f), float3(0.08f, 0.02f, 0.16f), uv.y);

        // Perspective synthwave grid in lower half
        float horizon = smoothstep(0.05f, 0.0f, abs(uv.y - 0.44f));
        float gy = max(0.44f - uv.y, 0.02f);
        float2 gridUV = float2((uv.x - 0.5f) / gy * 0.45f, 0.35f / gy - t * 1.4f);
        float2 gf = abs(fract(gridUV) - 0.5f);
        float gridLine = smoothstep(0.06f, 0.01f, min(gf.x, gf.y)) * step(uv.y, 0.44f);

        // Glowing NVIDIA-emerald cyber eye/orb centerpiece
        float2 p = (uv - float2(0.5f, 0.66f)) * float2(2.6f, 1.0f);
        float r = length(p);
        float ring1 = smoothstep(0.045f, 0.008f, abs(r - 0.28f));
        float ring2 = smoothstep(0.032f, 0.006f, abs(r - 0.17f));
        float core = exp(-r * 6.5f);

        // Animated audio/telemetry bars flanking left & right
        float barX = floor(uv.x * 28.0f);
        float barH = 0.20f + 0.55f * abs(sin(barX * 0.65f + t * 2.8f));
        float sideMask = step(0.24f, abs(uv.x - 0.5f));
        float barVis = step(uv.y, barH) * smoothstep(0.18f, 0.05f, abs(fract(uv.x * 28.0f) - 0.5f)) * sideMask;

        // Crisp neon border + scanlines
        float border = max(smoothstep(0.035f, 0.008f, min(uv.x, 1.0f - uv.x)),
                           smoothstep(0.055f, 0.012f, min(uv.y, 1.0f - uv.y)));
        float scan = 0.86f + 0.14f * sin(uv.y * 95.0f - t * 8.0f);

        float3 col = bg;
        col += float3(0.08f, 0.88f, 1.00f) * gridLine * 1.35f;
        col += float3(1.00f, 0.20f, 0.72f) * horizon * 1.85f;
        col += float3(0.46f, 0.92f, 0.06f) * (ring1 * 2.1f + ring2 * 1.7f + core * 1.6f);
        col += mix(float3(0.10f, 0.92f, 0.85f), float3(0.50f, 0.96f, 0.10f), uv.y) * barVis * 1.15f;
        col += float3(0.46f, 0.92f, 0.08f) * border * 1.8f;
        return col * scan;
    }

    static void evaluateNeoKyotoMaterial(
        int subMat,
        uint instMatId,
        float paramA,
        float paramB,
        float3 wp,
        float3 lp,
        thread float3 &worldN,
        float t,
        thread float3 &albedo,
        thread float3 &emissive,
        thread float3 &metalTint,
        thread float &reflectivity,
        thread float &shininess)
    {
        emissive = float3(0.0f);
        metalTint = float3(1.0f);
        albedo = float3(0.08f);
        reflectivity = 0.15f;
        shininess = 48.0f;

        if (subMat == 0) {
            // WET RAIN-SLICKED ASPHALT BOULEVARD WITH MIRROR PUDDLES + ANIMATED RAINDROP RIPPLES!
            float2 gp = wp.xz;
            float grain = vnoise(gp * 18.0f) * 0.5f + vnoise(gp * 42.0f) * 0.5f;
            float wetNoise = fbm3(gp * 0.24f + float2(1.4f, -0.8f));
            // Large organic rainwater puddles pooling along road tracks & intersections
            float puddle = smoothstep(0.42f, 0.62f, wetNoise);
            float damp = smoothstep(0.24f, 0.64f, wetNoise);

            float3 asphalt = mix(float3(0.018f, 0.020f, 0.025f), float3(0.044f, 0.048f, 0.056f), grain);
            asphalt *= mix(1.0f, 0.42f, damp);

            // Double warm amber/yellow center divider lines separating oncoming & forward lanes (x = -1.78)
            float centerLine = smoothstep(0.055f, 0.012f, abs(gp.x + 1.88f))
                             + smoothstep(0.055f, 0.012f, abs(gp.x + 1.66f));
            // Dashed white lane divider (x = +0.72)
            float dashMask = step(0.42f, fract(gp.y * 0.18f));
            float whiteLane = smoothstep(0.052f, 0.012f, abs(gp.x - 0.72f)) * dashMask;
            // Crisp painted pedestrian crosswalk stripes near the Hero Supercar (z = +8.8..+11.2)
            float cwZ = step(8.6f, gp.y) * step(gp.y, 11.4f);
            float cwStripe = step(0.32f, fract(gp.x * 0.85f)) * step(abs(gp.x), 5.05f) * cwZ;
            // Secondary distant crosswalk (z = +32..+34.5)
            float cwZ2 = step(32.0f, gp.y) * step(gp.y, 34.4f);
            float cwStripe2 = step(0.32f, fract(gp.x * 0.85f)) * step(abs(gp.x), 5.05f) * cwZ2;

            float wear = 0.72f + 0.28f * grain;
            asphalt = mix(asphalt, float3(0.55f, 0.36f, 0.06f) * wear, clamp(centerLine, 0.0f, 1.0f) * 0.78f);
            asphalt = mix(asphalt, float3(0.52f, 0.56f, 0.60f) * wear, clamp(whiteLane + cwStripe + cwStripe2, 0.0f, 1.0f) * 0.72f);

            // Animated raindrop ripple normal perturbation inside puddles + subtle wet asphalt micro-bump
            if (puddle > 0.05f) {
                float2 rip = puddleRippleNormalOffset(gp, t) * puddle;
                worldN = normalize(worldN + float3(rip.x, 0.0f, rip.y));
            } else {
                float2 mb = float2(vnoise(gp * 24.0f) - 0.5f, vnoise(gp * 24.0f + 9.3f) - 0.5f) * 0.032f;
                worldN = normalize(worldN + float3(mb.x, 0.0f, mb.y));
            }

            albedo = asphalt;
            reflectivity = mix(0.24f, 0.86f, puddle);
            shininess = mix(46.0f, 220.0f, puddle);
        } else if (subMat == 1) {
            // Wet concrete sidewalk pavers & curbs
            float2 tile = fract(wp.xz * 0.65f);
            float seam = step(0.955f, max(tile.x, tile.y));
            float wet = fbm3(wp.xz * 0.38f + 3.1f);
            float3 stone = mix(float3(0.055f, 0.060f, 0.070f), float3(0.095f, 0.102f, 0.115f), wet);
            stone *= (1.0f - seam * 0.55f);
            // Yellow tactile curb warning edge
            float curbEdge = smoothstep(0.18f, 0.04f, abs(abs(wp.x) - 5.72f)) * step(0.18f, wp.y);
            stone = mix(stone, float3(0.45f, 0.34f, 0.08f), curbEdge * 0.55f);
            albedo = stone;
            reflectivity = mix(0.18f, 0.52f, smoothstep(0.42f, 0.72f, wet));
            shininess = mix(36.0f, 110.0f, wet);
        } else if (subMat == 2) {
            // MEGACITY SKYSCRAPER FACADE: procedural parallax lit interior apartment/office windows + concrete ribs!
            float horiz = (abs(worldN.x) > 0.5f) ? wp.z : wp.x;
            float2 winGrid = float2(horiz * 0.62f, wp.y * 0.42f);
            float2 cell = floor(winGrid);
            float2 f = fract(winGrid);
            float inWindow = step(0.14f, f.x) * step(f.x, 0.86f) * step(0.20f, f.y) * step(f.y, 0.82f) * step(3.75f, wp.y);
            float roomSeed = hash21(cell + float2(paramA * 7.3f, paramA * 3.1f));
            float isLit = step(0.46f, roomSeed);

            // Concrete architectural wall + dark recessed glass panes
            float panel = 0.85f + 0.15f * vnoise(winGrid * 2.5f);
            float3 wallCol = float3(0.042f, 0.048f, 0.060f) * panel;
            float3 glassCol = float3(0.025f, 0.036f, 0.050f);

            // Parallax interior room shading (warm tungsten living rooms, cool cyan offices, soft amber, blinds!)
            float blind = 0.72f + 0.28f * step(0.25f, fract(f.y * 7.0f + roomSeed * 3.0f));
            float depthGrad = mix(0.55f, 1.15f, 1.0f - f.y);
            float3 warmRoom = float3(1.15f, 0.74f, 0.34f);
            float3 coolRoom = float3(0.24f, 0.78f, 0.96f);
            float3 cyberRoom = float3(0.85f, 0.24f, 0.68f);
            float3 roomCol = (roomSeed > 0.82f) ? coolRoom : ((roomSeed > 0.72f) ? cyberRoom : warmRoom);
            float intensity = (0.45f + 0.85f * fract(roomSeed * 19.7f)) * blind * depthGrad;

            albedo = mix(wallCol, glassCol, inWindow);
            emissive = roomCol * inWindow * isLit * intensity;
            reflectivity = mix(0.10f, 0.56f, inWindow * (1.0f - isLit * 0.4f));
            shininess = mix(28.0f, 140.0f, inWindow);
        } else if (subMat == 3) {
            // Glowing Electric Cyan Neon Sign
            albedo = float3(0.06f, 0.22f, 0.28f);
            emissive = neonSignPattern(wp, float3(0.10f, 1.45f, 1.95f), paramA, t) * max(paramB, 1.0f);
            reflectivity = 0.18f;
            shininess = 64.0f;
        } else if (subMat == 4) {
            // Glowing Hot Magenta / Cyberpunk Pink Neon Sign
            albedo = float3(0.24f, 0.06f, 0.18f);
            emissive = neonSignPattern(wp, float3(1.95f, 0.18f, 0.92f), paramA, t) * max(paramB, 1.0f);
            reflectivity = 0.18f;
            shininess = 64.0f;
        } else if (subMat == 5) {
            // Glowing NVIDIA Emerald Green Neon / Holographic Trim
            albedo = float3(0.08f, 0.24f, 0.04f);
            emissive = neonSignPattern(wp, float3(0.55f, 1.78f, 0.08f), paramA, t) * max(paramB, 1.0f);
            reflectivity = 0.20f;
            shininess = 64.0f;
        } else if (subMat == 6) {
            // Glowing Warm Tokyo Amber Streetlamp / Ramen Lantern
            albedo = float3(0.32f, 0.22f, 0.08f);
            emissive = float3(2.25f, 1.48f, 0.58f) * max(paramB, 1.0f);
            reflectivity = 0.12f;
            shininess = 48.0f;
        } else if (subMat == 7) {
            // Dark gunmetal steel / carbon fiber / tires / skybridge girders
            float brush = 0.88f + 0.12f * vnoise((wp.xy + wp.zy) * 14.0f);
            albedo = float3(0.055f, 0.060f, 0.068f) * brush;
            metalTint = float3(0.75f, 0.80f, 0.86f);
            reflectivity = 0.28f;
            shininess = 64.0f;
        } else if (subMat == 8) {
            // SCULPTED AUTOMOTIVE METALLIC CLEARCOAT PAINT (Ferrari 458 + Khronos Concept Hypercars!)
            float flake = 0.96f + 0.04f * vnoise((lp.xz + lp.xy) * 34.0f);
            if (instMatId == 4u) {
                // Hero Ferrari 458 Italia: Iconic Rosso Corsa Metallic Pearl with mirror clearcoat!
                albedo = float3(0.42f, 0.022f, 0.028f) * flake;
                metalTint = float3(1.00f, 0.86f, 0.88f);
                reflectivity = 0.82f;
                shininess = 240.0f;
            } else if (instMatId == 5u) {
                // Oncoming Concept Hypercar #1: Liquid Satin Titanium / Silver Pearl
                albedo = float3(0.26f, 0.28f, 0.32f) * flake;
                metalTint = float3(0.95f, 0.97f, 1.00f);
                reflectivity = 0.86f;
                shininess = 230.0f;
            } else if (instMatId == 6u) {
                // Oncoming Concept Hypercar #2: Electric Deep Cobalt Metallic
                albedo = float3(0.032f, 0.11f, 0.34f) * flake;
                metalTint = float3(0.76f, 0.88f, 1.00f);
                reflectivity = 0.84f;
                shininess = 220.0f;
            } else {
                // Fast-lane Concept Hypercar #3: Deep NVIDIA Emerald-Obsidian Pearl
                albedo = float3(0.038f, 0.18f, 0.065f) * flake;
                metalTint = float3(0.80f, 1.00f, 0.84f);
                reflectivity = 0.84f;
                shininess = 220.0f;
            }
        } else if (subMat == 14) {
            // Gloss Carbon Fiber / Secondary Dark Clearcoat Accent Panels
            float weave = 0.90f + 0.10f * sin((lp.x + lp.z) * 75.0f) * sin((lp.x - lp.z) * 75.0f);
            albedo = float3(0.035f, 0.038f, 0.044f) * weave;
            metalTint = float3(0.84f, 0.88f, 0.92f);
            reflectivity = 0.62f;
            shininess = 180.0f;
        } else if (subMat == 15) {
            // Polished Chrome Alloy Rims, Side Mirrors & Machined Steel Brake Discs
            float bright = mix(0.55f, 1.00f, paramA);
            albedo = float3(0.32f, 0.34f, 0.38f) * bright;
            metalTint = float3(0.96f, 0.98f, 1.00f);
            reflectivity = mix(0.68f, 0.92f, paramA);
            shininess = 260.0f;
        } else if (subMat == 16) {
            // Anodized Crimson Sports Brake Calipers & Red Leather Trim
            albedo = float3(0.48f, 0.035f, 0.040f);
            metalTint = float3(1.00f, 0.65f, 0.65f);
            reflectivity = 0.55f;
            shininess = 140.0f;
        } else if (subMat == 9) {
            // Reflective tinted automotive windshield & illuminated storefront display windows
            albedo = float3(0.025f, 0.035f, 0.048f);
            metalTint = float3(0.86f, 0.94f, 1.00f);
            reflectivity = 0.78f;
            shininess = 210.0f;
            // Storefront windows carry paramA = shop interior glow material code (3..6)
            if (paramA >= 2.5f) {
                float3 shopTint = (paramA < 3.5f) ? float3(0.12f, 0.82f, 0.98f)
                                : ((paramA < 4.5f) ? float3(0.98f, 0.22f, 0.68f)
                                : ((paramA < 5.5f) ? float3(0.45f, 0.92f, 0.14f)
                                : float3(1.15f, 0.72f, 0.28f)));
                float rack = 0.55f + 0.45f * smoothstep(0.15f, 0.85f, sin(wp.z * 3.8f + paramB) * 0.5f + 0.5f);
                emissive = shopTint * rack * 0.65f;
                reflectivity = 0.62f;
            }
        } else if (subMat == 10) {
            // Blazing LED Car Headlights & Hover Searchlights
            albedo = float3(0.95f, 0.98f, 1.0f);
            emissive = float3(3.4f, 3.8f, 4.4f) * max(paramB * 0.55f, 1.0f);
            reflectivity = 0.0f;
            shininess = 32.0f;
        } else if (subMat == 11) {
            // Iconic Full-Width Crimson-Red LED Taillight Bar / Blinking Beacon
            float pulse = (paramA > 4.5f) ? (0.45f + 0.55f * step(0.5f, fract(t * 3.6f))) : 1.0f;
            albedo = float3(0.85f, 0.08f, 0.06f);
            emissive = float3(4.2f, 0.22f, 0.14f) * pulse * max(paramB * 0.55f, 1.0f);
            reflectivity = 0.0f;
            shininess = 32.0f;
        } else if (subMat == 12) {
            // Giant Holographic Skybridge Billboard
            albedo = float3(0.04f);
            emissive = evaluateBillboard(wp, t) * 1.15f;
            reflectivity = 0.16f;
            shininess = 80.0f;
        } else {
            // Illuminated Overhead Monorail Passenger Windows (subMat 13)
            float pane = step(0.12f, fract(lp.x * 0.85f));
            albedo = float3(0.05f, 0.08f, 0.10f);
            emissive = float3(0.95f, 1.28f, 1.55f) * pane * 1.35f;
            reflectivity = 0.42f;
            shininess = 120.0f;
        }
    }

    static float3 shadeNeoKyotoDirect(
        float3 wp,
        float3 rd,
        float3 N,
        float3 albedo,
        float3 emissive,
        float3 metalTint,
        float shininess,
        float4 carLightA,
        float4 carLightB,
        float4 heroCarPos,
        float3 spinnerPos,
        float shadowKey)
    {
        // Nearest pair of streetlamps along Z (periodic every 11.5m starting at z = -6.0)
        float lampZ = round((wp.z + 6.0f) / 11.5f) * 11.5f - 6.0f;
        lampZ = clamp(lampZ, -6.0f, 51.5f);
        float3 lampL = float3(-4.35f, 5.75f, lampZ);
        float3 lampR = float3(4.35f, 5.75f, lampZ);

        float3 direct = float3(0.0f);

        // Streetlamp Left (warm amber sodium)
        {
            float3 toL = lampL - wp;
            float d = length(toL);
            float3 L = toL / max(d, 1e-4f);
            float cone = smoothstep(0.18f, 0.78f, -L.y);
            float att = cone / (1.0f + 0.038f * d * d);
            float ndl = max(dot(N, L), 0.0f);
            float spec = pow(max(dot(N, normalize(L - rd)), 0.0f), shininess);
            direct += (albedo * ndl + metalTint * spec * 0.85f) * float3(1.55f, 1.05f, 0.48f) * att * 2.1f * shadowKey;
        }
        // Streetlamp Right (warm amber + subtle cyan street bounce)
        {
            float3 toL = lampR - wp;
            float d = length(toL);
            float3 L = toL / max(d, 1e-4f);
            float cone = smoothstep(0.18f, 0.78f, -L.y);
            float att = cone / (1.0f + 0.038f * d * d);
            float ndl = max(dot(N, L), 0.0f);
            float spec = pow(max(dot(N, normalize(L - rd)), 0.0f), shininess);
            direct += (albedo * ndl + metalTint * spec * 0.85f) * float3(1.48f, 1.02f, 0.50f) * att * 2.1f * shadowKey;
        }

        // Dynamic Oncoming Car #1 Headlights (sweeping white-blue beam pointing -Z!)
        {
            float3 toL = carLightA.xyz - wp;
            float d = length(toL);
            float3 L = toL / max(d, 1e-4f);
            float beam = smoothstep(0.35f, 0.92f, dot(-L, float3(0.0f, -0.06f, -1.0f)));
            float att = (0.18f + 0.82f * beam) / (1.0f + 0.055f * d * d);
            float ndl = max(dot(N, L), 0.0f);
            float spec = pow(max(dot(N, normalize(L - rd)), 0.0f), shininess);
            direct += (albedo * ndl + metalTint * spec * 1.15f) * float3(1.45f, 1.75f, 2.25f) * att * 2.6f;
        }

        // Dynamic Oncoming Car #2 Headlights
        {
            float3 toL = carLightB.xyz - wp;
            float d = length(toL);
            float3 L = toL / max(d, 1e-4f);
            float beam = smoothstep(0.35f, 0.92f, dot(-L, float3(0.0f, -0.06f, -1.0f)));
            float att = (0.18f + 0.82f * beam) / (1.0f + 0.055f * d * d);
            float ndl = max(dot(N, L), 0.0f);
            float spec = pow(max(dot(N, normalize(L - rd)), 0.0f), shininess);
            direct += (albedo * ndl + metalTint * spec * 1.15f) * float3(1.45f, 1.75f, 2.25f) * att * 2.4f;
        }

        // Hero Supercar Taillight Crimson Glow pooling onto the wet asphalt behind it!
        {
            float3 tailPos = heroCarPos.xyz + float3(0.25f, 0.72f, -2.26f);
            float3 toT = tailPos - wp;
            float d = length(toT);
            float3 L = toT / max(d, 1e-4f);
            float att = 1.0f / (1.0f + 0.18f * d * d);
            float ndl = max(dot(N, L), 0.0f);
            float spec = pow(max(dot(N, normalize(L - rd)), 0.0f), shininess * 0.7f);
            direct += (albedo * ndl + metalTint * spec * 1.10f) * float3(2.8f, 0.14f, 0.10f) * att * 1.85f;
        }

        // Hero Supercar Forward LED Headlight Cone illuminating the wet crosswalk ahead (+Z)!
        {
            float3 headPos = heroCarPos.xyz + float3(-0.25f, 0.52f, 2.26f);
            float3 toH = headPos - wp;
            float d = length(toH);
            float3 L = toH / max(d, 1e-4f);
            float beam = smoothstep(0.42f, 0.94f, dot(-L, normalize(float3(-0.11f, -0.08f, 1.0f))));
            float att = beam / (1.0f + 0.042f * d * d);
            float ndl = max(dot(N, L), 0.0f);
            float spec = pow(max(dot(N, normalize(L - rd)), 0.0f), shininess);
            direct += (albedo * ndl + metalTint * spec * 1.2f) * float3(1.55f, 1.85f, 2.35f) * att * 2.5f;
        }

        // Flying Spinner Overhead Cyan/Emerald Searchlight
        {
            float3 toS = spinnerPos - wp;
            float d = length(toS);
            float3 L = toS / max(d, 1e-4f);
            float att = 1.0f / (1.0f + 0.032f * d * d);
            float ndl = max(dot(N, L), 0.0f);
            float spec = pow(max(dot(N, normalize(L - rd)), 0.0f), shininess);
            direct += (albedo * ndl + metalTint * spec * 0.75f) * float3(0.28f, 1.15f, 1.55f) * att * 1.8f;
        }

        // Bidirectional Neon Canyon Fill Light (left side magenta/cyan, right side emerald/amber)
        float sideGrad = clamp(wp.x / 7.5f, -1.0f, 1.0f) * 0.5f + 0.5f;
        float3 canyonTint = mix(float3(0.16f, 0.08f, 0.22f), float3(0.08f, 0.18f, 0.14f), sideGrad);
        float hemi = N.y * 0.5f + 0.5f;
        float3 ambient = albedo * mix(canyonTint * 0.55f, float3(0.11f, 0.16f, 0.24f), hemi);

        return ambient + direct + emissive;
    }

    // Analytic volumetric streetlamp mist cones, car headlight haze, & diagonal falling rain streaks
    static float3 computeVolumetricAtmosphere(
        float3 ro,
        float3 rd,
        float hitDist,
        float2 uv,
        float t,
        float4 carLightA,
        float4 carLightB,
        float3 spinnerPos)
    {
        float3 vol = float3(0.0f);

        // 1) Nearest 3 streetlamp pairs volumetric fog cones along camera ray
        for (int i = 0; i < 3; i++) {
            float zL = 5.5f + float(i) * 11.5f;
            for (int s = 0; s < 2; s++) {
                float3 lp = float3((s == 0 ? -4.35f : 4.35f), 5.65f, zL);
                float3 rel = lp - ro;
                float proj = clamp(dot(rel, rd), 0.0f, hitDist);
                float3 closest = ro + rd * proj;
                float d = length(closest - lp);
                // Cone widens below the lamp head
                float below = clamp((lp.y - closest.y) * 0.25f, 0.0f, 1.0f);
                float coneGlow = exp(-d * (0.95f - 0.35f * below)) * (0.35f + 0.65f * below);
                vol += float3(1.15f, 0.74f, 0.32f) * coneGlow * 0.14f;
            }
        }

        // 2) Oncoming Car #1 & #2 glowing headlight fog flares
        {
            float3 relA = carLightA.xyz - ro;
            float projA = clamp(dot(relA, rd), 0.0f, hitDist);
            float dA = length((ro + rd * projA) - carLightA.xyz);
            vol += float3(0.85f, 1.15f, 1.55f) * exp(-dA * 1.45f) * 0.38f;

            float3 relB = carLightB.xyz - ro;
            float projB = clamp(dot(relB, rd), 0.0f, hitDist);
            float dB = length((ro + rd * projB) - carLightB.xyz);
            vol += float3(0.85f, 1.15f, 1.55f) * exp(-dB * 1.45f) * 0.32f;
        }

        // 3) Subtle overhead skybridge atmospheric mist
        {
            float3 relS = spinnerPos - ro;
            float projS = clamp(dot(relS, rd), 0.0f, hitDist);
            float dS = length((ro + rd * projS) - spinnerPos);
            vol += float3(0.16f, 0.68f, 0.92f) * exp(-dS * 0.55f) * 0.12f;
        }

        // 4) Photorealistic backlit fine night drizzle ONLY catching bright streetlamp & headlight beams!
        // Zero thick 2D grid stripes across dark areas — natural depth-faded fine specular mist.
        float lightEnergy = clamp(dot(vol, float3(0.33f)) * 2.2f, 0.0f, 1.0f);
        if (lightEnergy > 0.05f && hitDist > 2.2f) {
            float2 p1 = float2(uv.x * 210.0f + uv.y * 14.0f, uv.y * 16.0f - t * 6.8f);
            float c1 = floor(p1.x);
            float jitterX = (hash21(float2(c1, 7.13f)) - 0.5f) * 0.65f;
            float r1 = floor(p1.y + hash21(float2(c1, 19.7f)) * 13.0f);
            float seed = hash21(float2(c1, r1));
            if (seed > 0.86f) {
                float2 f = fract(p1);
                float thinX = smoothstep(0.065f, 0.008f, abs(f.x - (0.5f + jitterX * 0.4f)));
                float fadeY = smoothstep(0.05f, 0.45f, f.y) * smoothstep(0.95f, 0.55f, f.y);
                float depthMask = smoothstep(2.2f, 10.0f, hitDist);
                vol += float3(0.72f, 0.82f, 0.94f) * (thinX * fadeY * lightEnergy * depthMask * 0.14f);
            }
        }

        return vol;
    }

    kernel void trace_rt_neokyoto(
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
        float tanHalfFov = 0.58f;
        float2 uvUnj = (float2(gid) + 0.5f) / u.renderSize;
        float2 uv = (float2(gid) + 0.5f + u.jitter) / u.renderSize;
        float2 ndc = float2(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f);

        float3 ro = u.camPos.xyz;
        float3 rd = normalize(
            u.camForward.xyz
            + u.camRight.xyz * (ndc.x * aspect * tanHalfFov)
            + u.camUp.xyz * (ndc.y * tanHalfFov)
        );
        float3 primaryRO = ro;
        float3 primaryRD = rd;

        float3 accum = float3(0.0f);
        float3 throughput = float3(1.0f);
        float firstDepth = 1.0f;
        float firstDist = 115.0f;
        float2 firstMV = float2(0.0f);
        int maxBounces = (u.rtEffects != 0) ? 2 : 1;

        intersector<triangle_data, instancing> inter;
        intersector<triangle_data, instancing> shadowInter;
        shadowInter.accept_any_intersection(true);

        for (int bounce = 0; bounce < maxBounces; bounce++) {
            ray r;
            r.origin = ro;
            r.direction = rd;
            r.min_distance = 0.008f;
            r.max_distance = 120.0f;

            auto res = inter.intersect(r, args.accel, 0xff);
            if (res.type != intersection_type::triangle) {
                accum += throughput * sampleCyberNightSky(rd, u.time);
                break;
            }

            uint iid = min(res.instance_id, 8u);
            InstanceMeta inst = instances[iid];
            TriVertexNormals tn = triNormals[inst.triOffset + res.primitive_id];
            float2 b = res.triangle_barycentric_coord;
            float w0 = 1.0f - b.x - b.y;
            float3 localN = normalize(tn.n0.xyz * w0 + tn.n1.xyz * b.x + tn.n2.xyz * b.y);
            float3 worldN = normalize((inst.normalMat * float4(localN, 0.0f)).xyz);
            if (dot(worldN, rd) > 0.0f) worldN = -worldN;

            int subMat = int(round(tn.n0.w));
            float paramA = tn.n1.w;
            float paramB = tn.n2.w;

            float3 hitPos = ro + rd * res.distance;
            float3 localPos = (inst.invCurModel * float4(hitPos, 1.0f)).xyz;

            if (bounce == 0) {
                firstDist = res.distance;
                firstDepth = clamp(res.distance / 120.0f, 0.001f, 0.999f);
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
            evaluateNeoKyotoMaterial(subMat, inst.materialId, paramA, paramB, hitPos, localPos, worldN, u.time,
                                     albedo, emissive, metalTint, reflectivity, shininess);

            // Real BVH Ray-Traced Shadow toward nearest overhead streetlamp (grounding cars, bollards, skybridge!)
            float shadow = 1.0f;
            if (u.rtEffects != 0 && bounce == 0 && subMat <= 2 && res.distance < 48.0f) {
                float lampZ = clamp(round((hitPos.z + 6.0f) / 11.5f) * 11.5f - 6.0f, -6.0f, 51.5f);
                float lampX = (hitPos.x < 0.0f) ? -4.35f : 4.35f;
                float h1 = hash21(float2(gid) + float2(float(u.frameIndex & 31u) * 1.73f, 2.91f));
                float h2 = hash21(float2(gid) + float2(5.17f, float(u.frameIndex & 31u) * 2.13f));
                float3 targetL = float3(lampX + (h1 - 0.5f) * 0.35f, 5.72f, lampZ + (h2 - 0.5f) * 0.35f);
                float3 toL = targetL - hitPos;
                float lDist = length(toL);
                ray sr;
                sr.origin = hitPos + worldN * 0.015f;
                sr.direction = toL / max(lDist, 1e-4f);
                sr.min_distance = 0.01f;
                sr.max_distance = max(lDist - 0.45f, 0.05f);
                if (shadowInter.intersect(sr, args.accel, 0xff).type == intersection_type::triangle) {
                    shadow = 0.24f;
                }
            }

            float3 direct = shadeNeoKyotoDirect(
                hitPos, rd, worldN, albedo, emissive, metalTint, shininess,
                u.carLightA, u.carLightB, u.heroCarPos, u.keyLightPos.xyz, shadow
            );

            // Cinematic neon rain fog blending into distance
            float fog = exp(-res.distance * 0.0165f);
            float3 fogColor = mix(float3(0.025f, 0.042f, 0.068f), float3(0.055f, 0.032f, 0.088f), clamp(uvUnj.x, 0.0f, 1.0f));

            if (u.rtEffects != 0 && reflectivity > 0.14f && bounce + 1 < maxBounces) {
                float NdotV = max(dot(worldN, -rd), 0.0f);
                float fresnel = clamp(reflectivity * (0.28f + 0.72f * pow(1.0f - NdotV, 2.5f)) + 0.12f * reflectivity, 0.0f, 0.92f);
                accum += throughput * mix(fogColor, direct * (1.0f - fresnel * 0.65f), fog);
                throughput *= metalTint * fresnel * fog;
                ro = hitPos + worldN * 0.016f;
                rd = reflect(rd, worldN);
                if (max(throughput.x, max(throughput.y, throughput.z)) < 0.03f) break;
            } else {
                if (u.rtEffects != 0 && reflectivity > 0.18f) {
                    float3 skyEnv = sampleCyberNightSky(reflect(rd, worldN), u.time) * metalTint;
                    direct = mix(direct, skyEnv, reflectivity * 0.35f);
                }
                accum += throughput * mix(fogColor, direct, fog);
                break;
            }
        }

        // Add volumetric streetlamp fog cones, oncoming headlight beams & falling rain streaks
        accum += computeVolumetricAtmosphere(primaryRO, primaryRD, firstDist, uvUnj, u.time, u.carLightA, u.carLightB, u.keyLightPos.xyz);

        colorTex.write(half4(half3(accum), 1.0h), gid);
        depthTex.write(firstDepth, gid);
        motionTex.write(half4(half(firstMV.x), half(firstMV.y), 0.0h, 0.0h), gid);
    }
    """

    // MARK: - Multi-Pass Separable HDR Bloom Compute Kernels (Silky AAA Neon Glow Halos!)

    static let bloomShadersMSL = """
    #include <metal_stdlib>
    using namespace metal;

    static float3 brightExtract(float3 c) {
        float lum = dot(c, float3(0.2126f, 0.7152f, 0.0722f));
        float knee = max(lum - 0.82f, 0.0f);
        float soft = knee / (knee + 0.65f);
        return c * (soft * 1.45f) / max(lum, 1e-4f);
    }

    kernel void bloom_downsample(
        texture2d<half, access::sample> srcTex [[texture(0)]],
        texture2d<half, access::write> dstTex [[texture(1)]],
        uint2 gid [[thread_position_in_grid]])
    {
        uint w = dstTex.get_width();
        uint h = dstTex.get_height();
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler sLin(filter::linear, address::clamp_to_edge);
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        float2 dx = float2(1.0f / float(w), 0.0f) * 0.35f;
        float2 dy = float2(0.0f, 1.0f / float(h)) * 0.35f;

        float3 c = brightExtract(float3(srcTex.sample(sLin, uv).rgb)) * 0.40f
                 + brightExtract(float3(srcTex.sample(sLin, uv + dx + dy).rgb)) * 0.15f
                 + brightExtract(float3(srcTex.sample(sLin, uv - dx + dy).rgb)) * 0.15f
                 + brightExtract(float3(srcTex.sample(sLin, uv + dx - dy).rgb)) * 0.15f
                 + brightExtract(float3(srcTex.sample(sLin, uv - dx - dy).rgb)) * 0.15f;

        dstTex.write(half4(half3(c), 1.0h), gid);
    }

    kernel void bloom_blur_h(
        texture2d<half, access::sample> srcTex [[texture(0)]],
        texture2d<half, access::write> dstTex [[texture(1)]],
        uint2 gid [[thread_position_in_grid]])
    {
        uint w = dstTex.get_width();
        uint h = dstTex.get_height();
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler sLin(filter::linear, address::clamp_to_edge);
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        float tx = 1.0f / float(w);

        const float weights[5] = { 0.227027f, 0.1945946f, 0.1216216f, 0.054054f, 0.016216f };
        const float offs[5] = { 0.0f, 1.45f, 3.35f, 5.65f, 8.25f };
        float3 sum = float3(srcTex.sample(sLin, uv).rgb) * weights[0];
        for (int i = 1; i < 5; i++) {
            float o = offs[i] * tx;
            sum += float3(srcTex.sample(sLin, uv + float2(o, 0.0f)).rgb) * weights[i];
            sum += float3(srcTex.sample(sLin, uv - float2(o, 0.0f)).rgb) * weights[i];
        }
        dstTex.write(half4(half3(sum), 1.0h), gid);
    }

    kernel void bloom_blur_v(
        texture2d<half, access::sample> srcTex [[texture(0)]],
        texture2d<half, access::write> dstTex [[texture(1)]],
        uint2 gid [[thread_position_in_grid]])
    {
        uint w = dstTex.get_width();
        uint h = dstTex.get_height();
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler sLin(filter::linear, address::clamp_to_edge);
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        float ty = 1.0f / float(h);

        const float weights[5] = { 0.227027f, 0.1945946f, 0.1216216f, 0.054054f, 0.016216f };
        const float offs[5] = { 0.0f, 1.45f, 3.35f, 5.65f, 8.25f };
        float3 sum = float3(srcTex.sample(sLin, uv).rgb) * weights[0];
        for (int i = 1; i < 5; i++) {
            float o = offs[i] * ty;
            sum += float3(srcTex.sample(sLin, uv + float2(0.0f, o)).rgb) * weights[i];
            sum += float3(srcTex.sample(sLin, uv - float2(0.0f, o)).rgb) * weights[i];
        }
        dstTex.write(half4(half3(sum), 1.0h), gid);
    }
    """
}
