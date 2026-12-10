<p align="center">
  <img src="assets/app_icon.png" alt="NVControl App Icon" width="128" height="128" />
</p>

<h1 align="center">NVControl</h1>

<p align="center">
  <strong>Native macOS Control Panel, Menu Bar GPU Monitor &amp; 3DMark-Class RTX (DLSS 4 + Metal BVH Ray Tracing) Benchmark</strong><br/>
  for NVIDIA GPUs running on <a href="https://github.com/HighDelay/nvidia-macos-driver-nvk">nvidia-macos-driver-nvk</a>
</p>

<p align="center">
  <a href="https://github.com/xnpty/NVControl/releases/latest"><img src="https://img.shields.io/github/v/release/xnpty/NVControl?color=76B900&style=flat-square" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-15.0%2B%20x86__64-1A1D21?style=flat-square" alt="macOS 15+" />
  <img src="https://img.shields.io/badge/Swift-6.0%20%C2%B7%20SwiftUI%20%2B%20Metal-1A1D21?style=flat-square" alt="Swift 6 + Metal" />
  <img src="https://img.shields.io/badge/UI-Ti%E1%BA%BFng%20Vi%E1%BB%87t%20%7C%20English-1A1D21?style=flat-square" alt="Vietnamese & English" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-1A1D21?style=flat-square" alt="MIT License" /></a>
</p>

---

Built with pure **Swift 6 + SwiftUI + AppKit + Metal + MetalFX** (no Electron, ~1.4 MB native app bundle, `0.0%` idle CPU, macOS 15.0+, full **Vietnamese & English** live UI switcher, **Auto-Check Updates**, and **drag-and-drop `.dmg` installer**).

## Key Features

### Live Telemetry & Menu Bar Monitor
- Automatic hardware discovery via Metal (`MTLCopyAllDevices`) + `nvmtl-smi` across any NVIDIA Turing / Ampere / Ada / Hopper / Blackwell GPU (desktop, laptop TGP, Quadro/Workstation, and Multi-GPU).
- **Dual-Layer Out-of-the-Box Telemetry:** Ships with a **bundled portable `nvmtl-smi` helper** (`Contents/Helpers/nvmtl-smi`) for full RUSD sensors (**GPU Temperature, Power Draw / TGP Limit, GPU / Memory / NVENC / NVDEC %, Graphics / Memory / Video / SM Clocks, P-State, Fan RPM, Throttle Reasons**) **plus** an always-on **native IOKit `NVAccel` (`PerformanceStatistics`) fallback** so Temperature & GPU Core/Memory/Video Load work automatically on every machine even without external tools.
- Zero-overhead native `sysctl` monitoring for **NVRM Wired RAM** (`debug.nvrm_sys_wired_pages` / peak / cap / refused), **NVRMFB Mapped VRAM & VRAM Pre-Zero Pool** (`v3.4+` hit rate & pool size), compositor display flip latency, Surface GPU timeouts, Notebook TGP Boost state, and macOS Swap. Works cleanly even on upstream installs without `nvmtl-smi`.
- Adaptive background polling (`0.0%` idle CPU) with **On Demand (`Chỉ khi mở`)** zero-overhead gaming mode & window occlusion detection (pauses `nvmtl-smi` and `sysctl` completely when hidden or covered by fullscreen games), 4 Menu Bar readout modes, **Launch at Login** (`SMAppService`), and built-in **GitHub Release Auto-Check Updates**.

### Built-in **Port Horizon RTX** Benchmark Suite (3DMark Port Royal–Class · DLSS 4 + Metal BVH Ray Tracing)
- One-click **Test DLSS 4** and **Test Ray Tracing** buttons right inside NVControl (runs in an isolated `--demo-only` child process so closing the benchmark window returns 100% of NGX DLSS + BVH + PBR textures + VRAM + GPU threads back to macOS immediately).
- **Port Horizon RTX *(New in v1.4.0)*:** Sci-fi starship reactor hall inspired by **3DMark Port Royal**, built on **212,000+ real artist-sculpted Metal BVH triangles** with **Cook-Torrance GGX PBR BRDF**, dual-layer clearcoat, translucent deep-space viewport glass, roughness-guided glossy RT reflections, and **2-ray Soft Area Shadows + RTAO contact shadows**:
  - Real **53k-triangle Space Ship Hallway** (mirror-gloss dark floor deck, machined steel vents, ceramic-white sci-fi ribs, glowing cyan conduits, deep-space nebula viewport windows) + **52k-triangle 4-part counter-rotating Primary Ion Drive plasma reactor** (animated live via Metal TLAS refit) + **15k-triangle Khronos DamagedHelmet with real 1024×1024 Albedo/MetallicRoughness/Emissive PBR textures** + **91k-triangle liquid mirror-chrome Stanford Dragon**.
  - **4 Choreographed Cinema Camera Cuts** (20s Graphics Benchmark) with automatic DLSS history reset on cuts + **3-pass separable quarter-res HDR Bloom** & anamorphic flare.
  - **3DMark-Style Pro Result Dashboard & 20-Loop Stress Test:** Synchronized real-time monitoring graphs (**FPS, GPU Temperature °C, Graphics Clock MHz, Power Draw W**), Graphics Score, 1% Low / 0.1% Low, Peak MRays/s, **DLSS vs Native Speedup Ratio**, **20-Loop Thermal Stability Verdict (`PASSED ≥ 97.0%`)**, and `.json` result export.

### Instant No-Reboot Controls
- **Live Display Resolution, HiDPI & Refresh Rate Switcher** (CoreGraphics `CGConfigureDisplayWithDisplayMode` — zero reboot).
- **Live Hardware ColorSync LUT Sliders** (Gamma, Contrast, Color Warmth + instant Reset — zero reboot, zero admin password).
- **Live Writable Kernel Sysctl Toggles** (`debug.nvrm_tgp_enable`, `debug.nvaccel_iop_flip` instant copy-path fallback, `debug.nvrmfb_flip_interval`, `debug.nvaccel_iop_async`, `debug.nvaccel_surface_gpu_on`, and `debug.nvrmfb_vram_prezero` on `v3.4+`).
- **Live OpenGL / Zink Anti-Flicker Controls + 1-Click Turing Fix** (`NVKZINK_SKIP_FLUSH_EVERY=1`, `NVKZINK_ASYNC_PRESENT`, `NULLMOTH_PRESENT_MAILBOX`, `NVKZINK_GLTHREAD`, `NVKZINK_NO_ERROR`, `NVKZINK_PRESENT`, `NVKZINK_OBS_COMPAT` via `launchctl setenv` — zero reboot, zero password).
- **Automatic Small-BAR (256 MB) & GTX 16xx Detection** via `NVRM` IORegistry (`nvrm-bars`), auto-adapting Quick Presets safely across **Turing (GTX 16 / RTX 20 / T-series), Ampere (RTX 30 / RTX A), Ada (RTX 40), and Blackwell (RTX 50 / RTX PRO)**.

### Full Driver Tuning (~60 Verified Options · Multi-GPU Community Ready)
- **Display & Color (`boot-args`):** HDR10, 10-bit 30-bit Scanout, VRR / G-Sync Compatible, Output BPC, Pixel Format, Dynamic Range, interactive Digital Vibrance (`0–200%`), HiDPI, DSR, Rotated Scaling, Surround, eDP Backlight, Startup Hz.
- **3D, Metal, Vulkan, Power & DLSS/RT (`nvrm610.conf` user block):** DCC Color Compression, BAR1 VRAM placement (`NVK_LOCAL_MAP_SYSMEM`, `NVK_BAR_VRAM`), Shared VRAM + Budget, Hazard Tracking & Dynamic Rendering, Compute Overlap, GENERAL Image Layout, Hardware GDQ (`Ampere` / `Ada` / `Blackwell`), Staged IOSurface Upload Batch (`NVMTL_SURFIN_STAGE_BATCH`, `v3.4+`), NVK Hardware RT Query (`NVK_HWRT_QUERY`, `v3.4+`), Hardware RT Curves (`NVK_CURVES`), Background Shader Pre-Translation, Pipeline Threads, Private/Image Pools, Low-Latency Queue Depth, Shader Cache Cap + **Clear Cache**, GPU Boost Policy (`NVRM_610_BOOST`), Desktop Power Limit (`NVRM_610_MAXPOWER_MW`), Event-Driven Sync Wait (`NVRM_EVENT_WAIT`), VRAM Headroom & Spill, ZCULL, Depth Compression, Async Copy Engine, Game GPU Priority, **DLSS SR / Preset E–K / Ray Reconstruction / Frame Gen**, HWRT, and RT Working-Set Floor (`NVMTL_WS_RT_GATE_MB`).
- **AI / CoreML Tensor-Core (`NVConv`, PR #56):** `NVMTL_NVCONV`, `NVMTL_NVCONV_TC64`, `NVMTL_NVCONV_MMA` (toggle off on GTX 16xx for pure `float4` FP32), and opt-in `NVMTL_NVCONV_TF32` (`0–3`).
- **Per-App Programs & Video:** Visual per-app **FPS Cap** editor (`NVMTL_FPS_LIMIT`) with macOS `.app` picker, Sandboxed NVDEC allowlist, VideoToolbox NVENC + HEVC 4:4:4 10-bit, WebKit NVDEC, and Multi-GPU app routing (`NVMTL_CARD`).
- **Kernel, Turing / Small-BAR & Power (`boot-args`):** Safe Copy-Path Scanout (`-nvrmnoflip`), Turing Firmware Settle Delay (`nvrmsettle`), Disable NVRM Sleep Hooks (`-nvrmnopm`), `nvrmsyscap` Wired RAM Cap, Notebook Dynamic TGP (`nvrmtgp`), Runtime D3 (`nvrtd3`), ACPI Backlight (`nvrmacpibl`), PCIe ASPM L1 (`nvrmaspm`), and Experimental Multi-GPU (`nvmultigpu`).

### Safety, Profiles & Diagnostics
- Writes strictly inside `# --- my settings, kept on update ---` in `/Library/GPUBundles/nvmtl/nvrm610.conf` and preserves all unrelated OpenCore `boot-args`.
- Automatic timestamped backup before every write, **Rollback** manager, **Export / Import `.json` Tuning Profiles** (full schema validation), one-click **Sanitized Bug Report** export (strips usernames and private IPs), built-in **Auto-Check Update**, and drag-and-drop `.dmg` installer.

## Quick Install (Prebuilt Release)

1. **Drag-and-drop `.dmg` (Recommended):** Download `NVControl-v1.6.0-macos-x86_64.dmg` from [GitHub Releases](https://github.com/xnpty/NVControl/releases/latest), open it, and drag **NVControl** into **Applications**.
2. **Terminal one-liner:**

```bash
curl -fL "https://github.com/xnpty/NVControl/releases/latest/download/NVControl-v1.6.0-macos-x86_64.zip" -o /tmp/NVControl.zip \
  && rm -rf /Applications/NVControl.app \
  && ditto -xk /tmp/NVControl.zip /Applications/ \
  && rm -f /tmp/NVControl.zip \
  && open /Applications/NVControl.app
```

## Build from Source

```bash
# Run unit tests (23 XCTest cases)
swift test

# Build & sign NVControl.app bundle into dist/NVControl.app
bash scripts/build_app.sh

# Package drag-and-drop .dmg and companion .zip into dist/
bash scripts/build_dmg.sh

# Launch
open dist/NVControl.app
```

## Supported GPUs

Turing (RTX 20 / GTX 16), Ampere (RTX 30), Ada Lovelace (RTX 40), Hopper, and Blackwell (RTX 50) — including Small-BAR, Laptop TGP, and Multi-GPU setups.

## 3D Model Credits

See [CREDITS.md](CREDITS.md) for full CC BY 4.0 / open-source 3D asset attributions (Space Ship Hallway, Primary Ion Drive, Khronos DamagedHelmet, Stanford Dragon).

## License

MIT
