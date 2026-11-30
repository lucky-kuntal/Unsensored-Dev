# Troubleshooting

## 1. Mobile Image Generation Takes 20–40 Minutes
- **Cause**: Heavy SD 1.5 `FP16` checkpoints (`1.99 GB`, 14–16 steps × CFG > 1.0 = ~28–32 U-Net passes on mobile ARM64 CPU).
- **Fix**: Switch to **SDXS-512 Tiny Distilled (1-Step)** (`Q8_0`, 1 step, CFG `1.0`) or **LCM DreamShaper v8 (4-Step)** (`Q5_1`, 4 steps, CFG `1.5`) marked recommended in **Models** (`Fast Drafts & Recommended` filter).

## 2. CUDA Option Falls Back or Shows Missing Sidecar
- **Cause**: Lightweight developer builds use `windows-x64: [vulkan, cpu]` cleanly without pulling the 728.4 MB `cuda12` sidecar.
- **Fix**: Run `.\scripts\enable_cuda_build.ps1 -Mode enable` and rebuild on Windows, or download the `cuda12` Windows release ZIP. Enable **Strict GPU Backend Lock** in Settings if you want explicit failure rather than automatic fallback.

## 3. Hybrid Laptop (AMD/Intel iGPU + NVIDIA RTX) Selection
- Check **Performance Monitor** and **Sanitized Diagnostic Export**: `WindowsNativeBridge` reads `dxgi.dll` + `nvml.dll` while `NativeDiffusionBridge` lists exact Vulkan indices (`Vulkan0`, `Vulkan1`). If Windows routes Vulkan onto the iGPU, pick **CUDA** (in CUDA builds) or assign **High Performance (RTX GPU)** to `unsensored_dev.exe` in Windows Graphics Settings.

## 4. Training Studio Reports Missing Python Packages
- Unsensored Dev never fakes training curves. Click **Copy Pip** in Training Studio or install dependencies per `docs/TRAINING.md`.

## 5. `POST /v1/images/edits` Returns `400 Bad Request`
- Ensure the JSON body includes `"image_b64"` (or `"image"` base64 encoded), `"prompt"`, and explicit rights confirmation `"consent_attested": true`.
