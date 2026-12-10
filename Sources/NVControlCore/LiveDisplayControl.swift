import CoreGraphics
import Foundation

public struct DisplayModeOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let refreshHz: Int
    public let exactRefreshHz: Double
    public let isHiDPI: Bool
    public let isCurrent: Bool

    public var resolutionLabel: String {
        isHiDPI ? "\(width) × \(height) (HiDPI)" : "\(width) × \(height)"
    }
}

public struct LiveColorTone: Equatable, Sendable {
    public var gamma: Double = 1.0      // 0.70 ... 1.50 (1.0 = neutral)
    public var contrast: Double = 1.0   // 0.75 ... 1.35 (1.0 = neutral)
    public var warmth: Double = 0.0     // -0.25 (cool) ... +0.25 (warm), 0.0 = neutral

    public init(gamma: Double = 1.0, contrast: Double = 1.0, warmth: Double = 0.0) {
        self.gamma = gamma
        self.contrast = contrast
        self.warmth = warmth
    }

    public var isNeutral: Bool {
        abs(gamma - 1.0) < 0.005 && abs(contrast - 1.0) < 0.005 && abs(warmth) < 0.005
    }
}

public enum LiveDisplayControl {
    public static func computeLUTTables(tone: LiveColorTone, entries: Int = 256) -> (r: [CGGammaValue], g: [CGGammaValue], b: [CGGammaValue]) {
        let count = max(entries, 16)
        var r = [CGGammaValue](repeating: 0, count: count)
        var g = [CGGammaValue](repeating: 0, count: count)
        var b = [CGGammaValue](repeating: 0, count: count)

        let invGamma = 1.0 / min(max(tone.gamma, 0.5), 2.5)
        let contrast = min(max(tone.contrast, 0.5), 1.8)
        let warmth = min(max(tone.warmth, -0.35), 0.35)

        let rScale = warmth >= 0 ? 1.0 : (1.0 + warmth * 0.65)
        let gScale = 1.0 - abs(warmth) * 0.14
        let bScale = warmth <= 0 ? 1.0 : (1.0 - warmth * 0.75)

        for i in 0..<count {
            let x = Double(i) / Double(count - 1)
            let centered = (x - 0.5) * contrast + 0.5
            let clamped = min(max(centered, 0.0), 1.0)
            let base = pow(clamped, invGamma)

            r[i] = CGGammaValue(min(max(base * rScale, 0.0), 1.0))
            g[i] = CGGammaValue(min(max(base * gScale, 0.0), 1.0))
            b[i] = CGGammaValue(min(max(base * bScale, 0.0), 1.0))
        }
        return (r, g, b)
    }

    public static func applyLiveColorTone(_ tone: LiveColorTone) {
        if tone.isNeutral {
            CGDisplayRestoreColorSyncSettings()
            return
        }
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &displayIDs, &count) == .success, count > 0 else { return }

        let tables = computeLUTTables(tone: tone, entries: 256)
        for i in 0..<Int(count) {
            tables.r.withUnsafeBufferPointer { rp in
                tables.g.withUnsafeBufferPointer { gp in
                    tables.b.withUnsafeBufferPointer { bp in
                        _ = CGSetDisplayTransferByTable(displayIDs[i], 256, rp.baseAddress, gp.baseAddress, bp.baseAddress)
                    }
                }
            }
        }
    }

    public static func resetColorTone() {
        CGDisplayRestoreColorSyncSettings()
    }

    public static func availableModes(for displayID: CGDirectDisplayID) -> [DisplayModeOption] {
        let opts: CFDictionary = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let rawModes = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] else {
            return []
        }
        let current = CGDisplayCopyDisplayMode(displayID)

        var seen: Set<String> = []
        var list: [DisplayModeOption] = []

        for m in rawModes {
            guard m.isUsableForDesktopGUI() else { continue }
            let w = m.width
            let h = m.height
            let pw = m.pixelWidth
            let ph = m.pixelHeight
            let exactHz = m.refreshRate > 0 ? m.refreshRate : 60.0
            let hz = Int(exactHz.rounded())
            let isHiDPI = pw > w
            let key = "\(w)x\(h)-\(pw)x\(ph)-\(hz)"
            if seen.contains(key) { continue }
            seen.insert(key)

            let isCurr: Bool
            if let current {
                let cHz = Int((current.refreshRate > 0 ? current.refreshRate : 60.0).rounded())
                isCurr = (current.width == w && current.height == h && current.pixelWidth == pw && current.pixelHeight == ph && cHz == hz)
            } else {
                isCurr = false
            }

            list.append(DisplayModeOption(
                id: key,
                width: w,
                height: h,
                pixelWidth: pw,
                pixelHeight: ph,
                refreshHz: hz,
                exactRefreshHz: exactHz,
                isHiDPI: isHiDPI,
                isCurrent: isCurr
            ))
        }

        return list.sorted { a, b in
            if a.width != b.width { return a.width > b.width }
            if a.height != b.height { return a.height > b.height }
            if a.isHiDPI != b.isHiDPI { return a.isHiDPI && !b.isHiDPI }
            return a.refreshHz > b.refreshHz
        }
    }

    public static func applyDisplayMode(displayID: CGDirectDisplayID, option: DisplayModeOption) -> Bool {
        let opts: CFDictionary = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let rawModes = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] else {
            return false
        }
        guard let target = rawModes.first(where: { m in
            let hz = Int((m.refreshRate > 0 ? m.refreshRate : 60.0).rounded())
            return m.width == option.width
                && m.height == option.height
                && m.pixelWidth == option.pixelWidth
                && m.pixelHeight == option.pixelHeight
                && hz == option.refreshHz
        }) else {
            return false
        }

        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success, let cfg else { return false }
        let err = CGConfigureDisplayWithDisplayMode(cfg, displayID, target, nil)
        guard err == .success else {
            CGCancelDisplayConfiguration(cfg)
            return false
        }
        return CGCompleteDisplayConfiguration(cfg, .permanently) == .success
    }
}
