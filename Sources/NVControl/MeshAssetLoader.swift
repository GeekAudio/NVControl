import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

struct TriUVPacked {
    var uv01: SIMD4<Float> // (u0, v0, u1, v1)
    var uv2p: SIMD4<Float> // (u2, v2, 0, 0)
}

/// Ultra-fast loader for pre-baked zlib-compressed indexed binary meshes (`NVM1`),
/// per-triangle UV buffers, and bundled PBR JPEG/PNG textures (pure CoreGraphics, zero external deps).
enum NVMeshLoader {
    private static func resolveModelURL(filename: String) -> URL? {
        let candidates: [URL] = [
            Bundle.main.resourceURL?.appendingPathComponent("Models/\(filename)"),
            Bundle.main.resourceURL?.appendingPathComponent(filename),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("assets/models/\(filename)"),
            Bundle.main.executableURL?
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("assets/models/\(filename)")
        ].compactMap { $0 }
        return candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) })
    }

    private static func decompressZlib(_ compressed: Data) -> Data? {
        // Apple's NSData.decompressed(using: .zlib) expects raw RFC-1951 deflate (no 2-byte 0x78 header or 4-byte Adler32 trailer).
        let payload: Data
        if compressed.count > 6 && compressed[0] == 0x78 {
            payload = compressed.subdata(in: 2..<(compressed.count - 4))
        } else {
            payload = compressed
        }
        return try? (payload as NSData).decompressed(using: .zlib) as Data
    }

    /// Binary layout (little-endian):
    /// Header (16B): magic "NVM1" (4B), vertCount (UInt32), triCount (UInt32), flags (UInt32)
    /// Vertices (vertCount * 18B): px, py, pz (Float32), nx, ny, nz (Int16 normalized / 32767)
    /// Triangles (triCount * 14B): i0, i1, i2 (UInt32), subMat (UInt8), paramByte (UInt8)
    static func loadBundledMesh(named name: String) -> RTMeshData? {
        guard let fileURL = resolveModelURL(filename: "\(name).nvmesh.zlib"),
              let compressed = try? Data(contentsOf: fileURL) else {
            fputs("[NVControl-GPUDemo] NVMeshLoader: missing model '\(name)'\n", stderr)
            return nil
        }
        guard let raw = decompressZlib(compressed) else {
            fputs("[NVControl-GPUDemo] NVMeshLoader: decompression failed for '\(name)' (\(compressed.count) bytes)\n", stderr)
            return nil
        }
        guard let mesh = decodeNVM1(raw) else {
            fputs("[NVControl-GPUDemo] NVMeshLoader: invalid NVM1 payload for '\(name)' (\(raw.count) raw bytes)\n", stderr)
            return nil
        }
        fputs("[NVControl-GPUDemo] NVMeshLoader: loaded '\(name)' (\(mesh.normals.count) tris)\n", stderr)
        return mesh
    }

    static func loadBundledUVBuffer(named name: String, device: MTLDevice) -> MTLBuffer? {
        guard let fileURL = resolveModelURL(filename: "\(name).bin.zlib"),
              let compressed = try? Data(contentsOf: fileURL),
              let raw = decompressZlib(compressed) else {
            return makeFallbackUVBuffer(device: device)
        }
        let triCount = raw.count / 24
        guard triCount > 0 else { return makeFallbackUVBuffer(device: device) }

        var packed: [TriUVPacked] = []
        packed.reserveCapacity(triCount)
        raw.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            for t in 0..<triCount {
                let off = t * 24
                var vals = [Float](repeating: 0, count: 6)
                memcpy(&vals, base.advanced(by: off), 24)
                packed.append(TriUVPacked(
                    uv01: SIMD4<Float>(vals[0], vals[1], vals[2], vals[3]),
                    uv2p: SIMD4<Float>(vals[4], vals[5], 0, 0)
                ))
            }
        }
        return device.makeBuffer(
            bytes: packed,
            length: packed.count * MemoryLayout<TriUVPacked>.stride,
            options: .storageModeShared
        )
    }

    static func makeFallbackUVBuffer(device: MTLDevice) -> MTLBuffer? {
        var dummy = TriUVPacked(uv01: .zero, uv2p: .zero)
        return device.makeBuffer(bytes: &dummy, length: MemoryLayout<TriUVPacked>.stride, options: .storageModeShared)
    }

    static func loadBundledTexture(filename: String, srgb: Bool, device: MTLDevice, fallbackRGBA: [UInt8] = [128, 128, 128, 255]) -> MTLTexture? {
        if let fileURL = resolveModelURL(filename: filename),
           let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
           let cgImg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            let w = cgImg.width
            let h = cgImg.height
            let bytesPerRow = w * 4
            var pixels = [UInt8](repeating: 0, count: h * bytesPerRow)
            let cs = CGColorSpaceCreateDeviceRGB()
            if let ctx = CGContext(
                data: &pixels,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                ctx.draw(cgImg, in: CGRect(x: 0, y: 0, width: w, height: h))
                let td = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: srgb ? .rgba8Unorm_srgb : .rgba8Unorm,
                    width: w,
                    height: h,
                    mipmapped: false
                )
                td.storageMode = .managed
                td.usage = .shaderRead
                if let tex = device.makeTexture(descriptor: td) {
                    tex.replace(
                        region: MTLRegionMake2D(0, 0, w, h),
                        mipmapLevel: 0,
                        withBytes: pixels,
                        bytesPerRow: bytesPerRow
                    )
                    return tex
                }
            }
        }

        // Safe 1x1 fallback texture
        let td = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: srgb ? .rgba8Unorm_srgb : .rgba8Unorm,
            width: 1,
            height: 1,
            mipmapped: false
        )
        td.storageMode = .managed
        td.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: td) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: fallbackRGBA, bytesPerRow: 4)
        return tex
    }

    static func decodeNVM1(_ data: Data) -> RTMeshData? {
        guard data.count >= 16 else { return nil }
        return data.withUnsafeBytes { rawBuf -> RTMeshData? in
            guard let base = rawBuf.baseAddress else { return nil }
            let magic = rawBuf.load(fromByteOffset: 0, as: UInt32.self)
            guard magic == 0x314D564E else { return nil }

            let vertCount = Int(rawBuf.load(fromByteOffset: 4, as: UInt32.self))
            let triCount = Int(rawBuf.load(fromByteOffset: 8, as: UInt32.self))
            guard vertCount > 0, triCount > 0 else { return nil }

            let vertStride = 18
            let triStride = 14
            let vertsOffset = 16
            let trisOffset = vertsOffset + vertCount * vertStride
            let requiredBytes = trisOffset + triCount * triStride
            guard data.count >= requiredBytes else { return nil }

            var positions = [SIMD3<Float>]()
            var normals = [SIMD3<Float>]()
            positions.reserveCapacity(vertCount)
            normals.reserveCapacity(vertCount)

            let invScale: Float = 1.0 / 32767.0
            for v in 0..<vertCount {
                let off = vertsOffset + v * vertStride
                var px: Float = 0, py: Float = 0, pz: Float = 0
                var nx: Int16 = 0, ny: Int16 = 0, nz: Int16 = 0
                memcpy(&px, base.advanced(by: off), 4)
                memcpy(&py, base.advanced(by: off + 4), 4)
                memcpy(&pz, base.advanced(by: off + 8), 4)
                memcpy(&nx, base.advanced(by: off + 12), 2)
                memcpy(&ny, base.advanced(by: off + 14), 2)
                memcpy(&nz, base.advanced(by: off + 16), 2)
                positions.append(SIMD3<Float>(px, py, pz))
                let nv = SIMD3<Float>(Float(nx) * invScale, Float(ny) * invScale, Float(nz) * invScale)
                let len = simd_length(nv)
                normals.append(len > 1e-4 ? (nv / len) : SIMD3<Float>(0, 1, 0))
            }

            var mesh = RTMeshData()
            mesh.vertices.reserveCapacity(triCount * 3)
            mesh.normals.reserveCapacity(triCount)

            for t in 0..<triCount {
                let off = trisOffset + t * triStride
                var i0: UInt32 = 0, i1: UInt32 = 0, i2: UInt32 = 0
                memcpy(&i0, base.advanced(by: off), 4)
                memcpy(&i1, base.advanced(by: off + 4), 4)
                memcpy(&i2, base.advanced(by: off + 8), 4)
                let subMat = rawBuf.load(fromByteOffset: off + 12, as: UInt8.self)
                let paramByte = rawBuf.load(fromByteOffset: off + 13, as: UInt8.self)

                let a = Int(i0), b = Int(i1), c = Int(i2)
                guard a < vertCount, b < vertCount, c < vertCount else { continue }
                let paramA = Float(paramByte) / 255.0
                let paramB: Float = (subMat == 10 || subMat == 11) ? 2.6 : 1.0
                mesh.addTri(
                    positions[a], positions[b], positions[c],
                    normals[a], normals[b], normals[c],
                    subMat: Float(subMat),
                    paramA: paramA,
                    paramB: paramB
                )
            }
            return mesh
        }
    }
}
