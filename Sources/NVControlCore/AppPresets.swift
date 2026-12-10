import Foundation

public struct PerformancePreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let icon: String
    public let values: [String: String?]

    public init(id: String, name: String, subtitle: String, icon: String, values: [String: String?]) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.icon = icon
        self.values = values
    }
}

public enum DriverPresets {
    public static func all(
        for arch: GpuArchitecture,
        isSmallBar: Bool = false,
        hasTensorCores: Bool = true
    ) -> [PerformancePreset] {
        let localMapValue = isSmallBar ? "1" : "apps"
        let vramSpillValue: String? = isSmallBar ? "1" : nil
        let nvconvMmaValue: String? = hasTensorCores ? nil : "0"

        let gamingValues: [String: String?] = [
            "color-compression": "1",
            "local-map-sysmem": localMapValue,
            "shared-vram": "apps",
            "shared-vram-budget": isSmallBar ? "256" : "512",
            "vram-spill": vramSpillValue,
            "pretranslate": "apps",
            "pretranslate-threads": "4",
            "pipeline-threads": "8",
            "private-pool": "1",
            "image-pool": "1",
            "hazard": "apps",
            "hazard-dispatch": "1",
            "image-layout-general": "1",
            "nvconv-mma": nvconvMmaValue,
            "gdq-dq": arch.supportsGDQ ? "1" : nil,
            "queue-depth": arch.supportsGDQ ? nil : "6"
        ]

        return [
            PerformancePreset(
                id: "balanced-apps",
                name: "Balanced Apps",
                subtitle: isSmallBar
                    ? "Small-BAR safe daily profile: DCC, System-RAM descriptors, VRAM spill & Hazard for apps; WindowServer untouched."
                    : "Recommended daily driver: DCC, BAR1 VRAM, Shared VRAM, and Hazard Tracking for apps; WindowServer stays untouched.",
                icon: "gauge.with.dots.needle.50percent",
                values: [
                    "color-compression": "1",
                    "local-map-sysmem": localMapValue,
                    "shared-vram": "apps",
                    "shared-vram-budget": isSmallBar ? "256" : "512",
                    "vram-spill": vramSpillValue,
                    "pretranslate": "apps",
                    "pretranslate-threads": "4",
                    "pipeline-threads": "8",
                    "private-pool": "1",
                    "image-pool": "1",
                    "hazard": "apps",
                    "hazard-dispatch": "1",
                    "image-layout-general": "1",
                    "nvconv-mma": nvconvMmaValue,
                    "gdq-dq": nil,
                    "queue-depth": nil
                ]
            ),
            PerformancePreset(
                id: "max-gaming",
                name: "Max Gaming",
                subtitle: arch.supportsGDQ
                    ? "All Balanced Apps optimizations plus hardware Dependent-QMD compute chaining (GDQ) for \(arch.rawValue)."
                    : "All Balanced Apps optimizations tuned for lowest frame latency on \(arch.rawValue).",
                icon: "flame.fill",
                values: gamingValues
            ),
            PerformancePreset(
                id: "low-latency",
                name: "Competitive Low Latency",
                subtitle: "Balanced Apps plus reduced GPU queue depth (4 frames) for snappier input response.",
                icon: "bolt.fill",
                values: [
                    "color-compression": "1",
                    "local-map-sysmem": localMapValue,
                    "shared-vram": "apps",
                    "shared-vram-budget": isSmallBar ? "256" : "512",
                    "vram-spill": vramSpillValue,
                    "pretranslate": "apps",
                    "pretranslate-threads": "4",
                    "pipeline-threads": "8",
                    "private-pool": "1",
                    "image-pool": "1",
                    "hazard": "apps",
                    "hazard-dispatch": "1",
                    "image-layout-general": "1",
                    "nvconv-mma": nvconvMmaValue,
                    "gdq-dq": nil,
                    "queue-depth": "4"
                ]
            ),
            PerformancePreset(
                id: "safe-stock",
                name: "Safe / Stock",
                subtitle: "Clears custom performance overrides in nvrm610.conf to restore baseline driver behavior for troubleshooting.",
                icon: "shield.checkered",
                values: [
                    "color-compression": nil,
                    "local-map-sysmem": nil,
                    "shared-vram": nil,
                    "shared-vram-budget": nil,
                    "vram-spill": nil,
                    "pretranslate": nil,
                    "pretranslate-threads": nil,
                    "pipeline-threads": nil,
                    "private-pool": nil,
                    "image-pool": nil,
                    "hazard": nil,
                    "hazard-dispatch": nil,
                    "image-layout-general": nil,
                    "nvconv-mma": nil,
                    "gdq-dq": nil,
                    "queue-depth": nil
                ]
            )
        ]
    }
}
