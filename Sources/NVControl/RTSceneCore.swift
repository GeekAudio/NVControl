import Foundation
import Metal
import simd

enum GPUDemoMode: Int, CaseIterable, Sendable {
    case dlssSplit = 0
    case rtDlss = 1
    case rtNative = 2
    case rawLowRes = 3
}

struct TriVertexNormals {
    // .xyz = smooth vertex normal; .w = packed per-triangle material metadata
    // n0.w = subMaterialId, n1.w = variant/seed/metallicity, n2.w = emissive boost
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
    var viewMode: Int32      // 0=split, 1=rt+dlss, 2=rt native, 3=raw 360p
    var rtEffects: Int32     // 1=full GGX RT + RTAO, 0=primary only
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
        let cross = simd_cross(b - a, c - a)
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
        addFlatQuad(SIMD3(x0, y1, z0), SIMD3(x0, y1, z1), SIMD3(x1, y1, z1), SIMD3(x1, y1, z0), subMat: subMat, paramA: paramA, paramB: paramB)
        addFlatQuad(SIMD3(x0, y0, z0), SIMD3(x1, y0, z0), SIMD3(x1, y0, z1), SIMD3(x0, y0, z1), subMat: subMat, paramA: paramA, paramB: paramB)
        addFlatQuad(SIMD3(x0, y0, z0), SIMD3(x0, y1, z0), SIMD3(x1, y1, z0), SIMD3(x1, y0, z0), subMat: subMat, paramA: paramA, paramB: paramB)
        addFlatQuad(SIMD3(x1, y0, z1), SIMD3(x1, y1, z1), SIMD3(x0, y1, z1), SIMD3(x0, y0, z1), subMat: subMat, paramA: paramA, paramB: paramB)
        addFlatQuad(SIMD3(x0, y0, z1), SIMD3(x0, y1, z1), SIMD3(x0, y1, z0), SIMD3(x0, y0, z0), subMat: subMat, paramA: paramA, paramB: paramB)
        addFlatQuad(SIMD3(x1, y0, z0), SIMD3(x1, y1, z0), SIMD3(x1, y1, z1), SIMD3(x1, y0, z1), subMat: subMat, paramA: paramA, paramB: paramB)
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

    static func makeScale(_ s: Float) -> simd_float4x4 {
        simd_float4x4(
            SIMD4<Float>(s, 0, 0, 0),
            SIMD4<Float>(0, s, 0, 0),
            SIMD4<Float>(0, 0, s, 0),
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

enum RTPostShaders {
    static let bloomShadersMSL = """
    #include <metal_stdlib>
    using namespace metal;

    static float3 brightExtract(float3 c) {
        float lum = dot(c, float3(0.2126f, 0.7152f, 0.0722f));
        float knee = max(lum - 0.85f, 0.0f);
        float soft = knee / (knee + 0.65f);
        return c * (soft * 1.40f) / max(lum, 1e-4f);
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
