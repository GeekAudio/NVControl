import XCTest
@testable import NVControlCore

final class NVControlCoreTests: XCTestCase {
    func testConfUserBlockPreservesOutsideLinesAndUpdatesAtomically() throws {
        let initial = """
        NVMTL_VRAM_HEADROOM_MB=768
        NVMTL_NVENCVT=1

        # --- my settings, kept on update ---
        NVMTL_COLOR_COMPRESSION=1
        NVMTL_PIPELINE_THREADS=8
        # --- end my settings ---
        """

        let updated = ConfigEngine.confSetUserBlock(in: initial, key: "NVMTL_HAZARD", value: "apps")
        XCTAssertTrue(updated.contains("NVMTL_VRAM_HEADROOM_MB=768"))
        XCTAssertEqual(ConfigEngine.confGetUserBlock(from: updated, key: "NVMTL_COLOR_COMPRESSION"), "1")
        XCTAssertEqual(ConfigEngine.confGetUserBlock(from: updated, key: "NVMTL_HAZARD"), "apps")

        let removed = ConfigEngine.confSetUserBlock(in: updated, key: "NVMTL_HAZARD", value: nil)
        XCTAssertNil(ConfigEngine.confGetUserBlock(from: removed, key: "NVMTL_HAZARD"))
        XCTAssertEqual(ConfigEngine.confGetUserBlock(from: removed, key: "NVMTL_COLOR_COMPRESSION"), "1")
    }

    func testConfUserBlockCreatedAndRemovedCleanlyWhenEmpty() {
        let initial = "NVMTL_VRAM_HEADROOM_MB=768\n"
        let withOne = ConfigEngine.confSetUserBlock(in: initial, key: "NVMTL_COLOR_COMPRESSION", value: "1")
        XCTAssertTrue(withOne.contains(DriverCatalog.blockStart))
        XCTAssertTrue(withOne.contains("NVMTL_COLOR_COMPRESSION=1"))

        let cleared = ConfigEngine.confSetUserBlock(in: withOne, key: "NVMTL_COLOR_COMPRESSION", value: nil)
        XCTAssertFalse(cleared.contains(DriverCatalog.blockStart))
        XCTAssertTrue(cleared.contains("NVMTL_VRAM_HEADROOM_MB=768"))
    }

    func testBootArgsPreservesAllUnrelatedHackintoshArgs() {
        let line = "keepsyms=1 alcid=11 -lilubetaall nvfb=1 nvfbhidpi=1 nvrmtgp=1"
        let added = ConfigEngine.bootArgSet(in: line, key: "nvfbhdr", value: "1")
        XCTAssertEqual(added, "keepsyms=1 alcid=11 -lilubetaall nvfb=1 nvfbhidpi=1 nvrmtgp=1 nvfbhdr=1")

        let replaced = ConfigEngine.bootArgSet(in: added, key: "nvfbhidpi", value: "0")
        XCTAssertEqual(ConfigEngine.bootArgGet(from: replaced, key: "nvfbhidpi"), "0")
        XCTAssertEqual(ConfigEngine.bootArgGet(from: replaced, key: "alcid"), "11")
        XCTAssertTrue(replaced.contains("-lilubetaall"))

        let removed = ConfigEngine.bootArgSet(in: replaced, key: "nvfbhdr", value: nil)
        XCTAssertNil(ConfigEngine.bootArgGet(from: removed, key: "nvfbhdr"))
        XCTAssertTrue(removed.contains("nvrmtgp=1"))
    }

    func testValidationRejectsInjectionAndOutOfRangeValues() {
        let fpsDesc = DriverCatalog.byId["fps-limit"]!
        XCTAssertEqual(try ConfigEngine.normalize(fpsDesc, rawValue: "Minecraft=144,*=0"), "Minecraft=144,*=0")
        XCTAssertEqual(try ConfigEngine.normalize(fpsDesc, rawValue: "60"), "60")
        XCTAssertNil(try ConfigEngine.normalize(fpsDesc, rawValue: "default"))
        XCTAssertThrowsError(try ConfigEngine.normalize(fpsDesc, rawValue: "Game=60;rm -rf /"))
        XCTAssertThrowsError(try ConfigEngine.normalize(fpsDesc, rawValue: "5"))
        XCTAssertThrowsError(try ConfigEngine.normalize(fpsDesc, rawValue: "1001"))

        let hzDesc = DriverCatalog.byId["startup-hz"]!
        XCTAssertEqual(try ConfigEngine.normalize(hzDesc, rawValue: "144"), "144")
        XCTAssertThrowsError(try ConfigEngine.normalize(hzDesc, rawValue: "500"))
        XCTAssertThrowsError(try ConfigEngine.normalize(hzDesc, rawValue: "-1"))

        let localMapDesc = DriverCatalog.byId["local-map-sysmem"]!
        XCTAssertEqual(try ConfigEngine.normalize(localMapDesc, rawValue: "apps"), "apps")
        XCTAssertEqual(try ConfigEngine.normalize(localMapDesc, rawValue: "0"), "0")
        XCTAssertThrowsError(try ConfigEngine.normalize(localMapDesc, rawValue: "apps;id"))
    }

    func testFpsRulesRoundTrip() {
        let encoded = ConfigEngine.encodeFpsRules(
            globalLimit: 0,
            appRules: [FpsRule(appName: "Minecraft", limit: 144), FpsRule(appName: "Blender", limit: 60)]
        )
        XCTAssertEqual(encoded, "Minecraft=144,Blender=60,*=0")
        let parsed = ConfigEngine.parseFpsRules(encoded)
        XCTAssertEqual(parsed.globalLimit, 0)
        XCTAssertEqual(parsed.appRules.count, 2)
        XCTAssertEqual(parsed.appRules[0].appName, "Minecraft")
        XCTAssertEqual(parsed.appRules[0].limit, 144)
    }

    func testBuildPlanSeparatesConfAndBootArgsAndTracksEffects() throws {
        let conf = """
        NVMTL_NVENCVT=1

        # --- my settings, kept on update ---
        NVMTL_COLOR_COMPRESSION=1
        # --- end my settings ---
        """
        let bootArgs = "alcid=11 nvfb=1"

        let plan = try ConfigEngine.buildPlan(
            desiredValues: [
                "color-compression": "1",
                "hazard": "apps",
                "hdr": "1"
            ],
            currentConfText: conf,
            currentBootArgs: bootArgs
        )

        XCTAssertEqual(plan.changes.count, 2)
        XCTAssertTrue(plan.needsReboot)
        XCTAssertNotNil(plan.newConfText)
        XCTAssertNotNil(plan.newBootArgs)
        XCTAssertEqual(ConfigEngine.confGetUserBlock(from: plan.newConfText!, key: "NVMTL_HAZARD"), "apps")
        XCTAssertEqual(ConfigEngine.bootArgGet(from: plan.newBootArgs!, key: "nvfbhdr"), "1")
    }

    func testSmiParserAndThrottleDecoder() {
        let sample = """
        temperature_c 54.5
        power_w 42.125
        power_limit_w requested 105.0 enforced 105.0
        clock_mhz_graphics 2355 target 2400
        clock_mhz_memory 8001 target 8001
        clock_mhz_video 1950 target 1950
        clock_mhz_sm 2355 target 2400
        pstate P0
        util_gpu_pct 87
        util_memory_pct 42
        util_nvenc_pct 12
        util_nvdec_pct 0
        throttle_reasons 0x5
        fan_rpm 3200
        tgp_mode on (follow power source yes, power source mains)
        """
        let snap = TelemetryParsers.parseSmiOutput(sample)
        XCTAssertTrue(snap.available)
        XCTAssertEqual(snap.temperatureC, 54.5)
        XCTAssertEqual(snap.powerW, 42.125)
        XCTAssertEqual(snap.powerLimitEnforcedW, 105.0)
        XCTAssertEqual(snap.graphicsClockMHz, 2355)
        XCTAssertEqual(snap.memoryClockMHz, 8001)
        XCTAssertEqual(snap.pstate, "P0")
        XCTAssertEqual(snap.gpuUtilPct, 87)
        XCTAssertEqual(snap.nvencUtilPct, 12)
        XCTAssertEqual(snap.fanRPM, 3200)
        XCTAssertEqual(snap.decodedThrottleReasons.map(\.label), ["GPU Idle", "SW Power Cap"])
    }

    func testKmutilParserAndDiagnosticsSanitizer() {
        let kmutilSample = """
          145    0 0xffffff7f9829d000 0x35c0d    0x35c0d    com.nullmoth.NVRMFB (3.2) 3BEA59E2-1A5D-3AEA-A9EE-D7B8EBB8B5F7 <136 19 7 6 3 1>
          161    0 0xffffff7f97326000 0xe232cc   0xe232cc   com.nullmoth.NVRM (0.1) 26F11754-37FC-3188-80F2-C53D74DD9C09 <19 17 9 7 6 3 1>
        """
        let kexts = TelemetryParsers.parseKmutilNullmoth(kmutilSample)
        XCTAssertEqual(kexts.count, 2)
        XCTAssertEqual(kexts[0].bundleId, "com.nullmoth.NVRM")
        XCTAssertEqual(kexts[0].uuid, "26F11754-37FC-3188-80F2-C53D74DD9C09")

        let dirty = "Path /Users/alice/Downloads host 192.168.3.5 user alice"
        let clean = TelemetryParsers.sanitizeDiagnostics(dirty, username: "alice")
        XCTAssertFalse(clean.contains("alice"))
        XCTAssertFalse(clean.contains("192.168.3.5"))
        XCTAssertTrue(clean.contains("/Users/<user>/Downloads"))
        XCTAssertTrue(clean.contains("<local-ip>"))
    }

    func testGpuArchitectureDetection() {
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA GeForce RTX 4050 Laptop GPU"), .ada)
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA GeForce RTX 5060"), .blackwell)
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA GeForce RTX 3080"), .ampere)
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA GeForce RTX 2060"), .turing)
        XCTAssertTrue(GpuArchitecture.ada.supportsGDQ)
        XCTAssertTrue(GpuArchitecture.ampere.supportsGDQ)
        XCTAssertTrue(GpuArchitecture.blackwell.supportsGDQ)
        XCTAssertFalse(GpuArchitecture.turing.supportsGDQ)
    }

    func testAllUserBlockSettingsMatchInstallerKeptRegex() throws {
        for desc in DriverCatalog.all where desc.storage == .confUserBlock {
            let sampleValue: String
            switch desc.kind {
            case .toggle: sampleValue = "1"
            case let .choice(opts): sampleValue = opts[0].value
            case let .integer(minVal, maxVal, _, _): sampleValue = "\(min(max(minVal, 10), maxVal))"
            case .fpsMap: sampleValue = "Minecraft=144,*=0"
            case .cardMap: sampleValue = "Blender=1,*=0"
            case .csvList: sampleValue = "Stremio"
            }
            let normalized = try ConfigEngine.normalize(desc, rawValue: sampleValue)
            XCTAssertNotNil(normalized, "Expected normalized value for \(desc.id)")
            let line = "\(desc.key)=\(normalized!)"
            XCTAssertTrue(ConfigEngine.isKeptConfLine(line), "Key \(desc.key) would be dropped by installer KEPT regex")
        }
    }

    func testNewBoostDlssAndKernelOptionsValidate() throws {
        let boost = DriverCatalog.byId["gpu-boost"]!
        XCTAssertEqual(try ConfigEngine.normalize(boost, rawValue: "apps"), "apps")
        XCTAssertEqual(try ConfigEngine.normalize(boost, rawValue: "hold"), "hold")
        XCTAssertThrowsError(try ConfigEngine.normalize(boost, rawValue: "turbo"))

        let dlssPreset = DriverCatalog.byId["dlss-preset"]!
        XCTAssertEqual(try ConfigEngine.normalize(dlssPreset, rawValue: "11"), "11")
        XCTAssertThrowsError(try ConfigEngine.normalize(dlssPreset, rawValue: "99"))

        let hz = DriverCatalog.byId["startup-hz"]!
        XCTAssertEqual(try ConfigEngine.normalize(hz, rawValue: "165"), "165")
        XCTAssertThrowsError(try ConfigEngine.normalize(hz, rawValue: "10"))

        let rtd3 = DriverCatalog.byId["rtd3"]!
        XCTAssertEqual(try ConfigEngine.normalize(rtd3, rawValue: "on"), "1")

        // Dead v3.4 no-op options must not be exposed in the catalog
        XCTAssertNil(DriverCatalog.byId["vibrance"])
        XCTAssertNil(DriverCatalog.byId["dsr"])
        XCTAssertNil(DriverCatalog.byId["rotscale"])
        XCTAssertNil(DriverCatalog.byId["nvenc-hevc-444"])
    }

    func testUserBlockOverridesPreserveTopLevelDefaultsOnReset() throws {
        let baseConf = """
        NVMTL_VRAM_HEADROOM_MB=256
        NVMTL_NVENCVT=1
        NVMTL_WEBKIT_NVDEC=1
        """

        let planOverride = try ConfigEngine.buildPlan(
            desiredValues: [
                "vram-headroom": "512",
                "nvencvt": "0",
                "webkit-nvdec": "0"
            ],
            currentConfText: baseConf,
            currentBootArgs: ""
        )
        let overriddenConf = try XCTUnwrap(planOverride.newConfText)
        XCTAssertTrue(overriddenConf.contains(DriverCatalog.blockStart))
        XCTAssertTrue(overriddenConf.contains("NVMTL_VRAM_HEADROOM_MB=512"))
        XCTAssertTrue(overriddenConf.contains("NVMTL_NVENCVT=0"))
        XCTAssertTrue(overriddenConf.contains("NVMTL_WEBKIT_NVDEC=0"))

        let planReset = try ConfigEngine.buildPlan(
            desiredValues: [
                "vram-headroom": nil,
                "nvencvt": nil,
                "webkit-nvdec": nil
            ],
            currentConfText: overriddenConf,
            currentBootArgs: ""
        )
        let resetConf = try XCTUnwrap(planReset.newConfText)
        XCTAssertFalse(resetConf.contains(DriverCatalog.blockStart))
        XCTAssertTrue(resetConf.contains("NVMTL_VRAM_HEADROOM_MB=256"))
        XCTAssertTrue(resetConf.contains("NVMTL_NVENCVT=1"))
        XCTAssertTrue(resetConf.contains("NVMTL_WEBKIT_NVDEC=1"))
    }

    func testLiveColorLUTComputationAndSysctlAllowlist() {
        let neutral = LiveDisplayControl.computeLUTTables(tone: LiveColorTone())
        XCTAssertEqual(neutral.r.count, 256)
        XCTAssertEqual(Double(neutral.r.first!), 0.0, accuracy: 0.001)
        XCTAssertEqual(Double(neutral.r.last!), 1.0, accuracy: 0.001)
        XCTAssertEqual(Double(neutral.g[128]), Double(neutral.b[128]), accuracy: 0.001)

        let warm = LiveDisplayControl.computeLUTTables(tone: LiveColorTone(gamma: 1.15, contrast: 1.1, warmth: 0.2))
        XCTAssertGreaterThan(warm.r[200], warm.b[200])
        XCTAssertTrue(warm.r.allSatisfy { $0 >= 0 && $0 <= 1 })

        XCTAssertTrue(SystemAccess.allowedLiveSysctls.contains("debug.nvrm_tgp_enable"))
        XCTAssertTrue(SystemAccess.allowedLiveSysctls.contains("debug.nvrmfb_flip_interval"))
        XCTAssertFalse(SystemAccess.allowedLiveSysctls.contains("kern.boottime"))
    }

    func testParseDlssSnippetFiles() {
        let full = SystemAccess.parseDlssSnippetFiles([
            "libnvidia-ngx-dlssg.so.310.9.16",
            "libnvidia-ngx-dlssd.so.310.9.16",
            "libnvidia-ngx-dlss.so.310.9.16"
        ])
        XCTAssertEqual(full.version, "310.9.16")
        XCTAssertTrue(full.hasSR)
        XCTAssertTrue(full.hasRR)
        XCTAssertTrue(full.hasFG)

        let empty = SystemAccess.parseDlssSnippetFiles([])
        XCTAssertNil(empty.version)
        XCTAssertFalse(empty.hasSR)
        XCTAssertFalse(empty.hasRR)
        XCTAssertFalse(empty.hasFG)
    }

    func testProfileExportImportRoundTripAndValidation() throws {
        let input: [String: String?] = [
            "color-compression": "1",
            "local-map-sysmem": "apps",
            "dlss-preset": "11",
            "nvconv-tf32": "3",
            "ws-rt-gate": "5120"
        ]
        let data = try ConfigEngine.exportProfileJSON(values: input, gpuName: "RTX 4050")
        let restored = try ConfigEngine.importProfileJSON(data)
        XCTAssertEqual(restored["color-compression"] ?? nil, "1")
        XCTAssertEqual(restored["local-map-sysmem"] ?? nil, "apps")
        XCTAssertEqual(restored["dlss-preset"] ?? nil, "11")
        XCTAssertEqual(restored["nvconv-tf32"] ?? nil, "3")
        XCTAssertEqual(restored["ws-rt-gate"] ?? nil, "5120")

        let malicious = #"{"schemaVersion":1,"exportedAt":"now","gpuName":"x","settings":{"fps-limit":"evil;rm -rf /"}}"#.data(using: .utf8)!
        XCTAssertThrowsError(try ConfigEngine.importProfileJSON(malicious))
    }

    func testAppVersionParsingAndComparison() {
        let v120 = AppVersion(parsing: "v1.2.0")
        let v130 = AppVersion(parsing: "1.3.0")
        let v1100 = AppVersion(parsing: "v1.10.0-rc1")
        let v20 = AppVersion(parsing: "2.0")

        XCTAssertEqual(v120?.description, "1.2.0")
        XCTAssertEqual(v130?.description, "1.3.0")
        XCTAssertEqual(v1100?.description, "1.10.0")
        XCTAssertEqual(v20?.description, "2.0.0")

        XCTAssertLessThan(v120!, v130!)
        XCTAssertLessThan(v130!, v1100!)
        XCTAssertLessThan(v1100!, v20!)
        XCTAssertEqual(AppVersion(parsing: "v1.3.0"), AppVersion(parsing: "1.3"))
        XCTAssertNil(AppVersion(parsing: "not-a-version"))
        XCTAssertNil(AppVersion(parsing: "1.2.3.4"))
    }

    func testParseGitHubReleaseJSONPicksDmgOverZipAndRejectsUnsafeSchemes() throws {
        let json = #"""
        {
          "tag_name": "v1.3.0",
          "name": "NVControl v1.3.0",
          "body": "Adds Neo-Kyoto RTX benchmark and DMG installer.",
          "html_url": "https://github.com/xnpty/NVControl/releases/tag/v1.3.0",
          "published_at": "2026-12-10T12:00:00Z",
          "assets": [
            {
              "name": "NVControl-v1.3.0-macos-x86_64.zip",
              "browser_download_url": "https://github.com/xnpty/NVControl/releases/download/v1.3.0/NVControl-v1.3.0-macos-x86_64.zip"
            },
            {
              "name": "NVControl-v1.3.0-macos-x86_64.dmg",
              "browser_download_url": "https://github.com/xnpty/NVControl/releases/download/v1.3.0/NVControl-v1.3.0-macos-x86_64.dmg"
            }
          ]
        }
        """#.data(using: .utf8)!

        let info = try UpdateChecker.parseGitHubReleaseJSON(json)
        XCTAssertEqual(info.version, AppVersion(major: 1, minor: 3, patch: 0))
        XCTAssertEqual(info.dmgDownloadURL?.lastPathComponent, "NVControl-v1.3.0-macos-x86_64.dmg")
        XCTAssertEqual(info.zipDownloadURL?.lastPathComponent, "NVControl-v1.3.0-macos-x86_64.zip")
        XCTAssertEqual(info.preferredDownloadURL, info.dmgDownloadURL)

        let unsafeScheme = #"{"tag_name":"v1.4.0","html_url":"javascript:alert(1)","assets":[]}"#.data(using: .utf8)!
        XCTAssertThrowsError(try UpdateChecker.parseGitHubReleaseJSON(unsafeScheme))
    }

    func testPresetsAreMutuallyExclusiveOnAllArchitectures() {
        for arch in [GpuArchitecture.turing, .ampere, .ada, .blackwell] {
            let presets = DriverPresets.all(for: arch)
            XCTAssertEqual(presets.count, 4)
            for chosen in presets {
                var state: [String: String?] = [:]
                for (k, v) in chosen.values {
                    state[k] = v
                }
                let matched = presets.filter { candidate in
                    candidate.values.allSatisfy { (k, expected) in
                        (state[k] ?? nil) == expected
                    }
                }
                XCTAssertEqual(
                    matched.map(\.id),
                    [chosen.id],
                    "Architecture \(arch.rawValue) preset \(chosen.id) must match exclusively, got \(matched.map(\.id))"
                )
            }
        }
    }

    func testUpstreamV34ControlsAndPrezeroTelemetry() throws {
        XCTAssertTrue(SystemAccess.allowedLiveSysctls.contains("debug.nvrmfb_vram_prezero"))

        let surfin = try XCTUnwrap(DriverCatalog.byId["surfin-stage-batch"])
        XCTAssertEqual(surfin.key, "NVMTL_SURFIN_STAGE_BATCH")
        XCTAssertEqual(try ConfigEngine.normalize(surfin, rawValue: "1"), "1")

        let hwrtQuery = try XCTUnwrap(DriverCatalog.byId["nvk-hwrt-query"])
        XCTAssertEqual(hwrtQuery.key, "NVK_HWRT_QUERY")
        XCTAssertEqual(try ConfigEngine.normalize(hwrtQuery, rawValue: "1"), "1")

        let k = KernelTelemetry()
        var km = k
        km.vramPrezeroHits = 190
        km.vramPrezeroMisses = 10
        km.vramPrezeroPoolBytes = 52 * 1024 * 1024
        XCTAssertEqual(km.vramPrezeroHitRatePct, 95.0, accuracy: 0.01)
        XCTAssertEqual(km.vramPrezeroPoolMiB, 52.0, accuracy: 0.01)
    }

    func testMultiGpuArchitectureBar1AndTensorCoreDetection() {
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA T500"), .turing)
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA T550 Laptop GPU"), .turing)
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA T1200 Laptop GPU"), .turing)
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA GeForce GTX 1660 SUPER"), .turing)
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA RTX A500 Laptop GPU"), .ampere)
        XCTAssertEqual(GpuArchitecture.detect(from: "NVIDIA RTX PRO 6000 Blackwell"), .blackwell)

        XCTAssertFalse(GpuArchitecture.detectHasTensorCores(from: "NVIDIA GeForce GTX 1660 SUPER"))
        XCTAssertFalse(GpuArchitecture.detectHasTensorCores(from: "NVIDIA T1200 Laptop GPU"))
        XCTAssertTrue(GpuArchitecture.detectHasTensorCores(from: "NVIDIA GeForce RTX 2060 SUPER"))
        XCTAssertTrue(GpuArchitecture.detectHasTensorCores(from: "NVIDIA GeForce RTX 3080"))
        XCTAssertTrue(GpuArchitecture.detectHasTensorCores(from: "NVIDIA GeForce RTX 4050 Laptop GPU"))
        XCTAssertTrue(GpuArchitecture.detectHasTensorCores(from: "NVIDIA GeForce RTX 5060"))

        let fullBar = "bar0@0x10:0x80000000+0x1000000 bar1@0x14:0x7c00000000+0x200000000 bar2@0x1c:0x7e00000000+0x2000000 "
        XCTAssertEqual(SystemAccess.parseBar1SizeMB(fromNvrmBars: fullBar), 8192)
        let smallBar = "bar0@0x10:0x80000000+0x1000000 bar1@0x14:0x7c00000000+0x10000000 bar2@0x1c:0x7e00000000+0x2000000 "
        XCTAssertEqual(SystemAccess.parseBar1SizeMB(fromNvrmBars: smallBar), 256)

        var gpu = GpuHardwareInfo()
        gpu.recommendedVramMB = 8192
        gpu.bar1SizeMB = 256
        XCTAssertTrue(gpu.isSmallBar)
        gpu.bar1SizeMB = 8192
        XCTAssertFalse(gpu.isSmallBar)
    }

    func testBareBootArgFlagRoundTripForTuringAndSmallBar() throws {
        let base = "keepsyms=1 alcid=11 nvfb=1 nvaccel=1"
        let planOn = try ConfigEngine.buildPlan(
            desiredValues: ["nvrm-noflip": "1", "nvrm-nopm": "1", "nvrm-settle": "10000"],
            currentConfText: "",
            currentBootArgs: base
        )
        XCTAssertEqual(planOn.changes.count, 3)
        XCTAssertTrue(planOn.needsReboot)
        let newArgs = try XCTUnwrap(planOn.newBootArgs)
        XCTAssertTrue(newArgs.split(separator: " ").contains("-nvrmnoflip"))
        XCTAssertFalse(newArgs.contains("-nvrmnoflip="))
        XCTAssertTrue(newArgs.split(separator: " ").contains("-nvrmnopm"))
        XCTAssertFalse(newArgs.contains("-nvrmnopm="))
        XCTAssertEqual(ConfigEngine.bootArgGet(from: newArgs, key: "nvrmsettle"), "10000")

        let readBack = ConfigEngine.readAllValues(confText: "", bootArgs: newArgs)
        XCTAssertEqual(readBack["nvrm-noflip"], "1")
        XCTAssertEqual(readBack["nvrm-nopm"], "1")
        XCTAssertEqual(readBack["nvrm-settle"], "10000")

        // Turning off removes bare token cleanly
        let planOff = try ConfigEngine.buildPlan(
            desiredValues: ["nvrm-noflip": "0", "nvrm-nopm": nil],
            currentConfText: "",
            currentBootArgs: newArgs
        )
        let afterOff = try XCTUnwrap(planOff.newBootArgs)
        XCTAssertFalse(afterOff.contains("-nvrmnoflip"))
        XCTAssertFalse(afterOff.contains("-nvrmnopm"))
        XCTAssertTrue(afterOff.contains("nvrmsettle=10000"))

        // Setting "0" on an already-absent bare flag produces zero phantom changes
        let noopPlan = try ConfigEngine.buildPlan(
            desiredValues: ["nvrm-noflip": "0"],
            currentConfText: "",
            currentBootArgs: base
        )
        XCTAssertTrue(noopPlan.isEmpty)
    }

    func testSmallBarAndGtxPresetsAreSafeAndMutuallyExclusive() {
        for isSmallBar in [false, true] {
            for hasTC in [false, true] {
                for arch in [GpuArchitecture.turing, .ampere, .ada, .blackwell] {
                    let presets = DriverPresets.all(for: arch, isSmallBar: isSmallBar, hasTensorCores: hasTC)
                    XCTAssertEqual(presets.count, 4)
                    if isSmallBar {
                        XCTAssertEqual(presets[0].values["local-map-sysmem"] ?? nil, "1")
                        XCTAssertEqual(presets[0].values["vram-spill"] ?? nil, "1")
                    }
                    if !hasTC {
                        XCTAssertEqual(presets[0].values["nvconv-mma"] ?? nil, "0")
                    }
                    for chosen in presets {
                        var state: [String: String?] = [:]
                        for (k, v) in chosen.values { state[k] = v }
                        let matched = presets.filter { cand in
                            cand.values.allSatisfy { (k, expected) in (state[k] ?? nil) == expected }
                        }
                        XCTAssertEqual(matched.map(\.id), [chosen.id])
                    }
                }
            }
        }
    }

    func testMultiGpuNvconvPowerAndZinkAllowlist() throws {
        XCTAssertEqual(try ConfigEngine.normalize(DriverCatalog.byId["maxpower-mw"]!, rawValue: "250000"), "250000")
        XCTAssertThrowsError(try ConfigEngine.normalize(DriverCatalog.byId["maxpower-mw"]!, rawValue: "900000"))
        XCTAssertEqual(try ConfigEngine.normalize(DriverCatalog.byId["event-wait"]!, rawValue: "0"), "0")
        XCTAssertEqual(try ConfigEngine.normalize(DriverCatalog.byId["nvk-curves"]!, rawValue: "1"), "1")
        XCTAssertEqual(try ConfigEngine.normalize(DriverCatalog.byId["nvk-bar-vram"]!, rawValue: "0"), "0")
        XCTAssertEqual(try ConfigEngine.normalize(DriverCatalog.byId["nvconv-tf32"]!, rawValue: "3"), "3")
        XCTAssertThrowsError(try ConfigEngine.normalize(DriverCatalog.byId["nvconv-tf32"]!, rawValue: "9"))
        XCTAssertTrue(SystemAccess.allowedLiveSysctls.contains("debug.nvaccel_iop_flip"))
        XCTAssertEqual(try ConfigEngine.normalize(DriverCatalog.byId["angle-metal"]!, rawValue: "0"), "0")
        XCTAssertEqual(try ConfigEngine.normalize(DriverCatalog.byId["metal4"]!, rawValue: "0"), "0")
        XCTAssertTrue(SystemAccess.allowedZinkEnvKeys.contains("NVKZINK_ASYNC_PRESENT"))
        XCTAssertTrue(SystemAccess.allowedZinkEnvKeys.contains("NULLMOTH_PRESENT_MAILBOX"))
        XCTAssertTrue(SystemAccess.allowedZinkEnvKeys.contains("NVKZINK_SKIP_FLUSH_EVERY"))
        XCTAssertTrue(SystemAccess.allowedZinkEnvKeys.contains("NVKZINK_NO_ERROR"))
        XCTAssertTrue(SystemAccess.allowedZinkEnvKeys.contains("NVKZINK_OBS_COMPAT"))
        XCTAssertFalse(SystemAccess.allowedZinkEnvKeys.contains("DYLD_INSERT_LIBRARIES"))
        XCTAssertTrue(LiveZinkControls(skipFlushEvery: "1").hasAnyOverride)
    }

    func testIOKitTelemetryFallbackAndGpuDisplayNameFormatting() {
        let iokitDict: [String: Any] = [
            "Temperature(C)": NSNumber(value: 52),
            "Device Utilization %": NSNumber(value: 37),
            "GPU Memory Utilization %": NSNumber(value: 14),
            "GPU Video Engine Utilization %": NSNumber(value: 0),
            "GPU Video Decode Utilization %": NSNumber(value: 8)
        ]
        let iokitSnap = TelemetryParsers.parseIOKitPerformanceStatistics(iokitDict)
        XCTAssertTrue(iokitSnap.available)
        XCTAssertEqual(iokitSnap.source, .iokit)
        XCTAssertEqual(iokitSnap.temperatureC, 52.0)
        XCTAssertEqual(iokitSnap.gpuUtilPct, 37)
        XCTAssertEqual(iokitSnap.memoryUtilPct, 14)
        XCTAssertEqual(iokitSnap.nvencUtilPct, 0)
        XCTAssertEqual(iokitSnap.nvdecUtilPct, 8)

        // RUSD snapshot missing temp/util merges cleanly with IOKit fallback
        var partialRusd = SmiSnapshot()
        partialRusd.available = true
        partialRusd.source = .rusd
        partialRusd.powerW = 45.2
        partialRusd.graphicsClockMHz = 1860
        let merged = partialRusd.merged(withFallback: iokitSnap)
        XCTAssertEqual(merged.source, .rusd)
        XCTAssertEqual(merged.powerW, 45.2)
        XCTAssertEqual(merged.graphicsClockMHz, 1860)
        XCTAssertEqual(merged.temperatureC, 52.0)
        XCTAssertEqual(merged.gpuUtilPct, 37)

        // Out-of-range temperature (0 or 999) is ignored
        let bad = TelemetryParsers.parseIOKitPerformanceStatistics(["Temperature(C)": NSNumber(value: 0)])
        XCTAssertFalse(bad.available)
        XCTAssertNil(bad.temperatureC)

        // GPU Display Name Formatting strips (NVMTL over ...) wrapper and extracts NVK chip codename
        let fmt1 = GpuHardwareInfo.formatDisplayName("(NVMTL over NVIDIA GeForce RTX 2060 SUPER (NVK TU106-A))")
        XCTAssertEqual(fmt1.full, "NVIDIA GeForce RTX 2060 SUPER")
        XCTAssertEqual(fmt1.short, "RTX 2060 SUPER")
        XCTAssertEqual(fmt1.chip, "NVK TU106-A")

        let fmt2 = GpuHardwareInfo.formatDisplayName("NVIDIA GeForce RTX 4050 Laptop GPU (NVK AD107-B)")
        XCTAssertEqual(fmt2.full, "NVIDIA GeForce RTX 4050 Laptop GPU")
        XCTAssertEqual(fmt2.short, "RTX 4050 Laptop GPU")
        XCTAssertEqual(fmt2.chip, "NVK AD107-B")

        let fmt3 = GpuHardwareInfo.formatDisplayName("NVIDIA GeForce GTX 1660 Ti")
        XCTAssertEqual(fmt3.full, "NVIDIA GeForce GTX 1660 Ti")
        XCTAssertEqual(fmt3.short, "GTX 1660 Ti")
        XCTAssertNil(fmt3.chip)

        let fmt4 = GpuHardwareInfo.formatDisplayName("NVIDIA GeForce RTX 4050 Laptop GPU (NVMTL over NVIDIA GeForce RTX 4050 Laptop GPU (NVK AD107-B))")
        XCTAssertEqual(fmt4.full, "NVIDIA GeForce RTX 4050 Laptop GPU")
        XCTAssertEqual(fmt4.short, "RTX 4050 Laptop GPU")
        XCTAssertEqual(fmt4.chip, "NVK AD107-B")
    }

    func testParseLiveZinkEnvBatchOutput() {
        let output = """
        NVKZINK_ASYNC_PRESENT=0
        NULLMOTH_PRESENT_MAILBOX=
        NVKZINK_SKIP_FLUSH_EVERY=1
        NVKZINK_GLTHREAD=1
        NVKZINK_NO_ERROR=1
        NVKZINK_PRESENT=native
        NVKZINK_OBS_COMPAT=0
        UNKNOWN_KEY=ignored
        """
        let parsed = SystemAccess.parseLiveZinkEnvOutput(output)
        XCTAssertEqual(parsed.asyncPresent, "0")
        XCTAssertNil(parsed.presentMailbox)
        XCTAssertEqual(parsed.skipFlushEvery, "1")
        XCTAssertEqual(parsed.glthread, "1")
        XCTAssertEqual(parsed.noError, "1")
        XCTAssertEqual(parsed.presentMode, "native")
        XCTAssertEqual(parsed.obsCompat, "0")
        XCTAssertTrue(parsed.hasAnyOverride)

        XCTAssertFalse(SystemAccess.parseLiveZinkEnvOutput("NULLMOTH_PRESENT_MAILBOX=\n").hasAnyOverride)
    }

    func testNullMothGameModeSettingsAndStatusModel() throws {
        let gp = try XCTUnwrap(DriverCatalog.byId["game-priority"])
        let bg = try XCTUnwrap(DriverCatalog.byId["game-lower-bg"])
        XCTAssertEqual(gp.key, "NVMTL_GAME_GPU_PRIORITY")
        XCTAssertEqual(bg.key, "NVMTL_GAME_LOWER_BACKGROUND")
        XCTAssertEqual(try ConfigEngine.normalize(bg, rawValue: "0"), "0")
        XCTAssertEqual(try ConfigEngine.normalize(bg, rawValue: "1"), "1")

        let offPlan = try ConfigEngine.buildPlan(
            desiredValues: ["game-priority": "0", "game-lower-bg": "0"],
            currentConfText: "",
            currentBootArgs: ""
        )
        let offConf = try XCTUnwrap(offPlan.newConfText)
        XCTAssertEqual(ConfigEngine.confGetUserBlock(from: offConf, key: "NVMTL_GAME_GPU_PRIORITY"), "0")
        XCTAssertEqual(ConfigEngine.confGetUserBlock(from: offConf, key: "NVMTL_GAME_LOWER_BACKGROUND"), "0")

        let onPlan = try ConfigEngine.buildPlan(
            desiredValues: ["game-priority": nil, "game-lower-bg": nil],
            currentConfText: offConf,
            currentBootArgs: ""
        )
        let onConf = try XCTUnwrap(onPlan.newConfText)
        XCTAssertNil(ConfigEngine.confGetUserBlock(from: onConf, key: "NVMTL_GAME_GPU_PRIORITY"))
        XCTAssertNil(ConfigEngine.confGetUserBlock(from: onConf, key: "NVMTL_GAME_LOWER_BACKGROUND"))

        var status = NullMothGameModeStatus()
        XCTAssertFalse(status.isAnyServiceRunning)
        status.daemonLoaded = true
        XCTAssertTrue(status.isAnyServiceRunning)
        status.daemonLoaded = false
        status.indicatorLoaded = true
        XCTAssertTrue(status.isAnyServiceRunning)
    }

    func testS3SleepSettingPmsetParserAndStatus() throws {
        let s3Desc = try XCTUnwrap(DriverCatalog.byId["nvrm-s3-fix"])
        XCTAssertEqual(s3Desc.key, "nvrms3fix")
        XCTAssertEqual(s3Desc.storage, .bootArg)
        XCTAssertEqual(try ConfigEngine.normalize(s3Desc, rawValue: "1"), "1")

        let enablePlan = try ConfigEngine.buildPlan(
            desiredValues: ["nvrm-s3-fix": "1"],
            currentConfText: "",
            currentBootArgs: "-v keepsyms=1"
        )
        let enabledArgs = try XCTUnwrap(enablePlan.newBootArgs)
        XCTAssertTrue(enabledArgs.contains("nvrms3fix=1"))

        let disablePlan = try ConfigEngine.buildPlan(
            desiredValues: ["nvrm-s3-fix": nil],
            currentConfText: "",
            currentBootArgs: "-v nvrms3fix=1 keepsyms=1"
        )
        let disabledArgs = try XCTUnwrap(disablePlan.newBootArgs)
        XCTAssertFalse(disabledArgs.contains("nvrms3fix=1"))
        XCTAssertTrue(disabledArgs.contains("keepsyms=1"))

        let samplePmset = """
        System-wide power settings:
        Currently in use:
         standby              0
         Sleep On Power Wake 1
         hibernatemode        0
         powernap             0
         autopoweroff         0
         proximitywake        0
        """
        let parsed = SystemAccess.parsePmsetOutput(samplePmset)
        XCTAssertEqual(parsed["hibernatemode"], 0)
        XCTAssertEqual(parsed["standby"], 0)
        XCTAssertEqual(parsed["autopoweroff"], 0)
        XCTAssertEqual(parsed["powernap"], 0)
        XCTAssertEqual(parsed["proximitywake"], 0)

        let muxStatus = S3SleepStatus(
            hibernatemode: parsed["hibernatemode"],
            standby: parsed["standby"],
            autopoweroff: parsed["autopoweroff"],
            powernap: parsed["powernap"],
            gpuAcpiPath: "IOACPIPlane:/_SB/PC00/PEG1@10000/PEGP@0",
            hasAcpiEdpMux: true,
            hasActiveIGpu: true,
            s3FixBootArgActive: true
        )
        XCTAssertTrue(muxStatus.isPmsetS3Optimized)
        XCTAssertTrue(muxStatus.anyS3FixBootArgActive)
        XCTAssertEqual(muxStatus.profileKind, .laptopMux)

        let dgpuOnly = S3SleepStatus(
            hibernatemode: 3,
            standby: 1,
            gpuAcpiPath: "IOACPIPlane:/_SB/PCI0/GPP0@10000/PEGP@0",
            hasAcpiEdpMux: false,
            hasActiveIGpu: false,
            legacyLoqS3BootArgActive: true
        )
        XCTAssertFalse(dgpuOnly.isPmsetS3Optimized)
        XCTAssertTrue(dgpuOnly.anyS3FixBootArgActive)
        XCTAssertEqual(dgpuOnly.profileKind, .laptopDgpuOnly)

        let desktop = S3SleepStatus(
            gpuAcpiPath: "IOACPIPlane:/_SB/PC00/PEG0@10000/PEGP@0",
            hasAcpiEdpMux: false,
            hasActiveIGpu: true
        )
        XCTAssertEqual(desktop.profileKind, .desktopExternal)
        XCTAssertEqual(S3SleepStatus().profileKind, .unknown)

        let tmpDir = FileManager.default.temporaryDirectory
        let patchedURL = tmpDir.appendingPathComponent("nvrm-patched-\(UUID().uuidString)")
        let legacyURL = tmpDir.appendingPathComponent("nvrm-legacy-\(UUID().uuidString)")
        let stockURL = tmpDir.appendingPathComponent("nvrm-stock-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: patchedURL)
            try? FileManager.default.removeItem(at: legacyURL)
            try? FileManager.default.removeItem(at: stockURL)
        }
        try Data("header\0nvrms3fix=1\0footer".utf8).write(to: patchedURL)
        try Data("header\0nvrmloqs3=1\0footer".utf8).write(to: legacyURL)
        try Data("header\0MXDS\0footer".utf8).write(to: stockURL)
        XCTAssertTrue(SystemAccess.detectNvrmS3PatchBinary(at: patchedURL.path))
        XCTAssertTrue(SystemAccess.detectNvrmS3PatchBinary(at: legacyURL.path))
        XCTAssertFalse(SystemAccess.detectNvrmS3PatchBinary(at: stockURL.path))
    }

    func testS3KextReleaseSelectionAndSha256SumsParsing() throws {
        let json = """
        [
          {
            "tag_name": "v0.5.0-v3.4",
            "draft": true,
            "prerelease": false,
            "assets": [
              {"name": "S3-eDP-Wake-Fix-0.5.0-v3.4.zip", "browser_download_url": "https://github.com/xnpty/S3-eDP-Wake-Fix/releases/download/v0.5.0-v3.4/S3-eDP-Wake-Fix-0.5.0-v3.4.zip"}
            ]
          },
          {
            "tag_name": "v0.4.0-v3.4",
            "draft": false,
            "prerelease": false,
            "assets": [
              {"name": "S3-eDP-Wake-Fix-0.4.0-v3.4.zip", "browser_download_url": "https://github.com/xnpty/S3-eDP-Wake-Fix/releases/download/v0.4.0-v3.4/S3-eDP-Wake-Fix-0.4.0-v3.4.zip"},
              {"name": "S3-eDP-Wake-Fix-0.4.0-v3.4.SHA256SUMS", "browser_download_url": "https://github.com/xnpty/S3-eDP-Wake-Fix/releases/download/v0.4.0-v3.4/S3-eDP-Wake-Fix-0.4.0-v3.4.SHA256SUMS"}
            ]
          },
          {
            "tag_name": "v0.3.0-v3.0.5",
            "draft": false,
            "prerelease": false,
            "assets": [
              {"name": "S3-eDP-Wake-Fix-0.3.0-v3.0.5.zip", "browser_download_url": "https://github.com/xnpty/S3-eDP-Wake-Fix/releases/download/v0.3.0-v3.0.5/S3-eDP-Wake-Fix-0.3.0-v3.0.5.zip"},
              {"name": "SHA256SUMS", "browser_download_url": "https://github.com/xnpty/S3-eDP-Wake-Fix/releases/download/v0.3.0-v3.0.5/SHA256SUMS"}
            ]
          },
          {
            "tag_name": "v0.9.0-v3.9",
            "draft": false,
            "prerelease": false,
            "assets": [
              {"name": "S3-eDP-Wake-Fix-0.9.0-v3.9.zip", "browser_download_url": "http://evil.example.com/kit.zip"}
            ]
          }
        ]
        """
        let data = Data(json.utf8)

        let v34 = try S3KextInstaller.selectReleaseAsset(releasesData: data, driverVersion: "3.4")
        XCTAssertEqual(v34.tagName, "v0.4.0-v3.4")
        XCTAssertEqual(v34.zipName, "S3-eDP-Wake-Fix-0.4.0-v3.4.zip")
        XCTAssertNotNil(v34.sha256SumsURL)

        let v305 = try S3KextInstaller.selectReleaseAsset(releasesData: data, driverVersion: "v3.0.5")
        XCTAssertEqual(v305.tagName, "v0.3.0-v3.0.5")
        XCTAssertNotNil(v305.sha256SumsURL)

        XCTAssertThrowsError(try S3KextInstaller.selectReleaseAsset(releasesData: data, driverVersion: "3.9")) { err in
            XCTAssertEqual(err as? S3KextInstallError, .unsupportedDriverVersion("3.9"))
        }
        XCTAssertThrowsError(try S3KextInstaller.selectReleaseAsset(releasesData: data, driverVersion: "3.40"))

        let sampleFile = FileManager.default.temporaryDirectory.appendingPathComponent("s3-sha-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: sampleFile) }
        try Data("nvcontrol-s3-test-payload".utf8).write(to: sampleFile)
        let actualSha = try S3KextInstaller.computeSHA256(fileURL: sampleFile)
        let sums = "\(actualSha)  S3-eDP-Wake-Fix-0.4.0-v3.4.zip\n"
        XCTAssertEqual(S3KextInstaller.parseSha256Sums(sums, filename: "S3-eDP-Wake-Fix-0.4.0-v3.4.zip"), actualSha)
        XCTAssertNil(S3KextInstaller.parseSha256Sums(sums, filename: "other.zip"))

        let status = S3SleepStatus(installedNvrmVersion: "3.0.4", installedNvrmFbVersion: "3.0.5")
        XCTAssertEqual(status.driverReleaseKey, "3.0.5")
    }

    func testZinkDriverDefaultsFollowTuringAutoAndEnvLines() throws {
        let turingNew = ZinkDriverDefaults(gpuGeneration: "Turing", driverHasTuringAuto: true)
        XCTAssertTrue(turingNew.turingAutoActive)
        XCTAssertEqual(turingNew.effectiveAsyncPresent(nil), "0")
        XCTAssertEqual(turingNew.effectiveSkipFlushEvery(nil), "1")
        XCTAssertEqual(turingNew.effectiveAsyncPresent("1"), "1")
        XCTAssertEqual(turingNew.effectiveSkipFlushEvery("16"), "16")

        let turingOld = ZinkDriverDefaults(gpuGeneration: "Turing", driverHasTuringAuto: false)
        XCTAssertFalse(turingOld.turingAutoActive)
        XCTAssertEqual(turingOld.effectiveAsyncPresent(nil), "1")
        XCTAssertEqual(turingOld.effectiveSkipFlushEvery(nil), "16")

        let ada = ZinkDriverDefaults(gpuGeneration: "Ada", driverHasTuringAuto: true)
        XCTAssertFalse(ada.turingAutoActive)
        XCTAssertEqual(ada.effectiveAsyncPresent(nil), "1")
        XCTAssertEqual(ada.effectiveSkipFlushEvery(nil), "16")

        let tmp = FileManager.default.temporaryDirectory
        let newLib = tmp.appendingPathComponent("cgl-new-\(UUID().uuidString)")
        let oldLib = tmp.appendingPathComponent("cgl-old-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: newLib)
            try? FileManager.default.removeItem(at: oldLib)
        }
        try Data("x\0nvrm-gpu-profile\0generation".utf8).write(to: newLib)
        try Data("x\0NULLMOTH_PRESENT_MAILBOX\0".utf8).write(to: oldLib)
        XCTAssertTrue(SystemAccess.detectCglTuringAuto(at: newLib.path))
        XCTAssertFalse(SystemAccess.detectCglTuringAuto(at: oldLib.path))

        let z = LiveZinkControls(asyncPresent: "0", skipFlushEvery: "1", glthread: "1")
        XCTAssertEqual(z.envLines, ["NVKZINK_ASYNC_PRESENT=0", "NVKZINK_SKIP_FLUSH_EVERY=1", "NVKZINK_GLTHREAD=1"])
        XCTAssertTrue(LiveZinkControls().envLines.isEmpty)
    }

    func testAllBootArgTogglesAddWhenOnAndRemoveCleanlyWhenOff() throws {
        let base = "keepsyms=1 alcid=11 -lilubetaall nvfb=1 nvaccel=1"
        let bootArgToggles = DriverCatalog.all.filter { desc in
            guard case .toggle = desc.kind else { return false }
            return desc.storage == .bootArg || desc.storage == .bootArgFlag
        }
        XCTAssertGreaterThanOrEqual(bootArgToggles.count, 13)

        var enableAll: [String: String?] = [:]
        var disableAllZero: [String: String?] = [:]
        var disableAllNil: [String: String?] = [:]
        for desc in bootArgToggles {
            enableAll.updateValue("1", forKey: desc.id)
            disableAllZero.updateValue("0", forKey: desc.id)
            disableAllNil.updateValue(nil, forKey: desc.id)
        }

        let onPlan = try ConfigEngine.buildPlan(desiredValues: enableAll, currentConfText: "", currentBootArgs: base)
        let onArgs = try XCTUnwrap(onPlan.newBootArgs)
        for desc in bootArgToggles {
            if desc.storage == .bootArgFlag {
                XCTAssertEqual(ConfigEngine.bootArgFlagGet(from: onArgs, key: desc.key), "1", desc.id)
            } else {
                XCTAssertEqual(ConfigEngine.bootArgGet(from: onArgs, key: desc.key), "1", desc.id)
            }
        }

        // Turning off via "0" or nil must completely remove every opt-in boot-arg (no leftover key=0).
        for offMap in [disableAllZero, disableAllNil] {
            let offPlan = try ConfigEngine.buildPlan(desiredValues: offMap, currentConfText: "", currentBootArgs: onArgs)
            let offArgs = try XCTUnwrap(offPlan.newBootArgs)
            XCTAssertEqual(offArgs, base)
        }

        // Legacy nvrmloqs3=1 must read as ON and be cleanly removed when toggled OFF.
        let legacyLine = "\(base) nvrmloqs3=1"
        let legacyVals = ConfigEngine.readAllValues(confText: "", bootArgs: legacyLine)
        XCTAssertEqual(legacyVals["nvrm-s3-fix"], "1")
        let legacyOffPlan = try ConfigEngine.buildPlan(desiredValues: ["nvrm-s3-fix": nil], currentConfText: "", currentBootArgs: legacyLine)
        XCTAssertEqual(legacyOffPlan.newBootArgs, base)
    }

    func testMacOSUISmoothnessStatusComputation() {
        let stock = MacOSUISmoothnessStatus()
        XCTAssertEqual(stock.appliedCount, 0)
        XCTAssertFalse(stock.hasAnyApplied)
        XCTAssertFalse(stock.isFullyOptimized)

        let partial = MacOSUISmoothnessStatus(
            dockAutohideDelay: 0,
            finderDisableAnimations: true,
            automaticWindowAnimations: false
        )
        XCTAssertEqual(partial.appliedCount, 3)
        XCTAssertTrue(partial.hasAnyApplied)
        XCTAssertFalse(partial.isFullyOptimized)

        // Include float32-rounded values matching `defaults write -float`.
        let full = MacOSUISmoothnessStatus(
            dockAutohideDelay: 0.0,
            dockAutohideTimeModifier: Double(Float(0.15)),
            dockExposeDuration: Double(Float(0.12)),
            springboardShowDuration: Double(Float(0.1)),
            springboardHideDuration: Double(Float(0.1)),
            finderDisableAnimations: true,
            automaticWindowAnimations: false,
            windowResizeTime: Double(Float(0.001)),
            qlPanelAnimationDuration: 0.0
        )
        XCTAssertEqual(full.appliedCount, 9)
        XCTAssertTrue(full.hasAnyApplied)
        XCTAssertTrue(full.isFullyOptimized)
    }
}
