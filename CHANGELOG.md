# Changelog

All notable changes to **Unsensored Dev** are documented in this file.

## [1.2.0+3] - 2026-11-30

**Maintainer:** Lucky Kuntal (`@lucky-kuntal`)

### Added
- **Concept C (Ruby Orbital Core) Visual Identity**: New vector SVG & high-resolution PNG icon/banner assets in `assets/brand/` and updated Windows runner branding (`windows/runner/*`).
- **Windows 10/11 x64 Desktop Platform & Native Telemetry**:
  - Added pure `dart:ffi` `WindowsNativeBridge` (`GlobalMemoryStatusEx`, CPU registry brand lookup, DXGI GPU enumeration, `nvcuda.dll`, live `nvml.dll` VRAM/temp/utilization, `vulkan-1.dll`, disk space, and Win32 window state control).
  - Added `DesktopWindowService` and Win32 runner dark DWM caption integration.
  - Added 7-section desktop Obsidian shell (`Chat`, `Studio`, `Training`, `Models`, `Gallery`, `API`, `Settings`) with keyboard shortcuts (`Ctrl+1..7`, `Ctrl+B`, `Ctrl+N`, `Ctrl+K`, `Esc`) and `Ctrl+Enter` composer submit.
- **Image Studio Pro Upgrade**:
  - Genuine `Img2Img` pipeline (`Preserve`, `Transform`, `Reimagine`) with explicit rights/consent gate and native `NativeDiffusionBridge` verification (`stable-diffusion.dll`).
  - 11 aspect ratios + custom dimensions snapped to multiples of 64, 6 export presets, Local/ESRGAN enhancer (`ImageEnhanceService`), and LoRA Adapter Manager (`LoraManagerService`).
  - Smart Prompt Assist (offline prompt expansion & Hinglish cleanup) plus slow mobile FP16 latency guardrails.
- **Training Studio & Asset Gallery**:
  - Cross-platform dataset manager with SHA-256 deduplication, caption editing, consent attestation, ZIP archive export, and isolated Python + PEFT + Diffusers LoRA training worker (`scripts/lora_trainer/worker.py`).
  - Dedicated `GalleryScreen` with filter chips, before/after split comparator, stage-timing inspection, and image enhancement.
- **Streaming & API Enhancements**:
  - `StreamingTextController` frame-paced token batching with Unicode/Hindi grapheme-cluster safety (`characters`), incremental Markdown block caching, smart auto-scroll + `Jump to latest`, and JSON Output Mode.
  - Expanded Local OpenAI API (`/v1/images/edits` with consent check, `/v1/loras`).
  - Unconditional Sanitized Diagnostic Report JSON export & file writer in `PerformanceMonitorScreen` & `BenchmarkEngine`.
- **Governance, CI/CD & Documentation**:
  - Added **PolyForm Noncommercial License 1.0.0** (`LICENSE`), `NOTICE`, `THIRD_PARTY_NOTICES.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, `releases/SBOM.spdx.json` (127 SPDX entries), GitHub Actions workflows (`ci.yml`, `release.yml`, `build-apk.yml`), and comprehensive `docs/`.

### Changed
- Routed Windows Stable Diffusion onto desktop GPU (`Vulkan` / `CUDA` when bundled) instead of hardcoded CPU, added `scripts/enable_cuda_build.ps1` for optional 728.4 MB CUDA 12 sidecar packaging, and allowed x86_64 desktop compatibility for `arm64-v8a`-tagged weight catalogs.
- Promoted fast 1-step (`SDXS-512 Tiny Distilled`) and 4-step (`LCM DreamShaper v8`) diffusion checkpoints cleanly ahead of heavy FP16 weights for mobile responsiveness, and added **Fast Drafts & Recommended** filter chip in `ModelLibraryScreen`.

---

## [2.0.0-upstream] - 2026-04-23
- Upstream base (`techjarves`) history including resumable downloader, global loading overlay, log viewer, RAM/size validation, and local HTTP API foundation.
