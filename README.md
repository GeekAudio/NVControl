<p align="center">
  <img src="assets/app_icon.png" alt="NVControl App Icon" width="128" height="128" />
</p>

<h1 align="center">NVControl</h1>

<p align="center">
  <strong>Native macOS Control Panel, Menu Bar GPU Monitor &amp; Dual-Scene RTX (DLSS 4 + Metal BVH Ray Tracing) Benchmark</strong><br/>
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
- Real-time **GPU Temperature, Power Draw / TGP Limit, GPU / Memory / NVENC / NVDEC %, Graphics / Memory / Video / SM Clocks, P-State, Fan RPM, and decoded Throttle Reasons** via `nvmtl-smi`.
- Zero-overhead native `sysctl` monitoring for **NVRM Wired RAM** (`debug.nvrm_sys_wired_pages` / peak / cap / refused), **NVRMFB Mapped VRAM**, compositor display flip latency, Surface GPU timeouts, Notebook TGP Boost state, and macOS Swap.
- Adaptive background polling (`0.0%` idle CPU; pauses completely when hidden in *Icon Only* mode), 4 Menu Bar readout modes, **Launch at Login** (`SMAppService`), and built-in **GitHub Release Auto-Check Updates**.

### Built-in Live RTX Benchmarks (DLSS 4 & Metal BVH Ray Tracing)
- One-click **Test DLSS 4** and **Test Ray Tracing** buttons right inside NVControl (runs in an isolated `--demo-only` child process so closing the demo window returns 100% of NGX DLSS + BVH + VRAM + threads back to macOS immediately), with an instant **Scene Switcher**:
  - **Neo-Kyoto Rain RTX *(Upgraded in v1.3.1)*:** Photorealistic wet-night Cyberpunk boulevard powered by real Metal BVH Acceleration Structures (`740,000+` instanced triangles) — featuring a real **242k-triangle Ferrari 458 Italia** hero supercar + **3 live-traffic 165k-triangle Khronos Concept Hypercars** with clearcoat metallic paint, chrome alloy rims, crimson/yellow brake calipers, tinted glass, LED headlights & circular taillights, mirror-wet asphalt puddles with delicate multi-octave ripples, backlit fine night drizzle strictly within volumetric streetlamp & headlight beams, 14 multi-story skyscrapers with parallax-lit windows, 16 glowing neon signs, overhead skybridge with animated holographic billboard & gliding 3-car cyber-monorail, and **3-pass separable quarter-res HDR Bloom**.
  - **Port Atrium RTX:** Veined Nero Marquina marble sanctuary (`94,000+` BVH tris) centered on a real **91k-triangle liquid-chrome Stanford Dragon**, 6 fluted columns, brushed-gold/titanium astrolabe rings, and **2 Snell-refractive optical crystal glass orbs**.
- Live **Split-Screen (`DLSS 4 | Raw 360p`)**, **RT + DLSS 4 (`640×360 → 1440×810`)**, **Native `1440×810` RT**, and **Raw `360p`** modes, toggleable RT reflections & shadows, interactive orbit camera, frame-time sparkline HUD, and deterministic **15-second Benchmark Score Card** (Score, Avg FPS, 1% Low, Peak MRays/s).

### Instant No-Reboot Controls
- **Live Display Resolution, HiDPI & Refresh Rate Switcher** (CoreGraphics `CGConfigureDisplayWithDisplayMode` — zero reboot).
- **Live Hardware ColorSync LUT Sliders** (Gamma, Contrast, Color Warmth + instant Reset — zero reboot, zero admin password).
- **Live Writable Kernel Sysctl Toggles** (`debug.nvrm_tgp_enable`, `debug.nvrmfb_flip_interval`, `debug.nvaccel_iop_async`, `debug.nvaccel_surface_gpu_on`).

### Full Driver Tuning (~47 Verified Options)
- **Display & Color (`boot-args`):** HDR10, 10-bit 30-bit Scanout, VRR / G-Sync Compatible, Output BPC, Pixel Format, Dynamic Range, interactive Digital Vibrance (`0–200%`), HiDPI, DSR, Rotated Scaling, Surround, eDP Backlight, Startup Hz.
- **3D, Metal, Vulkan & DLSS/RT (`nvrm610.conf` user block):** DCC Color Compression, BAR1 VRAM placement (`NVK_LOCAL_MAP_SYSMEM`), Shared VRAM + Budget, Hazard Tracking & Dynamic Rendering, Compute Overlap, GENERAL Image Layout, Hardware GDQ (`Ampere` / `Ada` / `Blackwell`), Background Shader Pre-Translation, Pipeline Threads, Private/Image Pools, Low-Latency Queue Depth, Shader Cache Cap + **Clear Cache**, GPU Boost Policy (`NVRM_610_BOOST`), VRAM Headroom & Spill, ZCULL, Depth Compression, Async Copy Engine, Game GPU Priority, **DLSS SR / Preset E–K / Ray Reconstruction / Frame Gen**, HWRT, and RT Working-Set Floor (`NVMTL_WS_RT_GATE_MB`).
- **Per-App Programs & Video:** Visual per-app **FPS Cap** editor (`NVMTL_FPS_LIMIT`) with macOS `.app` picker, Sandboxed NVDEC allowlist, VideoToolbox NVENC + HEVC 4:4:4 10-bit, WebKit NVDEC, and Multi-GPU app routing (`NVMTL_CARD`).
- **Kernel & Laptop Power (`boot-args`):** `nvrmsyscap` Wired RAM Cap, Notebook Dynamic TGP (`nvrmtgp`), Runtime D3 (`nvrtd3`), ACPI Backlight (`nvrmacpibl`), PCIe ASPM L1 (`nvrmaspm`), and Experimental Multi-GPU (`nvmultigpu`).

### Safety, Profiles & Diagnostics
- Writes strictly inside `# --- my settings, kept on update ---` in `/Library/GPUBundles/nvmtl/nvrm610.conf` and preserves all unrelated OpenCore `boot-args`.
- Automatic timestamped backup before every write, **Rollback** manager, **Export / Import `.json` Tuning Profiles** (full schema validation), one-click **Sanitized Bug Report** export (strips usernames and private IPs), built-in **Auto-Check Update**, and drag-and-drop `.dmg` installer.

## Quick Install (Prebuilt Release)

1. **Drag-and-drop `.dmg` (Recommended):** Download `NVControl-v1.3.1-macos-x86_64.dmg` from [GitHub Releases](https://github.com/xnpty/NVControl/releases/latest), open it, and drag **NVControl** into **Applications**.
2. **Terminal one-liner:**

```bash
curl -fL "https://github.com/xnpty/NVControl/releases/latest/download/NVControl-v1.3.1-macos-x86_64.zip" -o /tmp/NVControl.zip \
  && rm -rf /Applications/NVControl.app \
  && ditto -xk /tmp/NVControl.zip /Applications/ \
  && rm -f /tmp/NVControl.zip \
  && open /Applications/NVControl.app
```

## Build from Source

```bash
# Run unit tests (16 XCTest cases)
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

See [CREDITS.md](CREDITS.md) for full CC BY 4.0 / open-source 3D asset attributions (Ferrari 458 Italia, Khronos CarConcept, Stanford Dragon).

## License

MIT
