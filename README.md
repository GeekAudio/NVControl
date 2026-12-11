<p align="center">
  <img src="assets/app_icon.png" alt="NVControl App Icon" width="112" height="112" />
</p>

<h1 align="center">NVControl</h1>

<p align="center">
  <strong>原生 macOS NVIDIA 控制面板、菜单栏 GPU 监控与 3DMark 级 RTX 基准测试（DLSS 4 + Metal BVH 光线追踪）</strong><br/>
  <sub>Native macOS Control Panel, Menu Bar GPU Monitor &amp; 3DMark-Class RTX Benchmark</sub><br/>
  Built for NVIDIA GPUs running <a href="https://github.com/HighDelay/nvidia-macos-driver-nvk">nvidia-macos-driver-nvk</a> on macOS 15.0+ (x86_64)
</p>

<p align="center">
  <a href="https://github.com/GeekAudio/NVControl/releases/latest"><img src="https://img.shields.io/github/v/release/GeekAudio/NVControl?color=76B900&style=flat-square" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-15.0%2B%20x86__64-1A1D21?style=flat-square" alt="macOS 15+" />
  <img src="https://img.shields.io/badge/Swift-6.0%20%C2%B7%20Metal%20%2B%20MetalFX-1A1D21?style=flat-square" alt="Swift 6 + Metal" />
  <img src="https://img.shields.io/badge/UI-%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87%20%7C%20English-1A1D21?style=flat-square" alt="简体中文 & English" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-1A1D21?style=flat-square" alt="MIT License" /></a>
</p>

<p align="center">
  <a href="#quick-install">Download</a> &nbsp;·&nbsp;
  <a href="#screenshots">Screenshots</a> &nbsp;·&nbsp;
  <a href="#key-features">Features</a> &nbsp;·&nbsp;
  <a href="#supported-gpus">Supported GPUs</a> &nbsp;·&nbsp;
  <a href="#build-from-source">Build from Source</a>
</p>

<p align="center">
  <img src="assets/screenshots/overview.png" alt="NVControl Overview Dashboard" width="900" />
</p>

---

## 中文说明

这是 [`xnpty/NVControl`](https://github.com/xnpty/NVControl) 的简体中文维护分支，保留完整英文界面，并将原有越南语界面替换为简体中文。应用仍面向 macOS 15.0+（x86_64）上的 NVIDIA 显卡，依赖 [nvidia-macos-driver-nvk](https://github.com/HighDelay/nvidia-macos-driver-nvk)。

- **语言**：简体中文 / English，可在侧边栏即时切换，无需重启。
- **定位**：原生 SwiftUI + AppKit + MetalFX，无 Electron；适用于 GTX 16、RTX 20/30/40/50 与对应专业卡。
- **功能**：实时遥测、菜单栏监控、显示与色彩控制、VRAM/BAR1/驱动参数调优、按应用限帧、DLSS 4、硬件光线追踪与 20 轮热稳定性压力测试。
- **安全**：写入前自动备份，支持回滚、配置导入/导出和脱敏诊断报告。

### 安装

1. 从 [Releases](https://github.com/GeekAudio/NVControl/releases/latest) 下载 `NVControl-v1.7.0-macos-x86_64.dmg`。
2. 打开 DMG，将 **NVControl** 拖入 **Applications**。
3. 启动后可在侧边栏切换“中文 / EN”；建议先在“系统”页确认驱动、Kext 与备份状态。

应用使用 ad-hoc 签名、未经过 Apple 公证。如首次启动被 Gatekeeper 阻止，请在 Finder 中右键应用并选择“打开”。

### 本地构建

```bash
swift test
bash scripts/build_app.sh
bash scripts/build_dmg.sh
```

构建产物位于 `dist/`：`NVControl.app`、拖拽安装 DMG 与便携 ZIP。

> 本分支的发布与自动更新源为 [`GeekAudio/NVControl`](https://github.com/GeekAudio/NVControl)。驱动与上游项目版权归原作者所有。

---

## At a Glance

| Pillar | What You Get |
| :--- | :--- |
| **Pure Swift 6 + Metal** | Native SwiftUI + AppKit + MetalFX app (`0.0%` idle CPU, window-occlusion pause, On-Demand gaming mode, full **简体中文 / English** live switch — zero Electron). |
| **Out-of-the-Box Telemetry** | Dual-layer monitoring: bundled 46 KB `nvmtl-smi` helper (full RUSD temp, watts, clocks, P-State, fan, throttle decode) **plus** always-on native IOKit `NVAccel` (`PerformanceStatistics`) fallback. |
| **Multi-GPU & Small-BAR Aware** | Reads physical BAR1 size from `NVRM` (`nvrm-bars`), recognizes GTX 16 / T-series / RTX 20–50, auto-tunes safe presets, and provides 1-click **Turing OpenGL/Zink Anti-Flicker**. |
| **Port Horizon RTX Benchmark** | 212k-triangle **Metal BVH Ray Tracing + NGX DLSS 4** showcase inspired by 3DMark Port Royal, with real-time synchronized graphs and a 20-loop thermal stability stress test. |

---

## Screenshots

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/performance.png" alt="3D & Performance Controls" width="100%" /><br/>
      <strong>3D 与性能</strong><br/>
      <sub>实时内核 sysctl、一键 Turing Zink 防闪烁、VRAM/BAR1、DLSS 4、RT 与 NVConv AI</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/display.png" alt="Display & Color Controls" width="100%" /><br/>
      <strong>显示与色彩</strong><br/>
      <sub>实时分辨率/刷新率切换、硬件 ColorSync LUT、HDR10、VRR 与 HiDPI 缩放</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/port_horizon_rtx.jpg" alt="Port Horizon RTX Benchmark" width="100%" /><br/>
      <strong>Port Horizon RTX</strong><br/>
      <sub>212k-triangle Metal BVH Ray Tracing, Cook-Torrance PBR, soft shadows &amp; NGX DLSS 4 upscaling</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/menubar.png" alt="Menu Bar GPU HUD" width="260" /><br/>
      <strong>菜单栏 HUD</strong><br/>
      <sub>实时温度/功耗/负载、NVRM Wired 内存、交换空间与快速配置</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/programs.png" alt="Per-App Controls" width="100%" /><br/>
      <strong>应用配置</strong><br/>
      <sub>按应用限帧、NVDEC 沙盒白名单与多 GPU 分配</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/system.png" alt="System & Diagnostics" width="100%" /><br/>
      <strong>系统与诊断</strong><br/>
      <sub>Kext 状态、驱动文件、备份回滚与脱敏诊断导出</sub>
    </td>
  </tr>
</table>

---

## Key Features

### Live Telemetry & Menu Bar Monitor
- **Automatic Hardware Discovery:** Uses `MTLCopyAllDevices`, IOKit `NVRM` (`nvrm-bars`), and `NVAccel` to detect GPU architecture, Tensor-Core / Ray-Tracing support, NGX DLSS runtime (`libnvidia-ngx-dlss*.so`), usable VRAM, and **Full ReBAR vs. Small-BAR (256 MB)**.
- **Dual-Layer Sensor Pipeline:**
  - Ships with a **bundled portable `nvmtl-smi` helper** (`Contents/Helpers/nvmtl-smi`) for live **Temperature (°C), Power Draw / TGP Limit (W), Graphics / Memory / Video / SM Clocks (MHz), P-State, Fan RPM, GPU / Memory / NVENC / NVDEC Utilization %, and decoded Throttle Reasons**.
  - Includes an **always-on native IOKit `NVAccel` (`PerformanceStatistics`) fallback** so GPU Temperature and Core / Memory / Video Utilization work cleanly on any driver install even if RUSD is unavailable.
- **Zero-Overhead Kernel Health (`sysctl`):** Monitors **NVRM Wired RAM** (`debug.nvrm_sys_wired_pages` / peak / cap / refused), **NVRMFB Mapped VRAM & VRAM Pre-Zero Pool** (`v3.4+` hit rate & pool size), compositor flip latency, Surface GPU waits/timeouts, Notebook TGP Boost state, and macOS Swap.
- **Smart Polling & Background Modes:** Halves polling in background, pauses completely when hidden/occluded (`On Demand` gaming mode), supports **4 Menu Bar readout modes**, **Launch at Login** (`SMAppService`), and built-in **GitHub Release Auto-Check Updates**.

### Instant No-Reboot Controls

| Control Layer | Mechanism | What Changes Immediately |
| :--- | :--- | :--- |
| **Display & Color LUT** | `CGConfigureDisplayWithDisplayMode` & ColorSync Gamma Tables | Live HiDPI / resolution / refresh rate switching + interactive **Gamma, Contrast, Color Warmth** sliders (zero reboot, zero password). |
| **Kernel Live Toggles** | `sysctl -w` | Toggle **Notebook TGP Boost** (`debug.nvrm_tgp_enable`), **Zero-Copy Scanout Flip** (`debug.nvaccel_iop_flip` instant copy-path fallback), **Flip VSync** (`debug.nvrmfb_flip_interval`), **Async Compositor** (`debug.nvaccel_iop_async`), **Surface GPU Tracking** (`debug.nvaccel_surface_gpu_on`), and **VRAM Pre-Zero Pool** (`debug.nvrmfb_vram_prezero`). |
| **OpenGL / Zink Live** | `launchctl setenv` | **1-click Turing Anti-Flicker** (`NVKZINK_SKIP_FLUSH_EVERY=1`, `NVKZINK_ASYNC_PRESENT=0`, `NULLMOTH_PRESENT_MAILBOX=0`), **Boost OpenGL FPS** (`NVKZINK_GLTHREAD=1`, `NVKZINK_NO_ERROR=1`, `NVKZINK_PRESENT=native`), `NVKZINK_OBS_COMPAT`, and instant reset — zero password, relaunch GL apps to apply. |

### Built-in **Port Horizon RTX** Benchmark Suite
- **Isolated Execution:** Launched via **Test DLSS 4** or **Test Ray Tracing** in an isolated `--demo-only` child process so closing the benchmark window frees 100% of Metal BVH structures, NGX DLSS state, PBR textures, and VRAM back to macOS.
- **Real 212k-Triangle Metal BVH Scene:**
  - **53k-triangle Space Ship Hallway** with mirror-gloss deck, machined steel vents, glowing cyan conduits, and translucent deep-space viewport glass.
  - **52k-triangle 4-part Counter-Rotating Ion Drive Reactor** animated live via Metal TLAS refit.
  - **15k-triangle Khronos DamagedHelmet** with 1024×1024 Albedo, Metallic-Roughness & Emissive PBR textures + **91k-triangle liquid chrome Stanford Dragon**.
  - **Cook-Torrance GGX PBR BRDF**, dual-layer clearcoat, roughness-guided RT reflections, **2-ray Soft Area Shadows + RTAO**, and **3-pass separable HDR Bloom**.
- **3DMark-Style Results & Stress Test:** 4 choreographed cinema cuts (20s Graphics Benchmark) + **20-Loop Thermal Stability Stress Test** (`PASSED >= 97.0%`), synchronized telemetry graphs (`FPS`, `Temp °C`, `Clock MHz`, `Power W`), `1% Low` / `0.1% Low`, Peak `MRays/s`, DLSS speedup ratio, and `.json` export.

### Full Tunable Reference (~60 Driver Options)

<details>
<summary><strong>Expand complete list of supported <code>nvrm610.conf</code>, <code>boot-args</code>, and per-app settings</strong></summary>

- **Display & Color (`boot-args`):** HDR10, 10-bit / 30-bit Scanout, VRR / G-Sync Compatible, Output BPC, Pixel Format (`RGB`/`YCbCr`), Dynamic Range, HiDPI, Surround bitmask, eDP Backlight, Startup Refresh Hz.
- **3D, VRAM, Power & Ray Tracing (`nvrm610.conf` user block):** DCC Color Compression, BAR1 VRAM placement (`NVK_LOCAL_MAP_SYSMEM`, `NVK_BAR_VRAM`), Shared VRAM + Budget, Hazard Tracking & Dynamic Rendering, Compute Overlap, GENERAL Image Layout, Hardware GDQ (`Ampere`/`Ada`/`Blackwell`), Staged IOSurface Upload Batch (`NVMTL_SURFIN_STAGE_BATCH`, `v3.4+`), NVK Hardware RT Query (`NVK_HWRT_QUERY`, `v3.4+`), Hardware RT Curves (`NVK_CURVES`), Background Shader Pre-Translation, Pipeline Threads, Private/Image Pools, Low-Latency Queue Depth, Shader Cache Cap + **Clear Cache**, GPU Boost Policy (`NVRM_610_BOOST`), Desktop Power Limit (`NVRM_610_MAXPOWER_MW`), Event-Driven Sync Wait (`NVRM_EVENT_WAIT`), VRAM Headroom & Spill, ZCULL, Depth Compression, Async Copy Engine, Game GPU Priority, **DLSS SR / Preset E–K / Ray Reconstruction / Frame Gen**, HWRT, RT Working-Set Floor (`NVMTL_WS_RT_GATE_MB`), **ANGLE Metal** (`NVMTL_ANGLE_METAL`), and **macOS 26 Metal 4** (`NVMTL_METAL4`).
- **AI / CoreML Tensor-Core (`NVConv`, PR #56):** `NVMTL_NVCONV`, `NVMTL_NVCONV_TC64`, `NVMTL_NVCONV_MMA` (automatically toggled off on non-Tensor GTX 16xx / T-series), and `NVMTL_NVCONV_TF32` (`0–3`).
- **Per-App Programs & Video:** Visual per-app **FPS Cap** editor (`NVMTL_FPS_LIMIT`) with macOS `.app` picker, Sandboxed NVDEC allowlist, VideoToolbox NVENC (`NVMTL_NVENCVT`), WebKit NVDEC, and Multi-GPU app routing (`NVMTL_CARD`).
- **Kernel, Turing / Small-BAR & Power (`boot-args`):** Safe Copy-Path Scanout (`-nvrmnoflip`), Turing Firmware Settle Delay (`nvrmsettle`), Disable NVRM Sleep Hooks (`-nvrmnopm`), `nvrmsyscap` Wired RAM Cap, Notebook Dynamic TGP (`nvrmtgp`), Runtime D3 (`nvrtd3`), ACPI Backlight (`nvrmacpibl`), PCIe ASPM L1 (`nvrmaspm`), and Experimental Multi-GPU (`nvmultigpu`).

</details>

### Safety, Profiles & Diagnostics
- Writes strictly inside `# --- my settings, kept on update ---` in `/Library/GPUBundles/nvmtl/nvrm610.conf` (never overwritten by driver updates) and preserves all unrelated OpenCore `boot-args`.
- Creates automatic timestamped backups before every system write, with built-in **Rollback**, schema-validated **Export / Import `.json` Profiles**, and one-click **Sanitized Diagnostics** (automatically strips usernames and local IPs).

---

## Supported GPUs

| Architecture | GPU Families | RUSD + IOKit Telemetry | Auto BAR1 & Safe Presets | Native NGX DLSS 4 & HWRT | Hardware GDQ |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **Turing (Non-RTX)** | GTX 1630 / 1650 / 1660, Quadro T400–T2000 | Yes | Yes (FP32 NVConv) | — | — |
| **Turing (RTX)** | RTX 2060 – RTX 2080 Ti, Titan RTX | Yes | Yes | Yes (`sm_75`) | — |
| **Ampere** | RTX 3050 – RTX 3090 Ti, RTX A500 – A6000 | Yes | Yes | Yes (`sm_86`) | Yes |
| **Ada Lovelace** | RTX 4050 – RTX 4090, L4 / L40 | Yes | Yes | Yes (`sm_89`) | Yes |
| **Blackwell** | RTX 5050 – RTX 5090, RTX PRO | Yes | Yes | Yes (`sm_120`) | Yes |

> [!TIP]
> **RTX 20 / 30 / 40 / 50 users seeing `NGX DLSS Not Installed`:** Upstream `Install.command` skips the optional ~750 MB NVIDIA NGX download by default (`[y/N]`). To enable native macOS MetalFX DLSS 4, run `sudo ./install.sh --dlss=yes` inside your extracted driver `pkgroot` folder (`2.5 GB` free space in `/var/tmp` required).

---

## Quick Install

1. **Drag-and-Drop `.dmg` (Recommended):**
   Download [`NVControl-v1.7.0-macos-x86_64.dmg`](https://github.com/GeekAudio/NVControl/releases/latest), open it, and drag **NVControl** into **Applications**.
2. **Terminal One-Liner:**

```bash
curl -fL "https://github.com/GeekAudio/NVControl/releases/latest/download/NVControl-v1.7.0-macos-x86_64.zip" -o /tmp/NVControl.zip \
  && (pkill -x NVControl 2>/dev/null || true) \
  && rm -rf /Applications/NVControl.app \
  && ditto -xk /tmp/NVControl.zip /Applications/ \
  && rm -f /tmp/NVControl.zip \
  && open /Applications/NVControl.app
```

---

## Build from Source

```bash
# Run unit tests (26 XCTest cases)
swift test

# Build & ad-hoc sign NVControl.app bundle into dist/NVControl.app
bash scripts/build_app.sh

# Package drag-and-drop .dmg and companion .zip into dist/
bash scripts/build_dmg.sh

# Launch
open dist/NVControl.app
```

## 3D Model Credits

See [CREDITS.md](CREDITS.md) for full CC BY 4.0 / open-source 3D asset attributions (Space Ship Hallway, Primary Ion Drive, Khronos DamagedHelmet, Stanford Dragon).

## License

[MIT](LICENSE)
