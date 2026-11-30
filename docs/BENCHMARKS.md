# Benchmarks & Verified Test Telemetry

Unsensored Dev strictly reports **measured hardware probes and real test runs only**—never simulated FPS, synthetic tok/s, or assumed device timings.

## 1. Host Environment Telemetry (Probed Live via FFI)

Measured on development test hardware via `WindowsNativeBridge` and `NativeDiffusionBridge` (`flutter test` output):

| Component | Measured Probe Value |
|---|---|
| CPU | `AMD Ryzen 5 8645HS w/ Radeon 760M Graphics` (`12` logical cores) |
| Physical RAM | `15.23 GB` |
| Dedicated GPU | `NVIDIA GeForce RTX 3050 6GB Laptop GPU` (`VRAM 6001 / 6144 MiB`, Compute Capability `8.6`, `44°C–53°C` idle/test) |
| Driver APIs | `CUDA 13.3` driver (`nvcuda.dll`), `Vulkan 1.4.341` (`vulkan-1.dll`) |
| Diffusion Vulkan Devices (`stable-diffusion.dll`) | `Vulkan0 AMD Radeon(TM) Graphics` (UMA), `Vulkan1 NVIDIA GeForce RTX 3050 6GB Laptop GPU` (`NV_coopmat2`) |
| Python Trainer Preflight | Python `3.11.17` detected; `cuda=false`, `ready=false` cleanly reported because PyTorch/Diffusers/PEFT are not installed on dev box |

## 2. Device Calibration & Stage Timing Status

- **Android ARM64 Live Token & Diffusion Benchmarks**: Real device calibration metrics can be recorded directly on target phones in **Settings → Performance Monitor & Calibration** and exported via **Copy JSON Report** / **Save JSON File**.
- **Windows Release End-to-End Inference TPS/ITPS**: Native Win32 binary compilation requires Visual Studio C++ MSVC (compiled automatically via `.github/workflows/ci.yml` on `windows-latest`) before measuring standalone release binary tok/s on desktop Vulkan/CUDA 12.
- **Image Stage Breakdown**: Every completed image record (`GeneratedImageRecord.stageTimingsMs`) logs exact wall-clock milliseconds for `loadMs`, `encodeMs`, `denoiseMs`, `perStepMs`, `decodeMs`, and `saveMs`.
