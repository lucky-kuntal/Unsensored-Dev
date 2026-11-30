<div align="center">

  <img src="assets/brand/unsensored_dev_banner.png" alt="Unsensored Dev — Ruby Orbital Core Banner" width="820" />

  <h1>Unsensored Dev</h1>

  <p>
    <strong>Privacy-First, Cross-Platform Local AI Workspace for Android ARM64 &amp; Windows 10/11 x64</strong><br/>
    Powered by native <code>llama.cpp</code>, <code>stable-diffusion.cpp</code> &amp; CUDA/Vulkan FFI · Maintained by <a href="https://github.com/lucky-kuntal"><strong>Lucky Kuntal (@lucky-kuntal)</strong></a>
  </p>

  <p>
    <a href="https://github.com/lucky-kuntal/Unsensored-Dev/releases"><img src="https://img.shields.io/badge/Release-v1.2.0%2B3-E11D48?style=for-the-badge" alt="Release v1.2.0+3" /></a>
    <a href="docs/ANDROID_BUILD.md"><img src="https://img.shields.io/badge/Android-ARM64-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Android ARM64" /></a>
    <a href="docs/WINDOWS_BUILD.md"><img src="https://img.shields.io/badge/Windows_x64-CUDA_12_%7C_Vulkan-0078D6?style=for-the-badge&logo=windows&logoColor=white" alt="Windows x64 CUDA 12 and Vulkan" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-PolyForm_Noncommercial_1.0.0-7C3AED?style=for-the-badge" alt="PolyForm Noncommercial 1.0.0" /></a>
  </p>

  <p>
    <a href="#-interface-showcase">Screenshots</a> ·
    <a href="#-system-architecture">Architecture</a> ·
    <a href="#-platform-capability-matrix">Capabilities</a> ·
    <a href="#-quick-start--building-from-source">Build &amp; Run</a> ·
    <a href="#-local-openai-compatible-api">Local API</a> ·
    <a href="https://github.com/lucky-kuntal/Unsensored-Dev/releases">Releases</a>
  </p>

</div>

---

## Interface Showcase

> Every screenshot below is rendered directly from our live Flutter application widgets in dark OLED Liquid Glass & Obsidian themes.

### Windows 10/11 x64 Desktop 7-Section Workspace

<table>
  <tr>
    <td align="center" width="50%">
      <strong>Local Chat · Obsidian Navigation Rail &amp; JSON Mode</strong><br/><br/>
      <img src="docs/screenshots/desktop_chat_workspace.png" alt="Desktop Obsidian Chat Workspace" width="100%" />
    </td>
    <td align="center" width="50%">
      <strong>Offline Image Studio · Txt2Img, Img2Img &amp; Smart Prompt</strong><br/><br/>
      <img src="docs/screenshots/desktop_image_studio.png" alt="Desktop Offline Image Studio" width="100%" />
    </td>
  </tr>
  <tr>
    <td align="center" colspan="2">
      <strong>LoRA Training Studio · Genuine PyTorch + PEFT CUDA Preflight &amp; Dataset Curation</strong><br/><br/>
      <img src="docs/screenshots/desktop_training_studio.png" alt="Desktop Training Studio" width="78%" />
    </td>
  </tr>
</table>

### Mobile Dark-Glass UX, Hardware Telemetry & Branding

<table>
  <tr>
    <td align="center" width="33.3%">
      <strong>Models &amp; Fast Drafts</strong><br/><br/>
      <img src="docs/screenshots/mobile_models_library.png" alt="Models Library Screen" width="100%" />
    </td>
    <td align="center" width="33.3%">
      <strong>Live Hardware Probe</strong><br/><br/>
      <img src="docs/screenshots/performance_telemetry.png" alt="Performance Telemetry Screen" width="100%" />
    </td>
    <td align="center" width="33.3%">
      <strong>Concept C Identity</strong><br/><br/>
      <img src="docs/screenshots/developer_profile.png" alt="Developer Screen" width="100%" />
    </td>
  </tr>
</table>

---

## System Architecture

```mermaid
flowchart TB
  subgraph UI["Flutter Shared UI & GetX Controllers"]
    NAV["Adaptive Shell<br/>Phone 4-Tab Dock / Desktop 7-Section Obsidian Rail"]
    CHAT["Local Chat<br/>StreamingTextController + Cached Markdown + JSON Mode"]
    STUDIO["Image Studio & Gallery<br/>Txt2Img · Img2Img · 11 Aspect Ratios · Upscaler · LoRAs"]
    TRAIN["Training Studio<br/>SHA-256 Dedup · Consent Gate · ZIP Bundle Export"]
    API["Local OpenAI Gateway (:4891)<br/>/v1/chat/completions · /v1/images/edits · /v1/loras"]
  end

  subgraph CORE["Hardware Intelligence & Single-Flight Safety"]
    SCHED["InferenceScheduler<br/>Mutual Exclusion (LLM vs Diffusion)"]
    BUDGET["MemoryBudgetManager & ThermalGuard"]
    RECOV["InferenceRecoveryService<br/>Crash & LMKD Journal"]
    COMPAT["ModelFileInspector<br/>GGUF v3 & Safetensors Verification"]
  end

  subgraph NATIVE["Platform-Native Acceleration & Workers"]
    ANDROID["Android ARM64<br/>Kotlin JNI · llama.cpp CPU/Vulkan · stable-diffusion.cpp CPU"]
    WIN_FFI["Windows x64 FFI<br/>WindowsNativeBridge (DXGI / nvcuda / NVML / Vulkan) · NativeDiffusionBridge"]
    WIN_BACKEND["Desktop Runtimes<br/>Vulkan Compute (Default) · NVIDIA CUDA 12 Sidecar (ggml-cuda.dll)"]
    PYTRAIN["Isolated Desktop Trainer<br/>scripts/lora_trainer/worker.py (PyTorch + PEFT + Diffusers)"]
  end

  UI --> CORE
  CHAT & API --> SCHED
  STUDIO --> SCHED
  SCHED --> BUDGET & RECOV
  COMPAT --> ANDROID & WIN_BACKEND
  BUDGET --> ANDROID & WIN_FFI
  WIN_FFI --> WIN_BACKEND
  TRAIN --> PYTRAIN
```

### Safe Single-Flight Inference & Diagnostics Flow

```mermaid
sequenceDiagram
  autonumber
  actor User
  participant App as Flutter Workspace
  participant Sched as InferenceScheduler
  participant Guard as MemoryBudget & ThermalGuard
  participant Engine as Native Engine (llama.cpp / sd.cpp)
  participant Bench as BenchmarkEngine

  User->>App: Send Prompt / Img2Img Request
  App->>Sched: Request exclusive execution slot
  Sched->>Engine: Unload conflicting resident model if needed
  App->>Guard: Probe free RAM/VRAM, thermal & strict GPU lock
  alt Strict GPU requested & DLL unavailable
    Guard-->>App: Abort explicitly (zero silent CPU fallback)
  else Hardware verified
    Guard->>Engine: Apply threads, KV quant, GPU layers or Vulkan/CUDA device
    Engine-->>App: Stream graphemes / stage timings (load/encode/denoise/decode)
    App->>Bench: Record real metrics & expose Sanitized Diagnostic JSON
  end
```

---

## Licensing & Upstream Attribution

> **Source-Available Noncommercial Software**: Unsensored Dev is licensed under the **[PolyForm Noncommercial License 1.0.0](LICENSE)**. Upstream MIT attribution to `techjarves` is preserved in [NOTICE](NOTICE), and every linked runtime and Dart dependency has been audited under permissive licenses (**MIT**, **Apache-2.0**, **BSD-2/3-Clause**) in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and [releases/SBOM.spdx.json](releases/SBOM.spdx.json) (`127` SPDX entries).

---

## Platform Capability Matrix

| Capability | Android ARM64 | Windows 10/11 x64 | Implementation Details |
|---|---|---|---|
| **Local GGUF LLM Chat** | Native CPU / gated Vulkan | Native **Vulkan**, **CPU**, optional **CUDA 12** | Frame-paced `StreamingTextController`, Indic/emoji grapheme safety, JSON Output Mode |
| **Text-to-Image Synthesis** | `SDXS-512` (1-step) & `LCM` (4-step) on ARM64 CPU | Desktop **Vulkan** / CPU + stage timings | Pre-run warnings before slow mobile FP16 runs; 11 aspect ratios + custom 64px sizes |
| **Image-to-Image (`Img2Img`)** | Supported (`Preserve`/`Transform`/`Reimagine`) | Supported + GPU Vulkan | Enforces explicit rights & subject consent gate (`consent_attested: true`) |
| **Gallery & Enhancement** | Local tiled bicubic + unsharp + 6 export presets | Local + optional Real-ESRGAN FFI hook | Interactive before/after comparison slider & batch export |
| **LoRA Adapter Manager** | Import, SHA-256 fingerprint & weights (`0.0–1.5`) | Import, apply & inspect headers | Exposed via `GET /v1/loras` |
| **Training Studio** | Dataset curation, SHA-256 dedup & **ZIP export** | **Isolated PyTorch + PEFT + Diffusers CUDA trainer** | Genuine `scripts/lora_trainer/worker.py` NDJSON events; never simulated |
| **OpenAI Local API** | `http://127.0.0.1:4891/v1` | `http://127.0.0.1:4891/v1` | `/health`, `/v1/models`, `/v1/chat/completions`, `/v1/images/generations`, `/v1/images/edits`, `/v1/loras` |
| **Hardware Telemetry** | Android Kotlin/NDK SoC, RAM & thermal probes | Pure `dart:ffi` DXGI, CUDA, NVML VRAM/temp, Vulkan | Strict GPU Backend Lock & Sanitized Diagnostic JSON Export |

---

## Quick Start & Building from Source

```bash
git clone https://github.com/lucky-kuntal/Unsensored-Dev.git
cd Unsensored-Dev
flutter pub get
flutter analyze
flutter test
```

### Android ARM64 APK
```bash
flutter build apk --release --split-per-abi --target-platform android-arm64
```
Output APK: `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` · Guide: [docs/ANDROID_BUILD.md](docs/ANDROID_BUILD.md)

### Windows 10/11 x64 (`Vulkan` Default vs `CUDA 12` Sidecar)
*(Requires Visual Studio 2022 **Desktop development with C++** / MSVC toolset)*
```powershell
# Default lightweight Vulkan + CPU profile:
flutter build windows --release

# Enable optional ~728.4 MB NVIDIA CUDA 12 sidecar for release builds:
.\scripts\enable_cuda_build.ps1 -Mode enable
flutter pub get
flutter build windows --release
```
Guides: [docs/WINDOWS_BUILD.md](docs/WINDOWS_BUILD.md) · [docs/CUDA_SETUP.md](docs/CUDA_SETUP.md)

---

## Local OpenAI-Compatible API

Start the built-in gateway from **API** in the app (`http://127.0.0.1:4891/v1`):

```bash
# List available local LoRA adapters & loaded models
curl http://127.0.0.1:4891/v1/loras
curl http://127.0.0.1:4891/v1/models

# Streaming chat completion
curl -N http://127.0.0.1:4891/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"local","stream":true,"messages":[{"role":"user","content":"Explain CUDA tensor cores."}]}'
```

Full API specification including `/v1/images/edits` (`consent_attested: true`): [docs/API.md](docs/API.md)

---

## Documentation Index

| Guide | Focus |
|---|---|
| [Architecture](docs/ARCHITECTURE.md) | Layering, single-flight memory scheduler & native FFI contracts |
| [Local OpenAI API](docs/API.md) | Endpoints, auth header, SSE streaming & `/v1/images/edits` schema |
| [CUDA & Vulkan Setup](docs/CUDA_SETUP.md) | RTX hybrid-GPU detection, `enable_cuda_build.ps1` & Strict GPU Lock |
| [Model Compatibility](docs/MODEL_COMPATIBILITY.md) | Curated LLM & fast distilled diffusion profiles (`SDXS-512` / `LCM`) |
| [LoRA Training Guide](docs/TRAINING.md) | Dataset deduplication, consent gates & desktop PyTorch CUDA trainer |
| [Benchmarks & Telemetry](docs/BENCHMARKS.md) | Measured workstation FFI probes & target build calibration status |
| [Security & Privacy Audit](docs/SECURITY_AUDIT.md) | Offline posture, redaction guarantees & license verification |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Mobile speed fixes, Optimus iGPU routing & consent error resolution |
| [Changelog](CHANGELOG.md) · [Roadmap](docs/ROADMAP.md) | Version history and upcoming milestones |
