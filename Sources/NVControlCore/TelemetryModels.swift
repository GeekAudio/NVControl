import Foundation

public enum GpuArchitecture: String, Sendable {
    case turing = "Turing (RTX 20 / GTX 16)"
    case ampere = "Ampere (RTX 30)"
    case ada = "Ada Lovelace (RTX 40)"
    case hopper = "Hopper"
    case blackwell = "Blackwell (RTX 50)"
    case unknown = "NVIDIA GPU"

    public var supportsGDQ: Bool {
        switch self {
        case .ampere, .ada, .blackwell: return true
        case .turing, .hopper, .unknown: return false
        }
    }

    public static func detect(from name: String) -> GpuArchitecture {
        let u = name.uppercased()
        if u.contains("5090") || u.contains("5080") || u.contains("5070") || u.contains("5060") || u.contains("5050")
            || u.contains("GB2") || u.contains("BLACKWELL") || u.contains("RTX PRO") {
            return .blackwell
        }
        if u.contains("4090") || u.contains("4080") || u.contains("4070") || u.contains("4060") || u.contains("4050")
            || u.contains("AD1") || u.contains("ADA") || u.contains("L40") || u.contains("L4 ") {
            return .ada
        }
        if u.contains("3090") || u.contains("3080") || u.contains("3070") || u.contains("3060") || u.contains("3050")
            || u.contains("GA1") || u.contains("AMPERE")
            || u.contains("A500") || u.contains("A1000") || u.contains("A2000") || u.contains("A3000") || u.contains("A4000")
            || u.contains("A4500") || u.contains("A5000") || u.contains("A5500") || u.contains("A6000") {
            return .ampere
        }
        if u.contains("2080") || u.contains("2070") || u.contains("2060") || u.contains("1660") || u.contains("1650") || u.contains("1630")
            || u.contains("TU1") || u.contains("TURING") || u.contains("TITAN RTX") || u.contains("QUADRO RTX") || u.contains("QUADRO T")
            || u.contains("T400") || u.contains("T500") || u.contains("T550") || u.contains("T600")
            || u.contains("T1000") || u.contains("T1200") || u.contains("T2000") {
            return .turing
        }
        if u.contains("H100") || u.contains("H200") || u.contains("GH1") || u.contains("HOPPER") {
            return .hopper
        }
        return .unknown
    }

    public static func detectHasTensorCores(from name: String) -> Bool {
        let u = name.uppercased()
        if u.contains("GTX 16") || u.contains("1660") || u.contains("1650") || u.contains("1630")
            || u.contains("TU116") || u.contains("TU117")
            || u.contains("QUADRO T")
            || u.contains("T400") || u.contains("T500") || u.contains("T550") || u.contains("T600")
            || u.contains("T1000") || u.contains("T1200") || u.contains("T2000") {
            return false
        }
        return true
    }
}

public struct ThrottleReason: Identifiable, Hashable, Sendable {
    public let mask: UInt32
    public let label: String
    public let isWarning: Bool

    public var id: UInt32 { mask }
}

public struct SmiSnapshot: Equatable, Sendable {
    public var temperatureC: Double?
    public var powerW: Double?
    public var powerLimitRequestedW: Double?
    public var powerLimitEnforcedW: Double?
    public var graphicsClockMHz: Int?
    public var graphicsTargetMHz: Int?
    public var memoryClockMHz: Int?
    public var memoryTargetMHz: Int?
    public var videoClockMHz: Int?
    public var smClockMHz: Int?
    public var pstate: String?
    public var gpuUtilPct: Int?
    public var memoryUtilPct: Int?
    public var nvencUtilPct: Int?
    public var nvdecUtilPct: Int?
    public var throttleMask: UInt32?
    public var fanRPM: Int?
    public var tgpSummary: String?
    public var available: Bool = false

    public init() {}

    public var decodedThrottleReasons: [ThrottleReason] {
        guard let mask = throttleMask, mask != 0 else { return [] }
        let table: [(UInt32, String, Bool)] = [
            (0x0001, "GPU Idle", false),
            (0x0002, "App Clocks", false),
            (0x0004, "SW Power Cap", false),
            (0x0008, "HW Slowdown", true),
            (0x0010, "Sync Boost", false),
            (0x0020, "SW Thermal", true),
            (0x0040, "HW Thermal", true),
            (0x0080, "HW Power Brake", true),
            (0x0100, "Display Clock", false)
        ]
        var list = table.compactMap { bit, name, warn in
            (mask & bit) != 0 ? ThrottleReason(mask: bit, label: name, isWarning: warn) : nil
        }
        if list.isEmpty {
            list.append(ThrottleReason(mask: mask, label: String(format: "0x%x", mask), isWarning: false))
        }
        return list
    }
}

public struct KernelTelemetry: Equatable, Sendable {
    public var wiredPages: UInt64 = 0
    public var peakWiredPages: UInt64 = 0
    public var capWiredPages: UInt64 = 0
    public var refusedWiredAllocs: UInt64 = 0
    public var surfaceGpuTimeouts: UInt64 = 0
    public var surfaceGpuWaits: UInt64 = 0
    public var surfaceGpuWaitMaxUs: UInt64 = 0
    public var vramMappedBytes: UInt64 = 0
    public var vramBudgetBytes: UInt64 = 0
    public var vramDisplayBytes: UInt64 = 0
    public var flipCount: UInt64 = 0
    public var flipUsSum: UInt64 = 0
    public var flipUsMax: UInt64 = 0
    public var vramPrezeroHits: UInt64 = 0
    public var vramPrezeroMisses: UInt64 = 0
    public var vramPrezeroPoolBytes: UInt64 = 0
    public var swapUsedMB: Double = 0
    public var swapTotalMB: Double = 0
    public var tgpPresent: Bool = false
    public var tgpEnabled: Bool = false
    public var tgpStateOn: Bool = false
    public var tgpOnAC: Bool = false

    public init() {}

    public var wiredMiB: Double { Double(wiredPages * 4096) / (1024.0 * 1024.0) }
    public var peakWiredMiB: Double { Double(peakWiredPages * 4096) / (1024.0 * 1024.0) }
    public var capWiredMiB: Double { Double(capWiredPages * 4096) / (1024.0 * 1024.0) }
    public var vramMappedMiB: Double { Double(vramMappedBytes) / (1024.0 * 1024.0) }
    public var vramBudgetMiB: Double { Double(vramBudgetBytes) / (1024.0 * 1024.0) }
    public var avgFlipUs: Double { flipCount > 0 ? Double(flipUsSum) / Double(flipCount) : 0 }
    public var vramPrezeroPoolMiB: Double { Double(vramPrezeroPoolBytes) / (1024.0 * 1024.0) }
    public var vramPrezeroHitRatePct: Double {
        let total = vramPrezeroHits + vramPrezeroMisses
        return total > 0 ? (Double(vramPrezeroHits) / Double(total)) * 100.0 : 0
    }
}

public struct LoadedKextInfo: Identifiable, Equatable, Sendable {
    public let bundleId: String
    public let version: String
    public let uuid: String

    public var id: String { bundleId }

    public init(bundleId: String, version: String, uuid: String) {
        self.bundleId = bundleId
        self.version = version
        self.uuid = uuid
    }
}

public struct GpuHardwareInfo: Equatable, Sendable {
    public var name: String = "NVIDIA GPU"
    public var architecture: GpuArchitecture = .unknown
    public var recommendedVramMB: Int = 0
    public var bar1SizeMB: Int? = nil
    public var hasTensorCores: Bool = true
    public var hasUnifiedMemory: Bool = false
    public var metalDetected: Bool = false
    public var supportsRaytracing: Bool = false
    public var dlssInstalled: Bool = false
    public var dlssVersion: String? = nil
    public var dlssHasRayReconstruction: Bool = false
    public var dlssHasFrameGen: Bool = false

    public var isSmallBar: Bool {
        guard let bar1 = bar1SizeMB, bar1 > 0, recommendedVramMB > 0 else { return false }
        return bar1 < recommendedVramMB
    }

    public init() {}
}

public struct DisplayInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayID: UInt32
    public let name: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let scaleFactor: Double
    public let refreshHz: Int
    public let supportsEDR: Bool
    public let maxEDRHeadroom: Double
    public let availableModes: [DisplayModeOption]

    public init(
        id: String,
        displayID: UInt32 = 0,
        name: String,
        pixelWidth: Int,
        pixelHeight: Int,
        scaleFactor: Double,
        refreshHz: Int,
        supportsEDR: Bool,
        maxEDRHeadroom: Double,
        availableModes: [DisplayModeOption] = []
    ) {
        self.id = id
        self.displayID = displayID
        self.name = name
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.scaleFactor = scaleFactor
        self.refreshHz = refreshHz
        self.supportsEDR = supportsEDR
        self.maxEDRHeadroom = maxEDRHeadroom
        self.availableModes = availableModes
    }

    public var logicalResolution: String {
        let lw = Int(Double(pixelWidth) / max(scaleFactor, 1.0))
        let lh = Int(Double(pixelHeight) / max(scaleFactor, 1.0))
        return "\(lw) × \(lh)"
    }
}

public struct BackupEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let rollbackScriptPath: String?
    public let modifiedAt: Date?

    public init(name: String, path: String, rollbackScriptPath: String?, modifiedAt: Date?) {
        self.id = path
        self.name = name
        self.path = path
        self.rollbackScriptPath = rollbackScriptPath
        self.modifiedAt = modifiedAt
    }
}

public struct TelemetrySample: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp: Date
    public let tempC: Double
    public let powerW: Double
    public let gpuUtilPct: Double
    public let wiredMiB: Double

    public init(timestamp: Date = Date(), tempC: Double, powerW: Double, gpuUtilPct: Double, wiredMiB: Double) {
        self.timestamp = timestamp
        self.tempC = tempC
        self.powerW = powerW
        self.gpuUtilPct = gpuUtilPct
        self.wiredMiB = wiredMiB
    }
}

public enum TelemetryParsers {
    public static func parseSmiOutput(_ text: String) -> SmiSnapshot {
        var snap = SmiSnapshot()
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard parts.count >= 2 else { continue }

            switch parts[0] {
            case "temperature_c":
                if let v = Double(parts[1]) { snap.temperatureC = v; snap.available = true }
            case "power_w":
                if let v = Double(parts[1]) { snap.powerW = v; snap.available = true }
            case "power_limit_w":
                if parts.count >= 5, parts[1] == "requested", parts[3] == "enforced" {
                    snap.powerLimitRequestedW = Double(parts[2])
                    snap.powerLimitEnforcedW = Double(parts[4])
                    snap.available = true
                }
            case "clock_mhz_graphics":
                if let v = Double(parts[1]) { snap.graphicsClockMHz = Int(v.rounded()); snap.available = true }
                if parts.count >= 4, parts[2] == "target" { snap.graphicsTargetMHz = Int(parts[3]) }
            case "clock_mhz_memory":
                if let v = Double(parts[1]) { snap.memoryClockMHz = Int(v.rounded()); snap.available = true }
                if parts.count >= 4, parts[2] == "target" { snap.memoryTargetMHz = Int(parts[3]) }
            case "clock_mhz_video":
                if let v = Double(parts[1]) { snap.videoClockMHz = Int(v.rounded()) }
            case "clock_mhz_sm":
                if let v = Double(parts[1]) { snap.smClockMHz = Int(v.rounded()) }
            case "pstate":
                if parts[1] != "n/a" { snap.pstate = parts[1]; snap.available = true }
            case "util_gpu_pct":
                if let v = Int(parts[1]) { snap.gpuUtilPct = v; snap.available = true }
            case "util_memory_pct":
                if let v = Int(parts[1]) { snap.memoryUtilPct = v }
            case "util_nvenc_pct":
                if let v = Int(parts[1]) { snap.nvencUtilPct = v }
            case "util_nvdec_pct":
                if let v = Int(parts[1]) { snap.nvdecUtilPct = v }
            case "throttle_reasons":
                if parts[1].hasPrefix("0x"), let v = UInt32(parts[1].dropFirst(2), radix: 16) {
                    snap.throttleMask = v
                }
            case "fan_rpm":
                if let v = Int(parts[1]) { snap.fanRPM = v }
            case "tgp_mode":
                snap.tgpSummary = parts.dropFirst().joined(separator: " ")
            default:
                break
            }
        }
        return snap
    }

    public static func parseSwapUsage(_ text: String) -> (usedMB: Double, totalMB: Double) {
        func extract(_ label: String) -> Double {
            guard let range = text.range(of: "\(label) = ") else { return 0 }
            let rest = text[range.upperBound...]
            let token = rest.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
            if token.hasSuffix("M") {
                return Double(token.dropLast()) ?? 0
            }
            if token.hasSuffix("G") {
                return (Double(token.dropLast()) ?? 0) * 1024.0
            }
            return Double(token) ?? 0
        }
        return (extract("used"), extract("total"))
    }

    public static func parseKmutilNullmoth(_ text: String) -> [LoadedKextInfo] {
        var result: [LoadedKextInfo] = []
        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine)
            guard line.contains("com.nullmoth.") else { continue }
            let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let idIdx = tokens.firstIndex(where: { $0.hasPrefix("com.nullmoth.") }) else { continue }
            let bundleId = tokens[idIdx]
            let version = (idIdx + 1 < tokens.count)
                ? tokens[idIdx + 1].trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                : "?"
            let uuid = (idIdx + 2 < tokens.count) ? tokens[idIdx + 2] : "?"
            result.append(LoadedKextInfo(bundleId: bundleId, version: version, uuid: uuid))
        }
        return result.sorted { $0.bundleId < $1.bundleId }
    }

    public static func sanitizeDiagnostics(_ text: String, username: String) -> String {
        var cleaned = text
        if !username.isEmpty {
            cleaned = cleaned.replacingOccurrences(of: "/Users/\(username)", with: "/Users/<user>")
            cleaned = cleaned.replacingOccurrences(of: username, with: "<user>", options: .caseInsensitive)
        }
        if let ipRegex = try? NSRegularExpression(pattern: "\\b(?:192\\.168|10\\.[0-9]{1,3}|172\\.(?:1[6-9]|2[0-9]|3[0-1]))\\.[0-9]{1,3}\\.[0-9]{1,3}\\b") {
            let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
            cleaned = ipRegex.stringByReplacingMatches(in: cleaned, range: range, withTemplate: "<local-ip>")
        }
        return cleaned
    }
}
