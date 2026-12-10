import Foundation
import Metal
import simd

// MARK: - Port Horizon RTX (3DMark Port Royal–Inspired Starship Ion Reactor Benchmark)
// Features:
//  - Cook-Torrance GGX PBR BRDF + Dual-Layer Clearcoat + Deep-Space Viewport Glass
//  - Roughness-Guided Glossy BVH RT Reflections (temporally denoised by NVIDIA DLSS 4)
//  - 2-Ray Soft Area Shadows (moving overhead corridor scanner light) + Short-Range RTAO
//  - 100% Real Artist-Sculpted Open-Licensed 3D Assets (~212,400+ Metal BVH triangles):
//      * Space Ship Hallway (53,400 tris, CC BY 4.0 by yeeyeeman)
//      * Primary Ion Drive (52,072 tris, 4 independently counter-rotating BLAS/TLAS parts, CC BY 4.0 by indierocktopus)
//      * Khronos DamagedHelmet (15,452 tris + real 1024x1024 Albedo / MetallicRoughness / Emissive PBR textures)
//      * Stanford Dragon (91,216 tris, liquid mirror-chrome iridescent titanium sculpture)
//  - 4 Choreographed 3DMark Cinema Camera Cuts (20s Graphics Test / continuous 20-Loop Stress Test)

enum PortHorizonSceneBuilder {
    static let instanceCount = 8

    struct DynamicFrameState {
        var models: [simd_float4x4]
        var keyLightPos: SIMD3<Float>
        var reactorPos: SIMD4<Float>
    }

    static func buildMeshes() -> (blasMeshes: [RTMeshData], instanceBlasIndices: [Int]) {
        let hallway = NVMeshLoader.loadBundledMesh(named: "spaceship_hallway") ?? makeFallbackBox(size: 4.0) // BLAS 0
        let ionOuter = NVMeshLoader.loadBundledMesh(named: "ion_ring_outer") ?? makeFallbackBox(size: 1.0)   // BLAS 1
        let ionCore = NVMeshLoader.loadBundledMesh(named: "ion_core") ?? makeFallbackBox(size: 0.8)          // BLAS 2
        let ionPlasma1 = NVMeshLoader.loadBundledMesh(named: "ion_plasma_1") ?? makeFallbackBox(size: 0.6)   // BLAS 3
        let ionPlasma2 = NVMeshLoader.loadBundledMesh(named: "ion_plasma_2") ?? makeFallbackBox(size: 0.5)   // BLAS 4
        let helmet = NVMeshLoader.loadBundledMesh(named: "damaged_helmet") ?? makeFallbackBox(size: 0.5)     // BLAS 5
        let dragon = NVMeshLoader.loadBundledMesh(named: "stanford_dragon") ?? makeFallbackBox(size: 0.7)    // BLAS 6
        let pedestals = makeContainmentPedestals()                                                            // BLAS 7

        return (
            blasMeshes: [hallway, ionOuter, ionCore, ionPlasma1, ionPlasma2, helmet, dragon, pedestals],
            instanceBlasIndices: [0, 1, 2, 3, 4, 5, 6, 7]
        )
    }

    static func computeDynamicState(t: Float) -> DynamicFrameState {
        let id = matrix_identity_float4x4

        // Moving overhead corridor diagnostic key light casting live dynamic BVH soft shadows
        // across the spinning Ion Drive, PBR DamagedHelmet, Liquid-Chrome Dragon & glossy deck!
        let scanZ: Float = -1.6 + sin(t * 0.34) * 3.8
        let keyLight = SIMD3<Float>(sin(t * 0.27) * 1.15, 5.25, scanZ)

        // Hero Centerpiece: Primary Ion Drive suspended down the heart of the Starship Hallway!
        // All 4 artist-authored sub-meshes counter-rotate independently in real time via Metal TLAS refit.
        let reactorCenter = SIMD3<Float>(0.0, 2.85 + sin(t * 0.9) * 0.04, 3.15)
        let reactorYaw: Float = 0.22 + sin(t * 0.24) * 0.14
        let reactorBase = RTMath.makeTranslation(reactorCenter)
            * RTMath.makeRotationY(reactorYaw)
            * RTMath.makeScale(1.18)

        let ionOuterM = reactorBase * RTMath.makeRotationX(t * 0.55)
        let ionCoreM = reactorBase * RTMath.makeRotationZ(-t * 0.92)
        let ionPlasma1M = reactorBase * RTMath.makeRotationX(t * 1.48)
        let ionPlasma2M = reactorBase * RTMath.makeRotationX(-t * 2.15)

        // Foreground Left Artifact: Real 1024x1024 PBR-Textured Khronos DamagedHelmet
        // Rotated so its iconic glowing battle-damaged visor faces the camera (subtle showcase yaw oscillation).
        let helmetPos = SIMD3<Float>(-1.82, 1.56 + sin(t * 1.45) * 0.03, -4.35)
        let helmetM = RTMath.makeTranslation(helmetPos)
            * RTMath.makeRotationY(Float.pi - 0.35 + sin(t * 0.42) * 0.42)
            * RTMath.makeRotationX(-0.04)
            * RTMath.makeScale(1.52)

        // Foreground Right Artifact: 91k-tri Liquid Mirror-Chrome Stanford Dragon
        // Hovering gently above magnetic emerald containment pedestal (x=+1.82, z=-4.35).
        let dragonPos = SIMD3<Float>(1.82, 1.46 + cos(t * 1.25) * 0.03, -4.35)
        let dragonM = RTMath.makeTranslation(dragonPos)
            * RTMath.makeRotationY(-2.35 + t * 0.24)
            * RTMath.makeScale(0.76)

        return DynamicFrameState(
            models: [id, ionOuterM, ionCoreM, ionPlasma1M, ionPlasma2M, helmetM, dragonM, id],
            keyLightPos: keyLight,
            reactorPos: SIMD4<Float>(reactorCenter.x, reactorCenter.y, reactorCenter.z, reactorYaw)
        )
    }

    /// 3DMark-style 4-Cut Choreographed Camera Sequence (each cut 5.0s -> 20.0s full cycle!)
    /// Returns `(camera, cutIndex)` so NVIDIA DLSS 4 resets cleanly for 1 frame on every hard cut.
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
        let heroAnchor = SIMD3<Float>(0.0, 2.55, 2.65)
        if userOrbitActive && !benchmarkActive && mode != .dlssSplit {
            let dist = max(2.4, min(userDistance * 1.15, 12.0))
            let x = max(-3.3, min(3.3, heroAnchor.x + sin(userYaw) * cos(userPitch) * dist))
            let y = max(0.55, min(5.4, heroAnchor.y + sin(userPitch) * dist))
            let z = max(-12.2, min(12.2, heroAnchor.z - cos(userYaw) * cos(userPitch) * dist))
            return (CameraBasis.lookAt(eye: SIMD3<Float>(x, y, z), target: heroAnchor), -1)
        }

        let cycleDur: Float = 20.0
        let localT = t.truncatingRemainder(dividingBy: cycleDur)
        let cut = min(3, max(0, Int(localT / 5.0)))
        let u = (localT - Float(cut) * 5.0) / 5.0
        let s = u * u * (3.0 - 2.0 * u)

        switch cut {
        case 0:
            // Cut 1 (0–5s): Grand Starport Approach — sweeping low-deck push framing DamagedHelmet (L),
            // Liquid-Chrome Dragon (R), mirror floor vents & massive blazing Primary Ion Drive center!
            let eye = SIMD3<Float>(
                mixF(-0.92, 0.88, s),
                mixF(1.18, 1.72, s),
                mixF(-10.40, -6.55, s)
            )
            let target = SIMD3<Float>(
                mixF(0.05, -0.04, s),
                mixF(2.15, 2.55, s),
                mixF(2.80, 3.15, s)
            )
            return (CameraBasis.lookAt(eye: eye, target: target), 0)

        case 1:
            // Cut 2 (5–10s): Primary Ion Drive Hero Orbit — dramatic close-up sweeping around the 4-part
            // counter-rotating fiery plasma core with deep-space nebula viewport windows flanking both sides!
            let eye = SIMD3<Float>(
                mixF(-2.55, 2.55, s),
                mixF(2.05, 3.15, s),
                mixF(-1.55, -0.85, s)
            )
            let target = SIMD3<Float>(
                mixF(0.0, 0.0, s),
                mixF(2.75, 2.85, s),
                mixF(3.15, 3.15, s)
            )
            return (CameraBasis.lookAt(eye: eye, target: target), 1)

        case 2:
            // Cut 3 (10–15s): Macro PBR & Liquid-Chrome Showcase — intimate glide across the real 1024x1024
            // PBR DamagedHelmet front visor toward the 91k-tri Liquid-Chrome Stanford Dragon with Ion Drive blazing behind!
            let eye = SIMD3<Float>(
                mixF(-2.15, 0.85, s),
                mixF(1.62, 1.54, s),
                mixF(-6.85, -6.75, s)
            )
            let target = SIMD3<Float>(
                mixF(-1.55, 1.45, s),
                mixF(1.56, 1.48, s),
                mixF(-4.25, -4.15, s)
            )
            return (CameraBasis.lookAt(eye: eye, target: target), 2)

        default:
            // Cut 4 (15–20s): Reverse High-Deck Flythrough — elevated tracking crane shot from behind the
            // Ion Drive looking straight through the fiery plasma rings back down the 29m glowing corridor!
            let eye = SIMD3<Float>(
                mixF(2.15, -1.95, s),
                mixF(4.35, 2.25, s),
                mixF(9.65, 8.15, s)
            )
            let target = SIMD3<Float>(
                mixF(0.0, 0.0, s),
                mixF(2.45, 2.15, s),
                mixF(0.65, -1.65, s)
            )
            return (CameraBasis.lookAt(eye: eye, target: target), 3)
        }
    }

    private static func mixF(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * t
    }

    // MARK: - Sleek Sci-Fi Containment Pedestals & Reactor Deck Ring (Minimal, ~320 tris)

    private static func makeContainmentPedestals() -> RTMeshData {
        var m = RTMeshData()

        func addHoloPedestal(center: SIMD3<Float>, ringSubMat: Float) {
            let cx = center.x, cz = center.z
            let segs = 12
            let up = SIMD3<Float>(0, 1, 0)
            // Lower chamfered dark-titanium base (r=0.72 -> 0.56, y=0.0..0.16)
            m.addCylinderY(center: SIMD3(cx, 0.0, cz), radius: 0.70, height: 0.12, segments: segs, subMat: 18)
            // Main dark-titanium octagonal column (r=0.46, y=0.12..0.82)
            m.addCylinderY(center: SIMD3(cx, 0.12, cz), radius: 0.44, height: 0.70, segments: segs, subMat: 18)
            // Top collar & glowing magnetic levitation emitter ring (y=0.82..0.88)
            m.addCylinderY(center: SIMD3(cx, 0.82, cz), radius: 0.50, height: 0.06, segments: segs, subMat: ringSubMat, paramA: 1.0, paramB: 1.6)
            // Flat brushed top emitter deck cap
            for i in 0..<segs {
                let a0 = Float(i) / Float(segs) * Float.pi * 2.0
                let a1 = Float(i + 1) / Float(segs) * Float.pi * 2.0
                let p0 = SIMD3<Float>(cx + cos(a0) * 0.49, 0.88, cz + sin(a0) * 0.49)
                let p1 = SIMD3<Float>(cx + cos(a1) * 0.49, 0.88, cz + sin(a1) * 0.49)
                m.addTri(SIMD3(cx, 0.88, cz), p1, p0, up, up, up, subMat: 18)
            }
        }

        // Left pedestal (DamagedHelmet, cyan holo-emitter ring)
        addHoloPedestal(center: SIMD3(-1.82, 0.0, -4.35), ringSubMat: 3)
        // Right pedestal (Liquid-Chrome Stanford Dragon, NVIDIA emerald holo-emitter ring)
        addHoloPedestal(center: SIMD3(1.82, 0.0, -4.35), ringSubMat: 19)

        // Recessed molten-gold circular containment emitter pad on the corridor floor directly beneath Primary Ion Drive!
        let rcx: Float = 0.0, rcz: Float = 3.15
        let segs = 32
        let up = SIMD3<Float>(0, 1, 0)
        for i in 0..<segs {
            let a0 = Float(i) / Float(segs) * Float.pi * 2.0
            let a1 = Float(i + 1) / Float(segs) * Float.pi * 2.0
            let c0 = cos(a0), s0 = sin(a0), c1 = cos(a1), s1 = sin(a1)
            let rIn: Float = 2.08, rOut: Float = 2.26
            let yPad: Float = 0.025
            let q0 = SIMD3<Float>(rcx + c0 * rIn, yPad, rcz + s0 * rIn)
            let q1 = SIMD3<Float>(rcx + c1 * rIn, yPad, rcz + s1 * rIn)
            let q2 = SIMD3<Float>(rcx + c1 * rOut, yPad, rcz + s1 * rOut)
            let q3 = SIMD3<Float>(rcx + c0 * rOut, yPad, rcz + s0 * rOut)
            m.addTri(q0, q2, q1, up, up, up, subMat: 20, paramA: 1.0, paramB: 1.8)
            m.addTri(q0, q3, q2, up, up, up, subMat: 20, paramA: 1.0, paramB: 1.8)
        }

        return m
    }

    private static func makeFallbackBox(size: Float) -> RTMeshData {
        var m = RTMeshData()
        let h = size * 0.5
        m.addBox(min: SIMD3(-h, -h, -h), max: SIMD3(h, h, h), subMat: 18)
        return m
    }

    // MARK: - Port Horizon RTX Shader: Cook-Torrance GGX PBR + Glossy RT + RTAO + Deep-Space Windows

    static let rtShaderMSL = """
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

    struct TriUVPacked {
        float4 uv01;
        float4 uv2p;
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

    // Cook-Torrance GGX Microfacet PBR BRDF + Dual-Layer Clearcoat Lobe
    static float3 evalGGXLight(
        float3 N, float3 V, float3 L, float3 radiance,
        float3 albedo, float metallic, float roughness, float clearcoat)
    {
        float NdotL = max(dot(N, L), 0.0f);
        if (NdotL <= 0.0001f) return float3(0.0f);
        float NdotV = max(dot(N, V), 0.001f);
        float3 H = normalize(V + L);
        float NdotH = max(dot(N, H), 0.0f);
        float VdotH = max(dot(V, H), 0.0f);

        float a = max(roughness * roughness, 0.012f);
        float a2 = a * a;
        float denomD = NdotH * NdotH * (a2 - 1.0f) + 1.0f;
        float D = a2 / max(3.14159265f * denomD * denomD, 1e-5f);

        float k = (roughness + 1.0f);
        k = (k * k) * 0.125f;
        float Gv = NdotV / (NdotV * (1.0f - k) + k);
        float Gl = NdotL / (NdotL * (1.0f - k) + k);
        float G = Gv * Gl;

        float3 F0 = mix(float3(0.04f), albedo, metallic);
        float3 F = F0 + (1.0f - F0) * pow(1.0f - VdotH, 5.0f);

        float3 spec = (D * G * F) / max(4.0f * NdotV * NdotL, 0.001f);
        float3 kD = (1.0f - F) * (1.0f - metallic);
        float3 diffuse = kD * albedo * 0.31830988f;

        float3 coatSpec = float3(0.0f);
        if (clearcoat > 0.01f) {
            float ca2 = 0.0045f;
            float cDen = NdotH * NdotH * (ca2 - 1.0f) + 1.0f;
            float cD = ca2 / max(3.14159265f * cDen * cDen, 1e-5f);
            float cF = 0.04f + 0.96f * pow(1.0f - VdotH, 5.0f);
            coatSpec = float3(cD * cF * 0.25f * clearcoat);
        }

        return (diffuse + spec + coatSpec) * radiance * NdotL;
    }

    // Cinematic Pitch-Black Deep-Space Starfield + Galactic Nebula & Crescent Planet outside Viewport Windows!
    static float3 sampleDeepSpaceVista(float3 rd, float t) {
        float3 d = normalize(rd);
        float az = atan2(d.z, d.x);
        float el = asin(clamp(d.y, -1.0f, 1.0f));
        float2 skyUV = float2(az * 2.2f + t * 0.008f, el * 3.6f);

        // True deep outer-space void
        float3 col = float3(0.002f, 0.004f, 0.011f);

        // Sweeping high-contrast galactic nebula ribbon (deep sapphire-violet + warm cosmic dust)
        float n1 = vnoise(skyUV * 1.6f);
        float n2 = vnoise(skyUV * 3.6f + float2(4.2f, -1.7f));
        float band = exp(-abs(d.y - 0.16f * sin(az * 1.8f)) * 5.2f);
        col += float3(0.025f, 0.11f, 0.28f) * (n1 * 0.6f + n2 * 0.4f) * band * 1.15f;
        col += float3(0.28f, 0.10f, 0.04f) * smoothstep(0.54f, 0.92f, n1 * n2 * 1.55f) * band * 0.95f;

        // Distant luminous gas giant planet silhouette + glowing cyan atmospheric crescent rim on right viewport!
        float3 planetDir = normalize(float3(0.92f, 0.16f, 0.34f));
        float pd = dot(d, planetDir);
        if (pd > 0.965f) {
            // Planet shadow disc + crisp sunlit atmosphere limb
            float limb = smoothstep(0.965f, 0.974f, pd) * (1.0f - smoothstep(0.976f, 0.988f, pd));
            float sunSide = smoothstep(-0.08f, 0.14f, d.y - planetDir.y + (d.z - planetDir.z) * 0.6f);
            col = mix(col, float3(0.005f, 0.008f, 0.016f), smoothstep(0.965f, 0.970f, pd));
            col += float3(0.32f, 0.72f, 1.25f) * limb * sunSide * 2.4f;
        }

        // Distant binary star flare on opposite left viewport
        float3 starDir = normalize(float3(-0.90f, 0.22f, 0.38f));
        float sd = max(dot(d, starDir), 0.0f);
        col += float3(0.25f, 0.48f, 0.95f) * pow(sd, 18.0f) * 0.55f;
        col += float3(1.55f, 1.15f, 0.78f) * pow(sd, 220.0f) * 2.8f;

        // Crisp multi-scale pinpoint starfield
        float2 sg1 = floor(float2(az, el) * 64.0f);
        float s1 = hash21(sg1);
        if (s1 > 0.968f) {
            float2 sc = fract(float2(az, el) * 64.0f) - 0.5f;
            float br = exp(-dot(sc, sc) * 58.0f) * (0.72f + 0.28f * sin(t * 2.4f + s1 * 80.0f));
            float3 stCol = mix(float3(0.72f, 0.86f, 1.0f), float3(1.0f, 0.84f, 0.62f), fract(s1 * 37.0f));
            col += stCol * br * 2.8f;
        }
        return col;
    }

    static void evaluatePortHorizonMaterial(
        int subMat,
        uint instMatId,
        float paramA,
        float paramB,
        float3 wp,
        float3 lp,
        float2 uv,
        texture2d<float, access::sample> helmetAlbedoTex,
        texture2d<float, access::sample> helmetMRTex,
        texture2d<float, access::sample> helmetEmissiveTex,
        float3 worldN,
        float3 viewDir,
        float t,
        thread float3 &albedo,
        thread float3 &emissive,
        thread float &metallic,
        thread float &roughness,
        thread float &clearcoat)
    {
        albedo = float3(0.35f);
        emissive = float3(0.0f);
        metallic = 0.25f;
        roughness = 0.42f;
        clearcoat = 0.0f;

        float NdotV = max(dot(worldN, viewDir), 0.001f);
        float rim = pow(1.0f - NdotV, 3.6f);
        float plasmaPulse = 0.92f + 0.08f * sin(t * 3.4f);

        if (subMat == 0) {
            // Space Ship Hallway: Wall_Black — dark anodized titanium-carbon hull panels
            float grain = 0.94f + 0.06f * vnoise(wp.yz * 6.5f);
            albedo = float3(0.032f, 0.038f, 0.050f) * grain;
            metallic = 0.88f;
            roughness = 0.20f;
            clearcoat = 0.35f;
        } else if (subMat == 1) {
            // Space Ship Hallway: lambert1 — machined dark aerospace gunmetal trim & rib frames
            albedo = float3(0.095f, 0.112f, 0.138f);
            metallic = 0.82f;
            roughness = 0.25f;
        } else if (subMat == 2) {
            // Space Ship Hallway: Wall_Roof_White — dramatic 3DMark satin brushed-titanium/slate-white sci-fi ribs!
            float panel = 0.94f + 0.06f * vnoise(wp.zy * 2.4f);
            albedo = float3(0.24f, 0.28f, 0.34f) * panel;
            metallic = 0.42f;
            roughness = 0.24f;
            clearcoat = 0.38f;
        } else if (subMat == 3) {
            // Space Ship Hallway: Wall_blue + cyan pedestal holo rings — electric cyan neon conduits!
            float pulse = 0.92f + 0.08f * sin(t * 2.2f + wp.z * 0.45f);
            albedo = float3(0.14f, 0.86f, 1.0f);
            emissive = float3(0.14f, 2.15f, 3.60f) * pulse;
            roughness = 0.12f;
        } else if (subMat == 4) {
            // Space Ship Hallway: Floor_and_vent — mirror-polished dark obsidian starship floor deck!
            float scuff = vnoise(wp.xz * 2.2f) * 0.55f + vnoise(wp.xz * 8.0f) * 0.45f;
            albedo = float3(0.024f, 0.029f, 0.039f);
            metallic = 0.38f;
            roughness = mix(0.048f, 0.120f, scuff);
            clearcoat = 0.95f;
        } else if (subMat == 5) {
            // Space Ship Hallway: Floor_vent — brushed aerospace steel recessed floor grates!
            float brush = 0.92f + 0.08f * vnoise(wp.xz * float2(18.0f, 3.5f));
            albedo = float3(0.18f, 0.21f, 0.26f) * brush;
            metallic = 0.92f;
            roughness = 0.20f;
        } else if (subMat == 6) {
            // Space Ship Hallway: Glass — crystal-clear starship viewport looking into pitch-black outer space + Fresnel RT!
            float3 refractDir = normalize(-viewDir + worldN * 0.03f);
            float3 vista = sampleDeepSpaceVista(refractDir, t);
            float glassF = 0.06f + 0.68f * pow(1.0f - NdotV, 4.2f);
            albedo = float3(0.02f, 0.04f, 0.06f);
            emissive = vista * (1.0f - glassF * 0.55f);
            metallic = 0.04f;
            roughness = 0.025f;
            clearcoat = 0.85f;
        } else if (subMat == 7) {
            // Space Ship Hallway: Vent_light — sleek overhead ice-white deck lights & moody sapphire lower baseboard vents!
            if (wp.y > 4.2f) {
                albedo = float3(0.85f, 0.92f, 1.0f);
                emissive = float3(1.35f, 1.65f, 2.15f);
            } else {
                albedo = float3(0.08f, 0.22f, 0.35f);
                emissive = float3(0.12f, 0.58f, 1.05f);
            }
            roughness = 0.14f;
        } else if (subMat == 10) {
            // Primary Ion Drive (constant1): Sleek Dark Titanium-Gunmetal Chrome Gyroscopic Turbine Chassis
            float micro = 0.92f + 0.08f * vnoise(lp.xy * 12.0f + lp.zy * 8.0f);
            albedo = float3(0.14f, 0.17f, 0.22f) * micro;
            metallic = 0.96f;
            roughness = 0.14f;
            clearcoat = 0.65f;
            emissive = mix(float3(0.14f, 0.65f, 1.15f), float3(1.35f, 0.52f, 0.10f), 0.45f) * rim * 0.68f;
        } else if (subMat == 11) {
            // Primary Ion Drive (HoloFillDark): Deep Mirror-Obsidian Magnetic Containment Core
            albedo = float3(0.028f, 0.036f, 0.055f);
            metallic = 0.98f;
            roughness = 0.05f;
            clearcoat = 1.0f;
            emissive = float3(1.65f, 0.54f, 0.10f) * rim * 1.35f * plasmaPulse;
        } else if (subMat == 12) {
            // Primary Ion Drive (constant2): Blazing Molten-Gold / Fiery-Orange Plasma Drive Rings!
            float energyWave = 0.86f + 0.14f * sin(t * 6.5f + lp.x * 5.0f + lp.y * 4.0f);
            albedo = float3(1.0f, 0.45f, 0.06f);
            emissive = float3(5.60f, 1.98f, 0.28f) * plasmaPulse * energyWave;
            metallic = 0.15f;
            roughness = 0.08f;
        } else if (subMat == 15) {
            // Stanford Dragon (91,216 tris): Liquid Mirror Chrome with subtle warm-iridescent titanium sheen!
            albedo = mix(float3(0.84f, 0.89f, 0.96f), float3(0.96f, 0.78f, 0.60f), rim * 0.40f);
            metallic = 0.99f;
            roughness = 0.055f;
            clearcoat = 0.75f;
        } else if (subMat == 17) {
            // REAL UV-TEXTURED KHRONOS PBR DAMAGED HELMET (1024x1024 Albedo + MR + Emissive!)
            constexpr sampler sPBR(filter::linear, address::repeat);
            float3 texAlb = helmetAlbedoTex.sample(sPBR, uv).rgb;
            float3 texMR  = helmetMRTex.sample(sPBR, uv).rgb;
            float3 texEm  = helmetEmissiveTex.sample(sPBR, uv).rgb;
            albedo = texAlb;
            roughness = clamp(texMR.g, 0.08f, 0.95f);
            metallic = clamp(texMR.b, 0.0f, 1.0f);
            emissive = texEm * 4.2f;
            clearcoat = 0.35f;
        } else if (subMat == 18) {
            // Machined Dark-Titanium Octagonal Containment Pedestals
            albedo = float3(0.085f, 0.098f, 0.118f);
            metallic = 0.88f;
            roughness = 0.22f;
            clearcoat = 0.30f;
        } else if (subMat == 19) {
            // NVIDIA Emerald Magnetic Levitation Ring (Right Dragon Pedestal)
            float p = 0.90f + 0.10f * sin(t * 2.8f);
            albedo = float3(0.46f, 0.85f, 0.08f);
            emissive = float3(0.75f, 2.65f, 0.18f) * p;
            roughness = 0.14f;
        } else if (subMat == 20) {
            // Molten-Amber Containment Floor Ring directly beneath the Primary Ion Drive
            albedo = float3(0.98f, 0.45f, 0.08f);
            emissive = float3(3.60f, 1.38f, 0.22f) * plasmaPulse;
            roughness = 0.12f;
        }
    }

    static float3 makePerturbedDir(float3 baseDir, float spread, float u1, float u2) {
        float3 up = (abs(baseDir.y) < 0.95f) ? float3(0.0f, 1.0f, 0.0f) : float3(1.0f, 0.0f, 0.0f);
        float3 T = normalize(cross(up, baseDir));
        float3 B = cross(baseDir, T);
        float phi = u1 * 6.2831853f;
        float r = sqrt(clamp(u2, 0.0f, 1.0f)) * spread;
        return normalize(baseDir + (T * cos(phi) + B * sin(phi)) * r);
    }

    kernel void trace_rt_horizon(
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
        float firstDist = 55.0f;
        float2 firstMV = float2(0.0f);
        int maxBounces = (u.rtEffects != 0) ? 2 : 1;

        intersector<triangle_data, instancing> inter;
        intersector<triangle_data, instancing> shadowInter;
        shadowInter.accept_any_intersection(true);

        float3 reactorPos = u.heroCarPos.xyz;
        float plasmaPulse = 0.92f + 0.08f * sin(u.time * 3.4f);

        for (int bounce = 0; bounce < maxBounces; bounce++) {
            ray r;
            r.origin = ro;
            r.direction = rd;
            r.min_distance = 0.006f;
            r.max_distance = 55.0f;

            auto res = inter.intersect(r, args.accel, 0xff);
            if (res.type != intersection_type::triangle) {
                accum += throughput * sampleDeepSpaceVista(rd, u.time);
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

            int subMat = int(round(tn.n0.w));
            float paramA = tn.n1.w;
            float paramB = tn.n2.w;

            float2 hitUV = float2(0.0f);
            if (subMat == 17) {
                TriUVPacked packedUV = helmetUVs[res.primitive_id];
                hitUV = packedUV.uv01.xy * w0 + packedUV.uv01.zw * b.x + packedUV.uv2p.xy * b.y;
            }

            float3 hitPos = ro + rd * res.distance;
            float3 localPos = (inst.invCurModel * float4(hitPos, 1.0f)).xyz;

            if (bounce == 0) {
                firstDist = res.distance;
                firstDepth = clamp(res.distance / 55.0f, 0.001f, 0.999f);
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

            float3 V = -rd;
            float3 albedo, emissive;
            float metallic, roughness, clearcoat;
            evaluatePortHorizonMaterial(
                subMat, inst.materialId, paramA, paramB, hitPos, localPos, hitUV,
                helmetAlbedoTex, helmetMRTex, helmetEmissiveTex,
                worldN, V, u.time, albedo, emissive, metallic, roughness, clearcoat
            );

            // 2-Ray Single-Callsite Loop:
            //   s=0: Soft Area Shadow toward moving Overhead Corridor Scanner Key Light
            //   s=1: Short-Range Hemisphere RTAO Contact Shadow (1.40m reach grounding ribs & pedestals!)
            float shadowKey = 1.0f;
            float rtao = 1.0f;
            float h1 = hash21(float2(gid) + float2(float(u.frameIndex & 31u) * 1.73f, 3.17f));
            float h2 = hash21(float2(gid) + float2(7.11f, float(u.frameIndex & 31u) * 2.31f));
            if (u.rtEffects != 0 && bounce == 0 && subMat != 3 && subMat != 6 && subMat != 7 && subMat != 12 && subMat != 19 && subMat != 20) {
                for (int s = 0; s < 2; s++) {
                    ray sr;
                    sr.origin = hitPos + worldN * 0.014f;
                    sr.min_distance = 0.008f;
                    if (s == 0) {
                        float3 jitterL = u.keyLightPos.xyz + float3((h1 - 0.5f) * 0.95f, 0.0f, (h2 - 0.5f) * 0.95f);
                        float3 toL = jitterL - hitPos;
                        float lDist = length(toL);
                        sr.direction = toL / max(lDist, 1e-4f);
                        sr.max_distance = max(lDist - 0.35f, 0.05f);
                    } else {
                        float h3 = hash21(float2(gid) + float2(13.7f, float(u.frameIndex & 31u) * 3.91f));
                        float h4 = hash21(float2(gid) + float2(float(u.frameIndex & 31u) * 5.27f, 19.3f));
                        sr.direction = makePerturbedDir(worldN, 0.85f, h3, h4);
                        sr.max_distance = 1.40f;
                    }
                    if (shadowInter.intersect(sr, args.accel, 0xff).type == intersection_type::triangle) {
                        if (s == 0) shadowKey = 0.22f;
                        else rtao = 0.36f;
                    }
                }
            }

            float3 direct = float3(0.0f);

            // Light 1: Moving Overhead Corridor Key Spotlight (with real BVH soft shadows!)
            {
                float3 toK = u.keyLightPos.xyz - hitPos;
                float dK = length(toK);
                float3 Lk = toK / max(dK, 1e-4f);
                float att = 1.0f / (1.0f + 0.036f * dK * dK);
                float3 radK = float3(1.85f, 2.25f, 2.85f) * att * 1.65f * shadowKey;
                direct += evalGGXLight(worldN, V, Lk, radK, albedo, metallic, roughness, clearcoat);
            }

            // Light 2: Blazing Primary Ion Drive Molten-Orange Plasma Core Light!
            {
                float3 toR = reactorPos - hitPos;
                float dR = length(toR);
                float3 Lr = toR / max(dR, 1e-4f);
                float att = 1.0f / (1.0f + 0.038f * dR * dR);
                float3 radR = float3(5.20f, 1.88f, 0.38f) * att * 3.10f * plasmaPulse * (0.55f + 0.45f * shadowKey);
                direct += evalGGXLight(worldN, V, Lr, radR, albedo, metallic, roughness, clearcoat);
            }

            // Light 3: Foreground Artifact Gallery Key Light (crisp PBR lighting on DamagedHelmet visor + Chrome Dragon!)
            {
                float3 fgPos = float3(-0.35f, 3.65f, -5.85f);
                float3 toF = fgPos - hitPos;
                float dF = length(toF);
                float3 Lf = toF / max(dF, 1e-4f);
                float att = 1.0f / (1.0f + 0.052f * dF * dF);
                float3 radF = float3(1.95f, 2.25f, 2.65f) * att * 1.55f * (0.45f + 0.55f * shadowKey);
                direct += evalGGXLight(worldN, V, Lf, radF, albedo, metallic, roughness, clearcoat);
            }

            // Light 4: Electric-Cyan Starship Corridor Conduit Fill Lights (left & right walls)
            {
                float3 cPos = float3((hitPos.x < 0.0f) ? -3.1f : 3.1f, 2.45f, clamp(hitPos.z, -8.5f, 8.5f));
                float3 toC = cPos - hitPos;
                float dC = length(toC);
                float3 Lc = toC / max(dC, 1e-4f);
                float att = 1.0f / (1.0f + 0.068f * dC * dC);
                float3 radC = float3(0.18f, 1.45f, 2.45f) * att * 1.35f;
                direct += evalGGXLight(worldN, V, Lc, radC, albedo, metallic, roughness, clearcoat);
            }

            // Light 5: Far Corridor Blue-Cyan Depth Backlight (dramatic rim silhouette behind Ion Drive!)
            {
                float3 bkPos = float3(0.0f, 3.35f, 10.2f);
                float3 toB = bkPos - hitPos;
                float dB = length(toB);
                float3 Lb = toB / max(dB, 1e-4f);
                float att = 1.0f / (1.0f + 0.042f * dB * dB);
                float3 radB = float3(0.28f, 1.20f, 2.25f) * att * 1.85f;
                direct += evalGGXLight(worldN, V, Lb, radB, albedo, metallic, roughness, clearcoat);
            }

            // Hemisphere IBL Ambient modulated by RTAO contact shadows (moody 3DMark Port Royal contrast!)
            float hemi = worldN.y * 0.5f + 0.5f;
            float3 ambSky = mix(float3(0.025f, 0.036f, 0.056f), float3(0.095f, 0.145f, 0.225f), hemi);
            float3 ambient = albedo * (1.0f - metallic * 0.72f) * ambSky * rtao;
            float3 shaded = ambient + direct + emissive;

            // Roughness-Guided Glossy BVH Ray-Traced Reflection Bounce (temporally denoised by DLSS 4!)
            float NdotV = max(dot(worldN, V), 0.001f);
            float3 F0 = mix(float3(0.04f), albedo, metallic);
            float3 fresnel = F0 + (1.0f - F0) * pow(1.0f - NdotV, 5.0f);
            float coatF = (0.04f + 0.96f * pow(1.0f - NdotV, 5.0f)) * clearcoat;
            float3 reflWeight = clamp(fresnel * (1.0f - roughness * 0.70f) + float3(coatF * 0.85f), 0.0f, 0.94f);
            float maxRefl = max(reflWeight.x, max(reflWeight.y, reflWeight.z));

            if (u.rtEffects != 0 && maxRefl > 0.06f && bounce + 1 < maxBounces) {
                accum += throughput * shaded * (1.0f - maxRefl * 0.52f);
                throughput *= reflWeight;
                float3 idealR = reflect(rd, worldN);
                float effRough = (clearcoat > 0.7f) ? (roughness * 0.25f) : roughness;
                float spread = effRough * effRough * 0.38f;
                ro = hitPos + worldN * 0.014f;
                rd = (spread > 0.005f) ? makePerturbedDir(idealR, spread, h1, h2) : idealR;
                if (dot(rd, worldN) < 0.02f) rd = idealR;
            } else {
                if (u.rtEffects != 0 && maxRefl > 0.08f) {
                    accum += throughput * (shaded + sampleDeepSpaceVista(reflect(rd, worldN), u.time) * reflWeight * 0.45f);
                } else {
                    accum += throughput * shaded;
                }
                break;
            }
        }

        // Volumetric Ion Drive Plasma Core + Subtle Moody Sci-Fi Atmospheric Depth Scattering!
        {
            float3 relR = reactorPos - primaryRO;
            float projR = clamp(dot(relR, primaryRD), 0.0f, firstDist);
            float3 closestR = primaryRO + primaryRD * projR;
            float dR = length(closestR - reactorPos);
            float reactorHalo = exp(-dR * 0.85f) * smoothstep(0.4f, 2.6f, firstDist);
            float fusionCore = exp(-dR * 2.60f) * smoothstep(0.3f, 2.2f, firstDist);
            accum += (float3(1.15f, 0.42f, 0.08f) * reactorHalo * 0.20f
                    + float3(2.80f, 1.45f, 0.52f) * fusionCore * 0.32f) * plasmaPulse;

            // Subtle dark-sapphire atmospheric depth haze (keeps deep-space windows crystal clear!)
            float depthHaze = (1.0f - exp(-firstDist * 0.015f));
            accum = mix(accum, float3(0.012f, 0.032f, 0.062f), depthHaze * 0.16f);
        }

        colorTex.write(half4(half3(accum), 1.0h), gid);
        depthTex.write(firstDepth, gid);
        motionTex.write(half4(half(firstMV.x), half(firstMV.y), 0.0h, 0.0h), gid);
    }
    """
}
