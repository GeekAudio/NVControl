import Foundation
import Metal
import simd

// MARK: - Speedway Garage RTX (3DMark Speed Way–Inspired Industrial Racing Showroom)
// Features:
//  - Cook-Torrance GGX PBR BRDF + Dual-Layer Automotive Clearcoat
//  - Roughness-Guided Glossy BVH RT Reflections (denoised temporally by NVIDIA DLSS 4!)
//  - 2-Ray Soft Area Shadows (moving overhead gantry spotlight) + Short-Range RTAO Contact Shadows
//  - Real High-Poly Open-Licensed 3D Assets (~520,000+ BVH tris):
//      * Ferrari 458 Italia (242k tris, CC BY 4.0) on central illuminated hydraulic turntable
//      * Khronos Concept Hypercar (165k tris, CC BY 4.0) in adjacent cyan diagnostic bay
//      * Khronos DamagedHelmet (15k tris + REAL 1024x1024 Albedo/MetallicRoughness/Emissive PBR textures!)
//      * Stanford Dragon (91k tris) liquid-chrome VIP trophy sculpture
//  - 4 Choreographed 3DMark Cinema Camera Cuts (20s Graphics Test / continuous Stress Test loop)

enum SpeedwayGarageSceneBuilder {
    static let instanceCount = 7

    struct DynamicFrameState {
        var models: [simd_float4x4]
        var gantryLightPos: SIMD3<Float>
        var heroCarPos: SIMD4<Float>
    }

    static func buildMeshes() -> (blasMeshes: [RTMeshData], instanceBlasIndices: [Int]) {
        let floor = makeGarageFloorAndBays()                                       // BLAS 0 -> Instance 0
        let hall = makeIndustrialGarageHall()                                      // BLAS 1 -> Instance 1
        let gantry = makeOverheadGantryCrane()                                     // BLAS 2 -> Instance 2
        let ferrari = NVMeshLoader.loadBundledMesh(named: "ferrari_458") ?? makeFallbackPlinthObj()  // BLAS 3 -> Instance 3
        let concept = NVMeshLoader.loadBundledMesh(named: "car_concept") ?? makeFallbackPlinthObj()  // BLAS 4 -> Instance 4
        let helmet = NVMeshLoader.loadBundledMesh(named: "damaged_helmet") ?? makeFallbackPlinthObj()// BLAS 5 -> Instance 5
        let dragon = NVMeshLoader.loadBundledMesh(named: "stanford_dragon") ?? makeFallbackPlinthObj()// BLAS 6 -> Instance 6

        return (
            blasMeshes: [floor, hall, gantry, ferrari, concept, helmet, dragon],
            instanceBlasIndices: [0, 1, 2, 3, 4, 5, 6]
        )
    }

    static func computeDynamicState(t: Float) -> DynamicFrameState {
        let id = matrix_identity_float4x4

        // Moving overhead industrial gantry crane gliding smoothly across skylight rails!
        // Casts real dynamic moving BVH soft shadows across both supercars & epoxy floor.
        let gantryZ = 2.2 + sin(t * 0.34) * 3.8
        let gantryM = RTMath.makeTranslation(SIMD3<Float>(0, 0, gantryZ))
        let gantryLight = SIMD3<Float>(sin(t * 0.28) * 1.6, 5.45, gantryZ)

        // Hero Ferrari 458 Italia resting on central illuminated hydraulic turntable (slow subtle turntable display rotation!)
        let heroPos = SIMD3<Float>(0.35, 0.06, 2.15)
        let heroYaw: Float = -0.55 + sin(t * 0.14) * 0.18
        let ferrariM = RTMath.makeTranslation(heroPos) * RTMath.makeRotationY(heroYaw)

        // Adjacent Bay Khronos Concept Hypercar (diagonal showroom stance over glowing cyan pit bay)
        let conceptM = RTMath.makeTranslation(SIMD3<Float>(-5.15, 0.0, 5.85)) * RTMath.makeRotationY(0.32)

        // Hero PBR-Textured Khronos DamagedHelmet floating gently above foreground tech plinth
        let helmetPos = SIMD3<Float>(-2.85, 1.30 + sin(t * 1.4) * 0.025, -0.75)
        let helmetM = RTMath.makeTranslation(helmetPos) * RTMath.makeRotationY(0.45 + t * 0.38) * RTMath.makeRotationX(-0.08)

        // Liquid-Chrome Stanford Dragon Trophy rotating gently on VIP corner pedestal
        let dragonPos = SIMD3<Float>(5.25, 1.54, 4.95)
        let dragonM = RTMath.makeTranslation(dragonPos) * RTMath.makeRotationY(-0.85 + t * 0.25)

        return DynamicFrameState(
            models: [id, id, gantryM, ferrariM, conceptM, helmetM, dragonM],
            gantryLightPos: gantryLight,
            heroCarPos: SIMD4<Float>(heroPos.x, heroPos.y, heroPos.z, heroYaw)
        )
    }

    /// 3DMark-style 4-Cut Choreographed Camera Sequence (each cut 5.0s -> 20.0s full cycle!)
    /// Returns `(camera, cutIndex)` so DLSS resets cleanly for 1 frame on each hard camera cut.
    static func computeCamera(
        t: Float,
        benchmarkDuration: Double,
        benchmarkActive: Bool,
        userOrbitActive: Bool,
        userYaw: Float,
        userPitch: Float,
        userDistance: Float,
        mode: GPUDemoMode
    ) -> (camera: CameraBasis, cutIndex: Int) {
        let heroAnchor = SIMD3<Float>(0.35, 0.82, 2.15)
        if userOrbitActive && !benchmarkActive && mode != .dlssSplit {
            let dist = max(2.6, min(userDistance * 1.15, 12.5))
            let x = heroAnchor.x + sin(userYaw) * cos(userPitch) * dist
            let y = max(0.38, heroAnchor.y + sin(userPitch) * dist)
            let z = heroAnchor.z - cos(userYaw) * cos(userPitch) * dist
            return (CameraBasis.lookAt(eye: SIMD3<Float>(x, y, z), target: heroAnchor), -1)
        }

        let cycleDur: Float = 20.0
        let localT = t.truncatingRemainder(dividingBy: cycleDur)
        let cut = min(3, max(0, Int(localT / 5.0)))
        let u = (localT - Float(cut) * 5.0) / 5.0 // 0..1 smooth progress inside this cut
        let s = u * u * (3.0 - 2.0 * u)            // cubic ease

        switch cut {
        case 0:
            // Cut 1 (0–5s): Low tire-level sweeping hero dolly around Ferrari 458 rear diffuser, crimson taillights & mirror epoxy floor!
            let eye = SIMD3<Float>(
                mixF(-3.15, 2.65, s),
                mixF(0.68, 1.05, s),
                mixF(-2.65, -1.95, s)
            )
            let target = SIMD3<Float>(
                mixF(0.20, 0.45, s),
                mixF(0.62, 0.78, s),
                mixF(2.15, 2.25, s)
            )
            return (CameraBasis.lookAt(eye: eye, target: target), 0)

        case 1:
            // Cut 2 (5–10s): Macro PBR Showcase — intimate pan across real-textured DamagedHelmet -> gliding onto Ferrari 458 glossy crimson hood!
            let eye = SIMD3<Float>(
                mixF(-3.75, -1.15, s),
                mixF(1.42, 1.34, s),
                mixF(-2.05, -1.25, s)
            )
            let target = SIMD3<Float>(
                mixF(-2.82, 0.15, s),
                mixF(1.28, 0.84, s),
                mixF(-0.72, 1.85, s)
            )
            return (CameraBasis.lookAt(eye: eye, target: target), 1)

        case 2:
            // Cut 3 (10–15s): Wide Dual-Bay Industrial Showroom Track — Ferrari 458 + Concept Hypercar + Dyno Wall + Golden Skylight Shafts!
            let eye = SIMD3<Float>(
                mixF(4.85, 1.25, s),
                mixF(1.45, 1.85, s),
                mixF(-2.55, -4.45, s)
            )
            let target = SIMD3<Float>(
                mixF(-1.45, -1.15, s),
                mixF(0.95, 1.25, s),
                mixF(3.85, 5.10, s)
            )
            return (CameraBasis.lookAt(eye: eye, target: target), 2)

        default:
            // Cut 4 (15–20s): Dramatic High Industrial Crane Shot descending from skylight steel trusses overlooking entire garage!
            let eye = SIMD3<Float>(
                mixF(-5.20, 4.45, s),
                mixF(4.65, 2.35, s),
                mixF(-4.85, -3.25, s)
            )
            let target = SIMD3<Float>(
                mixF(0.25, 0.35, s),
                mixF(0.85, 0.95, s),
                mixF(3.20, 2.55, s)
            )
            return (CameraBasis.lookAt(eye: eye, target: target), 3)
        }
    }

    private static func mixF(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * t
    }

    // MARK: - Industrial Cyber-Racing Garage Geometry Builders
    // Sub-material codes:
    //   0  = Wet polished epoxy concrete garage floor (tire scuffs, bay borders, oil/water glossy patches)
    //   1  = Brushed steel hydraulic turntable deck & plinth tops
    //   2  = Ribbed industrial concrete / corrugated metal garage walls
    //   3  = Cyan diagnostic pit LED strips & accent tubes
    //   4  = Warm amber/orange industrial warning beacons & dyno highlights
    //   5  = NVIDIA emerald turntable ring & accent LED bars
    //   6  = Warm halogen overhead skylight / gantry lamp emitters
    //   7  = Dark gunmetal structural steel I-beams, columns, trusses, tool cabinets, tires
    //   8  = Primary clearcoat automotive paint (Ferrari 458 Rosso Corsa / Concept Hypercar Satin Silver)
    //   9  = Tinted automotive glass & glass showroom window panes
    //  10  = Blazing LED car headlights
    //  11  = Glowing crimson LED car taillights
    //  12  = Giant Animated Back-Wall Cyber-Dyno Telemetry Screen
    //  14  = Gloss carbon fiber trim / secondary car panels
    //  15  = Polished chrome alloy rims, mirrors & Stanford Dragon liquid-chrome sculpture
    //  16  = Anodized crimson brake calipers
    //  17  = REAL UV-TEXTURED PBR DamagedHelmet (samples helmetAlbedoTex, helmetMRTex, helmetEmissiveTex!)

    private static func makeGarageFloorAndBays() -> RTMeshData {
        var m = RTMeshData()
        // Main polished epoxy concrete floor (22m x 26m)
        m.addFlatQuad(
            SIMD3(-11.0, 0.0, -10.0),
            SIMD3(-11.0, 0.0, 16.0),
            SIMD3(11.0, 0.0, 16.0),
            SIMD3(11.0, 0.0, -10.0),
            subMat: 0
        )

        // Central circular illuminated hydraulic turntable platform under the Ferrari 458 (center 0.35, 2.15)
        let cx: Float = 0.35, cz: Float = 2.15, rad: Float = 2.95
        let segs = 48
        let up = SIMD3<Float>(0, 1, 0)
        for i in 0..<segs {
            let a0 = Float(i) / Float(segs) * Float.pi * 2.0
            let a1 = Float(i + 1) / Float(segs) * Float.pi * 2.0
            let c0 = cos(a0), s0 = sin(a0), c1 = cos(a1), s1 = sin(a1)
            let p0 = SIMD3<Float>(cx + c0 * rad, 0.06, cz + s0 * rad)
            let p1 = SIMD3<Float>(cx + c1 * rad, 0.06, cz + s1 * rad)
            let b0 = SIMD3<Float>(cx + c0 * (rad + 0.06), 0.0, cz + s0 * (rad + 0.06))
            let b1 = SIMD3<Float>(cx + c1 * (rad + 0.06), 0.0, cz + s1 * (rad + 0.06))
            // Brushed steel deck top
            m.addTri(SIMD3(cx, 0.06, cz), p1, p0, up, up, up, subMat: 1)
            // Glowing NVIDIA emerald bevel rim!
            let rimN = simd_normalize(SIMD3<Float>((c0 + c1) * 0.5, 0.35, (s0 + s1) * 0.5))
            m.addTri(b0, p0, p1, rimN, rimN, rimN, subMat: 5, paramA: 1.0, paramB: 1.9)
            m.addTri(b0, p1, b1, rimN, rimN, rimN, subMat: 5, paramA: 1.0, paramB: 1.9)
        }

        // Recessed cyan LED pit strips flanking the Concept Hypercar inspection bay
        m.addBox(min: SIMD3(-6.75, 0.004, 2.6), max: SIMD3(-6.58, 0.020, 9.0), subMat: 3, paramA: 1.0, paramB: 1.8)
        m.addBox(min: SIMD3(-3.65, 0.004, 2.6), max: SIMD3(-3.48, 0.020, 9.0), subMat: 3, paramA: 1.0, paramB: 1.8)

        // Steel floor drainage trench grates running across the front entrance
        m.addBox(min: SIMD3(-8.5, 0.002, -4.4), max: SIMD3(8.5, 0.018, -3.9), subMat: 7)

        // Foreground tech display pedestal for Khronos DamagedHelmet (-2.85, -0.75)
        m.addCylinderY(center: SIMD3(-2.85, 0.0, -0.75), radius: 0.48, height: 0.10, segments: 24, subMat: 7)
        m.addCylinderY(center: SIMD3(-2.85, 0.10, -0.75), radius: 0.34, height: 0.78, segments: 24, subMat: 1)
        m.addCylinderY(center: SIMD3(-2.85, 0.88, -0.75), radius: 0.42, height: 0.06, segments: 24, subMat: 3, paramA: 1.0, paramB: 1.7)
        // Top cap
        for i in 0..<24 {
            let a0 = Float(i) / 24.0 * Float.pi * 2.0
            let a1 = Float(i + 1) / 24.0 * Float.pi * 2.0
            m.addTri(
                SIMD3(-2.85, 0.94, -0.75),
                SIMD3(-2.85 + cos(a1) * 0.42, 0.94, -0.75 + sin(a1) * 0.42),
                SIMD3(-2.85 + cos(a0) * 0.42, 0.94, -0.75 + sin(a0) * 0.42),
                up, up, up, subMat: 1
            )
        }

        // VIP corner marble & warm-amber display plinth for Stanford Dragon (5.25, 4.95)
        m.addBox(min: SIMD3(4.25, 0.0, 4.05), max: SIMD3(6.25, 0.86, 5.85), subMat: 1)
        m.addBox(min: SIMD3(4.22, 0.82, 4.02), max: SIMD3(6.28, 0.88, 5.88), subMat: 4, paramA: 1.0, paramB: 1.6)

        return m
    }

    private static func makeIndustrialGarageHall() -> RTMeshData {
        var m = RTMeshData()

        // Back architectural wall (z = 13.5) & Left concrete/corrugated wall (x = -9.8) & Front entrance header (z = -9.6)
        m.addBox(min: SIMD3(-10.2, 0.0, 13.4), max: SIMD3(10.2, 7.2, 14.0), subMat: 2)
        m.addBox(min: SIMD3(-10.2, 0.0, -9.8), max: SIMD3(-9.6, 7.2, 13.8), subMat: 2)
        m.addBox(min: SIMD3(-10.2, 4.8, -10.0), max: SIMD3(10.2, 7.2, -9.4), subMat: 2)

        // Right Showroom Floor-to-Ceiling Glass Window Wall (x = +9.6) with dark steel mullions looking out to sunset dusk!
        m.addBox(min: SIMD3(9.45, 0.0, -9.6), max: SIMD3(9.95, 0.65, 13.6), subMat: 2)
        m.addBox(min: SIMD3(9.45, 6.25, -9.6), max: SIMD3(9.95, 7.2, 13.6), subMat: 2)
        for i in 0..<7 {
            let mz = -8.5 + Float(i) * 3.6
            m.addBox(min: SIMD3(9.42, 0.65, mz - 0.14), max: SIMD3(9.88, 6.25, mz + 0.14), subMat: 7)
        }
        // Horizontal window transom bar
        m.addBox(min: SIMD3(9.46, 3.65, -9.4), max: SIMD3(9.84, 3.85, 13.4), subMat: 7)

        // Heavy Industrial Structural Steel Columns lining both sides + Overhead Roof Skylight Trusses!
        let colZs: [Float] = [-5.5, 0.5, 6.5, 12.2]
        for z in colZs {
            for side: Float in [-1.0, 1.0] {
                let x = side * 9.15
                m.addBox(min: SIMD3(x - 0.34, 0.0, z - 0.34), max: SIMD3(x + 0.34, 6.8, z + 0.34), subMat: 7)
                // Illuminated vertical accent strip on inner column face
                let lx0: Float = side < 0 ? (x + 0.32) : (x - 0.38)
                let lx1: Float = side < 0 ? (x + 0.38) : (x - 0.32)
                m.addBox(min: SIMD3(lx0, 1.0, z - 0.06), max: SIMD3(lx1, 5.4, z + 0.06), subMat: (side < 0 ? 3 : 4), paramA: z, paramB: 1.5)
            }
            // Heavy Overhead Roof Steel Truss Beam spanning x = -9.6..+9.6 (leaves open skylight gaps between beams!)
            m.addBox(min: SIMD3(-9.6, 6.45, z - 0.32), max: SIMD3(9.6, 7.05, z + 0.32), subMat: 7)
            // Suspended warm-white industrial LED light bar hanging underneath each truss
            m.addBox(min: SIMD3(-5.8, 6.26, z - 0.14), max: SIMD3(5.8, 6.42, z + 0.14), subMat: 6, paramA: z, paramB: 1.9)
        }

        // Solid Roof Side Wings leaving massive central Skylight Atrium open to the sunset/dusk sky!
        m.addBox(min: SIMD3(-10.2, 6.95, -10.0), max: SIMD3(-4.6, 7.35, 14.0), subMat: 7)
        m.addBox(min: SIMD3(4.6, 6.95, -10.0), max: SIMD3(10.2, 7.35, 14.0), subMat: 7)

        // Longitudinal Gantry Crane Side Rails at y = 5.75
        m.addBox(min: SIMD3(-8.8, 5.60, -8.5), max: SIMD3(-8.45, 5.95, 13.0), subMat: 7)
        m.addBox(min: SIMD3(8.45, 5.60, -8.5), max: SIMD3(8.8, 5.95, 13.0), subMat: 7)

        // Left Cantilevered Industrial Mezzanine Catwalk (y = 3.85) with safety railing
        m.addBox(min: SIMD3(-9.6, 3.70, -4.0), max: SIMD3(-7.4, 3.92, 13.2), subMat: 7)
        m.addBox(min: SIMD3(-7.48, 4.78, -4.0), max: SIMD3(-7.38, 4.86, 13.2), subMat: 7)
        m.addBox(min: SIMD3(-7.48, 4.30, -4.0), max: SIMD3(-7.38, 4.36, 13.2), subMat: 7)
        for i in 0..<8 {
            let pz = -3.6 + Float(i) * 2.3
            m.addBox(min: SIMD3(-7.48, 3.92, pz - 0.04), max: SIMD3(-7.38, 4.86, pz + 0.04), subMat: 7)
        }

        // Giant Animated Back-Wall Cyber-Dyno Telemetry Screen (z = 13.35, x = -5.4..+5.4, y = 1.45..5.25)
        m.addBox(min: SIMD3(-5.65, 1.25, 13.18), max: SIMD3(5.65, 5.45, 13.42), subMat: 7)
        m.addFlatQuad(
            SIMD3(-5.40, 1.45, 13.15),
            SIMD3(-5.40, 5.25, 13.15),
            SIMD3(5.40, 5.25, 13.15),
            SIMD3(5.40, 1.45, 13.15),
            subMat: 12,
            paramA: 1.0,
            paramB: 1.0
        )
        m.addBox(min: SIMD3(-5.65, 5.45, 13.12), max: SIMD3(5.65, 5.58, 13.38), subMat: 5, paramA: 0, paramB: 2.0)

        // Workshop tool chests & diagnostic server racks along left wall under mezzanine
        for i in 0..<4 {
            let tz = -1.5 + Float(i) * 3.4
            m.addBox(min: SIMD3(-9.5, 0.0, tz - 1.1), max: SIMD3(-8.45, 1.45, tz + 1.1), subMat: 7)
            m.addBox(min: SIMD3(-8.45, 1.12, tz - 0.9), max: SIMD3(-8.40, 1.26, tz + 0.9), subMat: (i % 2 == 0 ? 5 : 4), paramA: Float(i), paramB: 1.3)
        }

        return m
    }

    private static func makeOverheadGantryCrane() -> RTMeshData {
        var m = RTMeshData()
        // Moving yellow/gunmetal overhead gantry bridge + glowing warm spotlight rig
        m.addBox(min: SIMD3(-8.65, 5.65, -0.35), max: SIMD3(8.65, 6.08, 0.35), subMat: 7)
        // Amber industrial caution edge stripe on gantry
        m.addBox(min: SIMD3(-8.5, 5.62, -0.38), max: SIMD3(8.5, 5.74, -0.33), subMat: 4, paramA: 1.0, paramB: 1.4)
        // Central spotlight carriage housing + bright warm-white area emitter
        m.addBox(min: SIMD3(-1.45, 5.32, -0.46), max: SIMD3(1.45, 5.68, 0.46), subMat: 7)
        m.addBox(min: SIMD3(-1.20, 5.24, -0.32), max: SIMD3(1.20, 5.33, 0.32), subMat: 6, paramA: 1.0, paramB: 3.2)
        return m
    }

    private static func makeFallbackPlinthObj() -> RTMeshData {
        var m = RTMeshData()
        m.addBox(min: SIMD3(-0.4, 0, -0.4), max: SIMD3(0.4, 0.8, 0.4), subMat: 8)
        return m
    }

    // MARK: - Speedway Garage RTX Shader: Cook-Torrance GGX PBR + Glossy RT + RTAO + Real Textured DamagedHelmet
    // Strictly Mesa-NAK Safe: 2 intersect() call sites, 0 bool structs, 16-byte aligned TriUVPacked!

    static let rtShaderMSL = """
    #include <metal_stdlib>
    using namespace metal;
    using namespace metal::raytracing;

    struct RTSceneArgs {
        instance_acceleration_structure accel;
    };

    struct TriVertexNormals {
        float4 n0; // xyz = normal0, w = subMatId
        float4 n1; // xyz = normal1, w = paramA
        float4 n2; // xyz = normal2, w = paramB
    };

    struct TriUVPacked {
        float4 uv01; // (u0, v0, u1, v1)
        float4 uv2p; // (u2, v2, 0, 0)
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
        return mix(
            mix(hash21(i), hash21(i + float2(1.0f, 0.0f)), f.x),
            mix(hash21(i + float2(0.0f, 1.0f)), hash21(i + float2(1.0f, 1.0f)), f.x),
            f.y
        );
    }

    static float fbm3(float2 p) {
        float v = 0.0f;
        float a = 0.5f;
        for (int k = 0; k < 3; k++) {
            v += a * vnoise(p);
            p = p * 2.05f + float2(11.3f, 7.1f);
            a *= 0.5f;
        }
        return v;
    }

    // Golden-Hour Sunset + Dusk Blue Industrial Skylight Environment (Speed Way mood!)
    static float3 sampleSpeedwaySky(float3 rd) {
        float h = clamp(rd.y * 1.15f + 0.08f, 0.0f, 1.0f);
        float3 horizon = float3(0.42f, 0.24f, 0.14f);
        float3 zenith  = float3(0.045f, 0.085f, 0.165f);
        float3 col = mix(horizon, zenith, pow(h, 0.55f));
        // Golden sunset directional sun glow pouring through right showroom glass & skylights!
        float3 sunDir = normalize(float3(0.76f, 0.34f, 0.24f));
        float sunDot = max(dot(rd, sunDir), 0.0f);
        col += float3(2.8f, 1.55f, 0.72f) * pow(sunDot, 28.0f) * 1.4f;
        col += float3(1.25f, 0.62f, 0.28f) * pow(sunDot, 5.0f) * 0.55f;
        // Cool studio skylight softbox bounce overhead
        col += float3(0.18f, 0.34f, 0.52f) * smoothstep(0.35f, 0.95f, rd.y) * 0.85f;
        return col;
    }

    // Cook-Torrance GGX Physically-Based Direct Lighting Evaluation
    static float3 evalGGXLight(
        float3 N,
        float3 V,
        float3 L,
        float3 radiance,
        float3 albedo,
        float metallic,
        float roughness,
        float clearcoat)
    {
        float NdotL = max(dot(N, L), 0.0f);
        if (NdotL <= 0.0001f) return float3(0.0f);
        float NdotV = max(dot(N, V), 0.001f);
        float3 H = normalize(V + L);
        float NdotH = max(dot(N, H), 0.0f);
        float VdotH = max(dot(V, H), 0.0f);

        float3 F0 = mix(float3(0.04f), albedo, metallic);
        float3 F = F0 + (1.0f - F0) * pow(1.0f - VdotH, 5.0f);

        float a = max(roughness * roughness, 0.004f);
        float a2 = a * a;
        float denom = (NdotH * NdotH * (a2 - 1.0f) + 1.0f);
        float D = a2 / (3.14159265f * denom * denom + 1e-5f);

        float k = (roughness + 1.0f);
        k = (k * k) * 0.125f;
        float gV = NdotV / (NdotV * (1.0f - k) + k);
        float gL = NdotL / (NdotL * (1.0f - k) + k);
        float G = gV * gL;

        float3 spec = (D * G * F) / max(4.0f * NdotV * NdotL, 0.001f);
        float3 kD = (1.0f - F) * (1.0f - metallic);
        float3 diff = kD * albedo / 3.14159265f;

        // Dual-layer automotive clearcoat specular lobe (Ferrari 458 / Concept Hypercar!)
        float3 coatSpec = float3(0.0f);
        if (clearcoat > 0.05f) {
            float ca = 0.045f * 0.045f;
            float cd = (NdotH * NdotH * (ca - 1.0f) + 1.0f);
            float Dc = ca / (3.14159265f * cd * cd + 1e-5f);
            float Fc = 0.04f + 0.96f * pow(1.0f - VdotH, 5.0f);
            coatSpec = float3(Dc * Fc * 0.25f * clearcoat);
        }

        return (diff + spec + coatSpec) * radiance * NdotL;
    }

    // Animated Back-Wall Cyber-Dyno Telemetry Display (torque curve, NVIDIA emerald HUD rings, scanlines)
    static float3 evaluateDynoScreen(float3 wp, float t) {
        float2 uv = float2((wp.x + 5.40f) / 10.80f, (wp.y - 1.45f) / 3.80f);
        uv = clamp(uv, 0.0f, 1.0f);
        float3 bg = float3(0.016f, 0.022f, 0.032f);

        // Subtle technical telemetry grid
        float2 g = abs(fract(uv * float2(18.0f, 8.0f)) - 0.5f);
        float grid = smoothstep(0.035f, 0.008f, min(g.x, g.y)) * 0.24f;

        // Animated GPU Power/Torque Dyno curve spanning left 62% of screen
        float curveMask = step(0.06f, uv.x) * step(uv.x, 0.64f);
        float xNorm = (uv.x - 0.06f) / 0.58f;
        float curve1Y = 0.22f + 0.52f * pow(sin(xNorm * 2.35f + 0.2f), 0.7f) + 0.04f * sin(xNorm * 14.0f - t * 3.0f);
        float curve2Y = 0.18f + 0.44f * xNorm + 0.06f * sin(xNorm * 9.0f - t * 2.2f);
        float c1 = smoothstep(0.018f, 0.003f, abs(uv.y - curve1Y)) * curveMask;
        float c2 = smoothstep(0.015f, 0.003f, abs(uv.y - curve2Y)) * curveMask;
        float fill1 = step(uv.y, curve1Y) * curveMask * 0.14f * smoothstep(0.10f, curve1Y, uv.y);

        // Right-side Dual Circular Telemetry Gauges (RPM / RTX Throughput)
        float2 pG = (uv - float2(0.81f, 0.52f)) * float2(2.6f, 1.0f);
        float rG = length(pG);
        float outerRing = smoothstep(0.026f, 0.005f, abs(rG - 0.34f));
        float innerRing = smoothstep(0.018f, 0.004f, abs(rG - 0.24f));
        float sweep = atan2(pG.y, pG.x);
        float arc = step(sin(sweep - t * 1.8f), 0.55f);

        float border = max(smoothstep(0.016f, 0.003f, min(uv.x, 1.0f - uv.x)),
                           smoothstep(0.032f, 0.006f, min(uv.y, 1.0f - uv.y)));
        float scan = 0.90f + 0.10f * sin(uv.y * 110.0f - t * 5.0f);

        float3 col = bg + float3(0.08f, 0.24f, 0.32f) * grid;
        col += float3(0.46f, 0.94f, 0.06f) * (c1 * 1.9f + fill1 + outerRing * (0.45f + 1.35f * arc));
        col += float3(0.10f, 0.85f, 1.00f) * (c2 * 1.6f + innerRing * 1.3f);
        col += float3(0.46f, 0.90f, 0.08f) * border * 1.4f;
        return col * scan;
    }

    static void evaluateSpeedwayMaterial(
        int subMat,
        uint instMatId,
        float paramA,
        float paramB,
        float3 wp,
        float3 lp,
        float2 uv,
        texture2d<float> helmetAlbedoTex,
        texture2d<float> helmetMRTex,
        texture2d<float> helmetEmissiveTex,
        thread float3 &worldN,
        float t,
        thread float3 &albedo,
        thread float3 &emissive,
        thread float &metallic,
        thread float &roughness,
        thread float &clearcoat)
    {
        emissive = float3(0.0f);
        metallic = 0.0f;
        roughness = 0.45f;
        clearcoat = 0.0f;
        albedo = float3(0.12f);

        if (subMat == 0) {
            // POLISHED WET EPOXY CONCRETE GARAGE FLOOR WITH SAFETY BAY STRIPES & GLOSSY PATCHES
            float2 gp = wp.xz;
            float n = fbm3(gp * 0.42f);
            float fine = vnoise(gp * 9.0f) * 0.5f + vnoise(gp * 24.0f) * 0.5f;
            float2 tile = fract(gp * 0.35f);
            float joint = smoothstep(0.982f, 0.996f, max(tile.x, tile.y));
            float wetPatch = smoothstep(0.38f, 0.68f, n);

            float3 concrete = mix(float3(0.058f, 0.064f, 0.072f), float3(0.125f, 0.132f, 0.142f), n * 0.65f + fine * 0.35f);
            concrete *= (1.0f - joint * 0.50f);

            // Painted industrial safety bay box lines around central bay & driveway
            float laneA = smoothstep(0.06f, 0.015f, abs(gp.x + 3.15f)) * step(-3.2f, gp.y) * step(gp.y, 9.8f);
            float laneB = smoothstep(0.06f, 0.015f, abs(gp.x - 3.85f)) * step(-3.2f, gp.y) * step(gp.y, 9.8f);
            float hazardDiag = step(0.5f, fract((gp.x + gp.y) * 1.4f));
            float frontStrip = smoothstep(0.18f, 0.03f, abs(gp.y + 3.45f)) * step(-8.2f, gp.x) * step(gp.x, 8.2f);
            concrete = mix(concrete, float3(0.74f, 0.56f, 0.10f) * (0.65f + 0.35f * fine), clamp(laneA + laneB, 0.0f, 1.0f) * 0.72f);
            concrete = mix(concrete, float3(0.76f, 0.52f, 0.06f) * hazardDiag, frontStrip * 0.68f);

            // Subtle epoxy micro-normal variation
            float2 mb = float2(vnoise(gp * 16.0f) - 0.5f, vnoise(gp * 16.0f + 7.4f) - 0.5f) * mix(0.028f, 0.006f, wetPatch);
            worldN = normalize(worldN + float3(mb.x, 0.0f, mb.y));

            albedo = concrete;
            metallic = 0.04f;
            roughness = mix(0.34f, 0.09f, wetPatch);
            clearcoat = mix(0.25f, 0.85f, wetPatch);
        } else if (subMat == 1) {
            // Brushed Anodized Steel Hydraulic Turntable Deck & Pedestals
            float brush = 0.86f + 0.14f * sin(length(wp.xz - float2(0.35f, 2.15f)) * 45.0f);
            albedo = float3(0.18f, 0.20f, 0.23f) * brush;
            metallic = 0.85f;
            roughness = 0.22f;
        } else if (subMat == 2) {
            // Architectural Ribbed Concrete & Corrugated Steel Garage Walls
            float coord = (abs(worldN.x) > 0.5f) ? wp.z : wp.x;
            float rib = 0.85f + 0.15f * sin(coord * 14.0f);
            float panelY = smoothstep(0.96f, 0.99f, fract(wp.y * 0.45f));
            float stain = fbm3(float2(coord, wp.y) * 0.55f);
            albedo = mix(float3(0.085f, 0.092f, 0.105f), float3(0.145f, 0.152f, 0.165f), stain) * rib * (1.0f - panelY * 0.45f);
            metallic = 0.22f;
            roughness = 0.58f;
        } else if (subMat == 3) {
            // Cyan Diagnostic Pit LED Strip
            albedo = float3(0.08f, 0.28f, 0.34f);
            emissive = float3(0.14f, 1.55f, 2.05f) * max(paramB, 1.0f);
            roughness = 0.25f;
        } else if (subMat == 4) {
            // Warm Amber Industrial Caution Accent / Turn Signal
            albedo = float3(0.38f, 0.22f, 0.06f);
            emissive = float3(2.25f, 1.15f, 0.24f) * max(paramB, 1.0f);
            roughness = 0.25f;
        } else if (subMat == 5) {
            // NVIDIA Emerald Turntable Ring & Wall Bar
            albedo = float3(0.10f, 0.28f, 0.04f);
            emissive = float3(0.55f, 1.95f, 0.08f) * max(paramB, 1.0f);
            roughness = 0.22f;
        } else if (subMat == 6) {
            // Overhead Warm-White Studio / Halogen Light Bars
            albedo = float3(0.98f, 0.94f, 0.86f);
            emissive = float3(2.65f, 2.28f, 1.72f) * max(paramB, 1.0f);
            roughness = 0.20f;
        } else if (subMat == 7) {
            // Dark Gunmetal Structural Steel / Tires / Mechanical Parts
            float grain = 0.88f + 0.12f * vnoise((wp.xy + wp.zy) * 16.0f);
            albedo = float3(0.055f, 0.060f, 0.068f) * grain;
            metallic = 0.48f;
            roughness = 0.52f;
        } else if (subMat == 8) {
            // SCULPTED AUTOMOTIVE METALLIC CLEARCOAT PAINT (Hero Ferrari 458 + Concept Hypercar!)
            float flake = 0.96f + 0.04f * vnoise((lp.xz + lp.xy) * 38.0f);
            if (instMatId == 3u) {
                // Ferrari 458 Italia: Deep Iconic Rosso Corsa Metallic Pearl + Mirror Clearcoat!
                albedo = float3(0.62f, 0.025f, 0.032f) * flake;
                metallic = 0.35f;
                roughness = 0.16f;
                clearcoat = 1.0f;
            } else {
                // Khronos Concept Hypercar: Liquid Satin Titanium-Silver Metallic Pearl!
                albedo = float3(0.46f, 0.50f, 0.56f) * flake;
                metallic = 0.72f;
                roughness = 0.18f;
                clearcoat = 1.0f;
            }
        } else if (subMat == 14) {
            // Gloss Carbon Fiber Diffuser / Roof / Accents
            float weave = 0.90f + 0.10f * sin((lp.x + lp.z) * 80.0f) * sin((lp.x - lp.z) * 80.0f);
            albedo = float3(0.045f, 0.048f, 0.054f) * weave;
            metallic = 0.25f;
            roughness = 0.22f;
            clearcoat = 0.85f;
        } else if (subMat == 15) {
            // Polished Chrome Alloy Rims, Mirrors & Stanford Dragon Liquid-Chrome Trophy!
            float bright = mix(0.65f, 1.00f, paramA);
            albedo = (instMatId == 6u) ? float3(0.84f, 0.88f, 0.94f) : (float3(0.74f, 0.78f, 0.84f) * bright);
            metallic = 0.98f;
            roughness = (instMatId == 6u) ? 0.07f : mix(0.22f, 0.08f, paramA);
        } else if (subMat == 16) {
            // Anodized Crimson Sports Brake Calipers
            albedo = float3(0.68f, 0.04f, 0.045f);
            metallic = 0.65f;
            roughness = 0.26f;
        } else if (subMat == 9) {
            // Tinted Mirror Automotive Glass
            albedo = float3(0.03f, 0.045f, 0.06f);
            metallic = 0.10f;
            roughness = 0.05f;
            clearcoat = 1.0f;
        } else if (subMat == 10) {
            // Blazing LED Headlights
            albedo = float3(0.95f, 0.98f, 1.0f);
            emissive = float3(3.6f, 4.0f, 4.6f);
            roughness = 0.10f;
        } else if (subMat == 11) {
            // Iconic Circular Crimson LED Taillights
            albedo = float3(0.85f, 0.08f, 0.06f);
            emissive = float3(4.5f, 0.22f, 0.12f);
            roughness = 0.12f;
        } else if (subMat == 12) {
            // Giant Back-Wall Animated Cyber-Dyno Telemetry Display
            albedo = float3(0.03f);
            emissive = evaluateDynoScreen(wp, t) * 1.15f;
            roughness = 0.18f;
        } else if (subMat == 17) {
            // REAL UV-TEXTURED KHRONOS PBR DAMAGED HELMET (1024x1024 Albedo + MetallicRoughness + Emissive!)
            constexpr sampler sPBR(filter::linear, address::repeat);
            float3 texAlb = helmetAlbedoTex.sample(sPBR, uv).rgb;
            float3 texMR  = helmetMRTex.sample(sPBR, uv).rgb;
            float3 texEm  = helmetEmissiveTex.sample(sPBR, uv).rgb;
            albedo = texAlb;
            roughness = clamp(texMR.g, 0.08f, 0.95f);
            metallic = clamp(texMR.b, 0.0f, 1.0f);
            emissive = texEm * 3.2f;
            clearcoat = 0.35f;
        }
    }

    // Cosine-weighted hemisphere tangent-space sample for RTAO & rough GGX reflection perturbation
    static float3 makePerturbedDir(float3 baseDir, float spread, float u1, float u2) {
        float3 up = (abs(baseDir.y) < 0.95f) ? float3(0.0f, 1.0f, 0.0f) : float3(1.0f, 0.0f, 0.0f);
        float3 T = normalize(cross(up, baseDir));
        float3 B = cross(baseDir, T);
        float phi = u1 * 6.2831853f;
        float r = sqrt(clamp(u2, 0.0f, 1.0f)) * spread;
        return normalize(baseDir + (T * cos(phi) + B * sin(phi)) * r);
    }

    kernel void trace_rt_speedway(
        constant RTSceneArgs &args [[buffer(0)]],
        device const TriVertexNormals *triNormals [[buffer(1)]],
        constant InstanceMeta *instances [[buffer(2)]],
        constant SceneUniforms &u [[buffer(3)]],
        device const TriUVPacked *helmetUVs [[buffer(4)]],
        texture2d<half, access::write> colorTex [[texture(0)]],
        texture2d<float, access::write> depthTex [[texture(1)]],
        texture2d<half, access::write> motionTex [[texture(2)]],
        texture2d<float, access::sample> helmetAlbedoTex [[texture(3)]],
        texture2d<float, access::sample> helmetMRTex [[texture(4)]],
        texture2d<float, access::sample> helmetEmissiveTex [[texture(5)]],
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
        float3 primaryRO = ro;
        float3 primaryRD = rd;

        float3 accum = float3(0.0f);
        float3 throughput = float3(1.0f);
        float firstDepth = 1.0f;
        float firstDist = 60.0f;
        float2 firstMV = float2(0.0f);
        int maxBounces = (u.rtEffects != 0) ? 2 : 1;

        intersector<triangle_data, instancing> inter;
        intersector<triangle_data, instancing> shadowInter;
        shadowInter.accept_any_intersection(true);

        float3 sunDir = normalize(float3(0.76f, 0.38f, 0.22f));

        for (int bounce = 0; bounce < maxBounces; bounce++) {
            ray r;
            r.origin = ro;
            r.direction = rd;
            r.min_distance = 0.006f;
            r.max_distance = 65.0f;

            auto res = inter.intersect(r, args.accel, 0xff);
            if (res.type != intersection_type::triangle) {
                accum += throughput * sampleSpeedwaySky(rd);
                break;
            }

            uint iid = min(res.instance_id, 6u);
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

            // Exact UV interpolation for real PBR-textured Khronos DamagedHelmet (Instance 5)
            float2 hitUV = float2(0.0f);
            if (subMat == 17) {
                TriUVPacked packedUV = helmetUVs[res.primitive_id];
                hitUV = packedUV.uv01.xy * w0 + packedUV.uv01.zw * b.x + packedUV.uv2p.xy * b.y;
            }

            float3 hitPos = ro + rd * res.distance;
            float3 localPos = (inst.invCurModel * float4(hitPos, 1.0f)).xyz;

            if (bounce == 0) {
                firstDist = res.distance;
                firstDepth = clamp(res.distance / 65.0f, 0.001f, 0.999f);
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

            float3 albedo, emissive;
            float metallic, roughness, clearcoat;
            evaluateSpeedwayMaterial(
                subMat, inst.materialId, paramA, paramB, hitPos, localPos, hitUV,
                helmetAlbedoTex, helmetMRTex, helmetEmissiveTex,
                worldN, u.time, albedo, emissive, metallic, roughness, clearcoat
            );

            // 2-Ray Single-Callsite Loop: s=0 Soft Area Shadow toward moving overhead Gantry Spotlight,
            // s=1 Short-Range Ray-Traced Ambient Occlusion (RTAO) contact shadow grounding tires & pedestals!
            float shadowKey = 1.0f;
            float rtao = 1.0f;
            float h1 = hash21(float2(gid) + float2(float(u.frameIndex & 31u) * 1.73f, 3.17f));
            float h2 = hash21(float2(gid) + float2(7.11f, float(u.frameIndex & 31u) * 2.31f));
            if (u.rtEffects != 0 && bounce == 0 && subMat != 6 && subMat != 10 && subMat != 11) {
                for (int s = 0; s < 2; s++) {
                    ray sr;
                    sr.origin = hitPos + worldN * 0.012f;
                    sr.min_distance = 0.008f;
                    if (s == 0) {
                        // Soft area shadow toward moving overhead gantry halogen spotlight
                        float3 jitterL = u.keyLightPos.xyz + float3((h1 - 0.5f) * 1.15f, 0.0f, (h2 - 0.5f) * 0.45f);
                        float3 toL = jitterL - hitPos;
                        float lDist = length(toL);
                        sr.direction = toL / max(lDist, 1e-4f);
                        sr.max_distance = max(lDist - 0.42f, 0.05f);
                    } else {
                        // Short-range hemisphere RTAO contact shadow ray (1.35m reach!)
                        float h3 = hash21(float2(gid) + float2(13.7f, float(u.frameIndex & 31u) * 3.91f));
                        float h4 = hash21(float2(gid) + float2(float(u.frameIndex & 31u) * 5.27f, 19.3f));
                        sr.direction = makePerturbedDir(worldN, 0.85f, h3, h4);
                        sr.max_distance = 1.35f;
                    }
                    if (shadowInter.intersect(sr, args.accel, 0xff).type == intersection_type::triangle) {
                        if (s == 0) shadowKey = 0.16f;
                        else rtao = 0.34f;
                    }
                }
            }

            float3 V = -rd;
            float3 direct = float3(0.0f);

            // Light 1: Moving Overhead Gantry Warm-Halogen Area Spotlight (with live BVH RT soft shadow!)
            {
                float3 toK = u.keyLightPos.xyz - hitPos;
                float dK = length(toK);
                float3 Lk = toK / max(dK, 1e-4f);
                float spot = smoothstep(0.15f, 0.75f, -Lk.y);
                float att = (0.28f + 0.72f * spot) / (1.0f + 0.032f * dK * dK);
                float3 radK = float3(2.85f, 2.38f, 1.75f) * att * 3.8f * shadowKey;
                direct += evalGGXLight(worldN, V, Lk, radK, albedo, metallic, roughness, clearcoat);
            }

            // Light 2: Golden-Hour Sunset Directional Sun pouring through right glass window & skylights!
            {
                float windowMask = smoothstep(-9.5f, 6.5f, hitPos.x) * 0.65f + 0.35f;
                float3 radSun = float3(2.45f, 1.38f, 0.66f) * windowMask * (0.45f + 0.55f * shadowKey);
                direct += evalGGXLight(worldN, V, sunDir, radSun, albedo, metallic, roughness, clearcoat);
            }

            // Light 3: Back-Wall Animated Cyber-Dyno Emerald/Cyan Fill Light
            {
                float3 dynoPos = float3(0.0f, 3.2f, 12.6f);
                float3 toD = dynoPos - hitPos;
                float dD = length(toD);
                float3 Ld = toD / max(dD, 1e-4f);
                float att = 1.0f / (1.0f + 0.028f * dD * dD);
                float3 radD = float3(0.42f, 1.35f, 0.82f) * att * 2.2f;
                direct += evalGGXLight(worldN, V, Ld, radD, albedo, metallic, roughness, clearcoat);
            }

            // Light 4: Left Cyan Diagnostic Pit & DamagedHelmet Rim Light
            {
                float3 pitPos = float3(-4.2f, 1.4f, 1.8f);
                float3 toP = pitPos - hitPos;
                float dP = length(toP);
                float3 Lp = toP / max(dP, 1e-4f);
                float att = 1.0f / (1.0f + 0.055f * dP * dP);
                float3 radP = float3(0.24f, 1.18f, 1.65f) * att * 2.0f;
                direct += evalGGXLight(worldN, V, Lp, radP, albedo, metallic, roughness, clearcoat);
            }

            // Physically-grounded Hemisphere IBL Ambient modulated by RTAO contact shadows!
            float hemi = worldN.y * 0.5f + 0.5f;
            float3 ambSky = mix(float3(0.055f, 0.062f, 0.078f), float3(0.18f, 0.24f, 0.34f), hemi);
            float3 ambient = albedo * (1.0f - metallic * 0.72f) * ambSky * rtao;
            float3 shaded = ambient + direct + emissive;

            // Roughness-Guided Glossy BVH Ray-Traced Reflection Bounce (denoised smoothly by DLSS 4!)
            float NdotV = max(dot(worldN, V), 0.001f);
            float3 F0 = mix(float3(0.04f), albedo, metallic);
            float3 fresnel = F0 + (1.0f - F0) * pow(1.0f - NdotV, 5.0f);
            float coatF = (0.04f + 0.96f * pow(1.0f - NdotV, 5.0f)) * clearcoat;
            float3 reflWeight = clamp(fresnel * (1.0f - roughness * 0.72f) + float3(coatF * 0.85f), 0.0f, 0.92f);
            float maxRefl = max(reflWeight.x, max(reflWeight.y, reflWeight.z));

            if (u.rtEffects != 0 && maxRefl > 0.06f && bounce + 1 < maxBounces) {
                accum += throughput * shaded * (1.0f - maxRefl * 0.55f);
                throughput *= reflWeight;
                float3 idealR = reflect(rd, worldN);
                // Glossy roughness spread (clearcoat/glass stays razor-sharp; brushed steel & epoxy blur smoothly!)
                float effRough = (clearcoat > 0.7f) ? (roughness * 0.28f) : roughness;
                float spread = effRough * effRough * 0.42f;
                ro = hitPos + worldN * 0.012f;
                rd = (spread > 0.005f) ? makePerturbedDir(idealR, spread, h1, h2) : idealR;
                if (dot(rd, worldN) < 0.02f) rd = idealR;
            } else {
                if (u.rtEffects != 0 && maxRefl > 0.08f) {
                    accum += throughput * (shaded + sampleSpeedwaySky(reflect(rd, worldN)) * reflWeight * 0.42f);
                } else {
                    accum += throughput * shaded;
                }
                break;
            }
        }

        // Volumetric golden sunset skylight sunbeam + overhead moving gantry light mist cone!
        {
            float3 relG = u.keyLightPos.xyz - primaryRO;
            float projG = clamp(dot(relG, primaryRD), 0.0f, firstDist);
            float3 closestG = primaryRO + primaryRD * projG;
            float dG = length(closestG - u.keyLightPos.xyz);
            float below = clamp((u.keyLightPos.y - closestG.y) * 0.22f, 0.0f, 1.0f);
            float gantryCone = exp(-dG * (0.68f - 0.22f * below)) * (0.35f + 0.65f * below);
            accum += float3(1.15f, 0.88f, 0.55f) * gantryCone * 0.14f;

            // Golden-hour volumetric haze near the sunlit right glass window wall
            float sunScatter = pow(max(dot(primaryRD, sunDir), 0.0f), 4.0f) * smoothstep(3.0f, 18.0f, firstDist);
            accum += float3(0.48f, 0.26f, 0.12f) * sunScatter * 0.22f;
        }

        colorTex.write(half4(half3(accum), 1.0h), gid);
        depthTex.write(firstDepth, gid);
        motionTex.write(half4(half(firstMV.x), half(firstMV.y), 0.0h, 0.0h), gid);
    }
    """
}
