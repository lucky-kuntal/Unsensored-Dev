# Roadmap — Unsensored Dev

**Maintainer:** Lucky Kuntal (`@lucky-kuntal`)

## Shipped / Implemented in v1.2.0+3
- Cross-platform Flutter workspace supporting **Android ARM64** & **Windows 10/11 x64** (`Obsidian` 7-section Desktop Rail + Win32 DWM/bounds integration).
- **Concept C (Ruby Orbital Core)** vector SVG/PNG identity & updated Legal/Notices (`PolyForm Noncommercial 1.0.0`, `NOTICE`, `THIRD_PARTY_NOTICES.md`, SPDX `releases/SBOM.spdx.json`).
- Pure `dart:ffi` Windows telemetry (`WindowsNativeBridge`: CPU, DXGI, CUDA, NVML live VRAM/temp, Vulkan) & `NativeDiffusionBridge`.
- Desktop GPU acceleration routing (`CUDA` when `ggml-cuda.dll` present + `Vulkan` for both LLM and diffusion) + Strict GPU Backend Lock.
- `StreamingTextController` frame-paced streaming + grapheme safety (`characters`) + cached Markdown blocks + JSON Mode.
- Real Img2Img (`Preserve`/`Transform`/`Reimagine` + consent), 11 aspect ratios + 6 export presets, Local/ESRGAN enhancer, LoRA Manager (`GET /v1/loras`), Smart Prompt Assist.
- Training Studio (SHA-256 dedup, ZIP export, isolated PyTorch + PEFT + Diffusers worker), Asset Gallery + Compare inspector, Sanitized Diagnostic JSON Export, `POST /v1/images/edits`.

## Next Milestones
- Dedicated Vulkan discrete-GPU device index override passed directly to `stable-diffusion.cpp` multi-GPU hosts (`Vulkan1` NVIDIA selection on Optimus laptops).
- Signed MSIX / Inno Setup Windows installer alongside portable release ZIPs.
- Expanded integration benchmarks comparing Android SoCs and desktop RTX/Radeon cards from user-contributed sanitized reports.
- Optional Real-ESRGAN NCNN native DLL/SO packaging for instant one-click neural upscaling.
