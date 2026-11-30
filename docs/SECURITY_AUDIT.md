# Security, Privacy & License Audit

## 1. Local-First Privacy Architecture
- **Zero Cloud Telemetry**: No analytics SDKs, crash telemetry uploaders, or remote prompt logging exist in the codebase.
- **Loopback-First API Gateway**: `LocalApiServerService` defaults strictly to `127.0.0.1:4891` (`allInterfaces = false`), with optional Bearer authentication token support.
- **Rights & Consent Gates**:
  - `ImageGenerationService.generateImageToImage`, `ImageStudioScreen`, and `POST /v1/images/edits` reject image-to-image transformations unless explicit rights/consent confirmation is set (`consent: true`).
  - `TrainingService` and `scripts/lora_trainer/worker.py` enforce dataset ownership attestation (`consentAttested: true`) and SHA-256 deduplication before training or exporting archives.
- **Sanitized Diagnostic Reports**: `BenchmarkEngine.exportReportJson()` and `writeSanitizedReportFile()` strip Windows (`C:\Users\<redacted>`), macOS/Linux (`/home/<redacted>`, `/Users/<redacted>`), and Android (`/data/user/<redacted>`, `/storage/<redacted>`) paths before exporting, and exclude user chats or prompts.

## 2. Dependency License Compatibility Audit
Audited against `.dart_tool/package_config.json` (127 SPDX packages recorded in `releases/SBOM.spdx.json`) and Pub Cache `LICENSE*` files:
- Project source code: **PolyForm Noncommercial License 1.0.0** (`LICENSE`).
- Upstream fork attribution preserved in `NOTICE`.
- Linked native engines (`llama.cpp`, `stable-diffusion.cpp`, `ggml` via `llamadart`) and Dart/Flutter packages use permissive licenses (**MIT**, **Apache-2.0**, **BSD-2-Clause**, **BSD-3-Clause**). Zero copyleft (GPL/AGPL/SSPL) packages are linked.
- Optional isolated Python training worker packages (`torch`, `diffusers`, `transformers`, `peft`, `accelerate`, `safetensors`, `Pillow`) run strictly out-of-process when user-installed on desktop.
