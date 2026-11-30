# Third-Party Notices & License Compatibility Audit

Project: **Unsensored Dev** (`https://github.com/lucky-kuntal/Unsensored-Dev`)  
Maintainer: **Lucky Kuntal** (`@lucky-kuntal`)

All third-party Dart packages and native runtime libraries linked by Unsensored Dev have been audited against the project's `.dart_tool/package_config.json` and Pub Cache `LICENSE` files. No copyleft (GPL, AGPL, SSPL) dependencies are linked in either Android or Windows binaries.

## 1. Native Inference Engines

| Component | Source / Integration | License | Compatibility |
|---|---|---|---|
| `llama.cpp` | Bundled via `llamadart` native runtime (`cpu`, `vulkan`, `opencl`, `cuda`) | MIT | Permissive |
| `stable-diffusion.cpp` | Bundled via `llamadart` native runtime (`cpu`, `vulkan`) | MIT | Permissive |
| `ggml` | Bundled inside `llama.cpp` & `stable-diffusion.cpp` | MIT | Permissive |

## 2. Direct & Runtime Dart / Flutter Packages

| Package | Version | License | Role |
|---|---|---|---|
| `llamadart` | `0.23.1` | MIT | Local LLM & Stable Diffusion FFI bridge + build hooks |
| `dinja` | `1.3.2` | MIT | Jinja chat template rendering (used by `llamadart`) |
| `get` | `4.7.3` | MIT | Dependency injection, reactive state & route bindings |
| `hive` | `2.2.3` | Apache-2.0 | Local encrypted-ready key-value persistence (`chats`, `settings`, `models_meta`) |
| `hive_flutter` | `1.1.0` | Apache-2.0 | Hive storage directory integration |
| `http` | `1.6.0` | BSD-3-Clause | Resumable model downloader & release checks |
| `path_provider` | `2.1.5` | BSD-3-Clause | Cross-platform application directories |
| `file_picker` | `8.3.7` | MIT | Local model, adapter & image dataset file selection |
| `flutter_markdown` | `0.7.7+1` | BSD-3-Clause | Markdown rendering in chat responses |
| `google_fonts` | `6.3.3` | BSD-3-Clause | Typography wrapper (fonts licensed separately under OFL / Apache-2.0) |
| `percent_indicator` | `4.2.5` | BSD-2-Clause | Progress ring & bar indicators |
| `flutter_animate` | `4.5.2` | BSD-3-Clause | UI motion primitives |
| `wakelock_plus` | `1.5.2` | BSD-3-Clause | Keep device awake during long local generations |
| `flutter_foreground_task` | `9.2.2` | MIT | Android foreground service for resilient downloads/generation |
| `disable_battery_optimization` | `1.1.2` | MIT | Optional Android battery exemption helper |
| `crypto` | `3.0.7` | BSD-3-Clause | SHA-256 verification of downloads & training datasets |
| `ffi` | `2.2.0` | BSD-3-Clause | C struct/pointer memory allocation for native bridges |
| `characters` | `1.4.1` | BSD-3-Clause | Grapheme cluster handling for Indic/Hindi & emoji streaming |
| `image` | `4.13.1` | MIT | Local RGB preprocessing, tiled Lanczos upscaling, enhancement & PNG/JPEG encoding |
| `archive` | `4.7.1` | MIT | Dataset ZIP bundle export and archive packaging |
| `win32` | `5.15.0` | BSD-3-Clause | Windows Win32/DWM/memory bindings (dev/runtime resolved) |
| `shelf` | `1.4.2` | BSD-3-Clause | Local OpenAI-compatible HTTP API server |
| `shelf_web_socket` | `2.0.1` | BSD-3-Clause | Local WebSocket streaming helper |
| `shared_preferences` | `2.5.5` | BSD-3-Clause | Lightweight settings storage |
| `package_info_plus` | `9.0.1` | BSD-3-Clause | Runtime app version & build metadata |
| `jni` | `1.0.0` | BSD-3-Clause | Android JNI bridge support |

## 3. Optional Windows LoRA Training Worker Environment (Isolated Subprocess)
When the user installs and enables the optional isolated Python worker (`scripts/lora_trainer/worker.py`) on Windows:
- `torch` (PyTorch — BSD-3-Clause, bundled separately with user-installed CUDA wheel)
- `diffusers` (Apache-2.0)
- `transformers` (Apache-2.0)
- `peft` (Apache-2.0)
- `accelerate` (Apache-2.0)
- `safetensors` (Apache-2.0)
- `Pillow` (HPND / MIT-CMU)
These packages execute out-of-process only when explicitly installed by the user and are not linked into the Flutter binary.

## 4. Model Checkpoints & Datasets
Model weights (`.gguf`, `.safetensors`) downloaded by users carry their own upstream licenses shown in `assets/models_catalog.json` (e.g., CreativeML Open RAIL-M, Apache-2.0, MIT, Qwen Research/Apache-2.0, Gemma Terms, Llama Community License). Users must comply with each model's terms before use.
