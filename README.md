# NVControl

A native macOS Control Panel and Menu Bar telemetry monitor for NVIDIA GPUs running on the open-source `nvidia-macos-driver-nvk` (Nullmoth / HighDelay) stack.

Built with pure Swift + SwiftUI + AppKit (no Electron, ~1–2 MB native app bundle, macOS 15.0+).

## Features

- **Overview & Live Telemetry (with Menu Bar Popover):**
  - Real-time GPU Temperature, Power Draw / TGP Limit, GPU / Memory / NVENC / NVDEC utilization, Graphics / Memory / Video / SM clocks, P-State, Fan RPM, and decoded Throttle Reasons via `nvmtl-smi`.
  - Zero-overhead native `sysctl` monitoring for NVRM Wired RAM (`debug.nvrm_sys_wired_pages` / cap / refused), NVRMFB VRAM mapped vs. budget, compositor display flip latency, Surface GPU timeouts, Notebook TGP Boost state, and macOS Swap.
  - 60-sample real-time sparkline charts and curated quick presets (**Balanced Apps**, **Max Gaming**, **Competitive Low Latency**, **Safe / Stock**).
- **Display & Color Settings:**
  - Connected display inspector (native pixels, HiDPI scale factor, refresh rate Hz, HDR/EDR headroom).
  - Manage HDR10 (`nvfbhdr`), 10-bit Color (`nvfb10bit`), Variable Refresh Rate / G-Sync Compatible (`nvfbvrr`), Output BPC, Pixel Format (RGB / YCbCr 4:2:2 / 4:4:4), Dynamic Range (Full / Limited), Digital Vibrance (`0–200%`), HiDPI, DSR, Rotated Scaling, Surround, and eDP Backlight.
  - Modifies only the targeted display tokens in NVRAM `boot-args` while leaving all other OpenCore boot arguments untouched.
- **3D, Metal & Vulkan Performance:**
  - Full control over `NVMTL_COLOR_COMPRESSION`, `NVK_LOCAL_MAP_SYSMEM` (`1` / `apps` / `0`), `NVMTL_SHARED_VRAM` + budget, `NVMTL_HAZARD` (`0` / `apps` / `1`), `NVMTL_HAZARD_DISPATCH`, `NVMTL_IMAGE_LAYOUT_GENERAL`, `NVMTL_GDQ_DQ` (Ampere / Ada / Blackwell), `NVMTL_PRETRANSLATE`, pipeline threads, private/image pools, low-latency queue depth, shader cache cap + **Clear Shader Cache**, and `nvrmsyscap` wired RAM cap.
  - Writes strictly inside `# --- my settings, kept on update ---` in `/Library/GPUBundles/nvmtl/nvrm610.conf` so driver updates never erase your configuration.
- **Program Settings:**
  - Visual per-application **FPS Limit** editor (`NVMTL_FPS_LIMIT`) with macOS `.app` picker (automatically extracts `CFBundleExecutable`).
  - Sandboxed hardware video decode allowlist (`NVMTL_SANDBOX_NVDEC`), VideoToolbox NVENC / WebKit NVDEC toggles, and Multi-GPU app routing (`NVMTL_CARD`).
- **System, Backups & Sanitized Diagnostics:**
  - Lists active `com.nullmoth.*` kexts (version + UUID) and installed driver binaries (size + SHA-256).
  - Automatic timestamped backup before every write, one-click rollback manager, and one-click sanitized bug report export (strips usernames and local IP addresses).

## Supported GPUs

Works across Turing (RTX 20 / GTX 16), Ampere (RTX 30), Ada Lovelace (RTX 40), Hopper, and Blackwell (RTX 50) GPUs, including Small-BAR and Multi-GPU setups.

## Build & Run

```bash
# Run unit tests
swift test

# Build release NVControl.app bundle into dist/NVControl.app
bash scripts/build_app.sh

# Launch
open dist/NVControl.app
```

## License

MIT
