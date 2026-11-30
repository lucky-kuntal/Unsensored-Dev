# Architecture Overview — Unsensored Dev

**Maintainer:** Lucky Kuntal (`@lucky-kuntal`)  
**Repository:** https://github.com/lucky-kuntal/Unsensored-Dev  
**License:** PolyForm Noncommercial License 1.0.0 (`LICENSE` / `THIRD_PARTY_NOTICES.md`)

## 1. High-Level Topology

Unsensored Dev uses a single Flutter UI/state codebase paired with platform-specific native execution and hardware discovery bridges:

```
┌──────────────────────────────────────────────────────────────────────┐
│ Flutter UI & GetX Controllers                                        │
│  HomeScreen (Adaptive Phone 4-Tab / Desktop 7-Section Workspace)     │
│  ImageStudioScreen · TrainingScreen · ModelLibraryScreen             │
│  GalleryScreen · ApiEndpointsScreen · PerformanceMonitorScreen       │
│  SettingsScreen · DeveloperScreen                                    │
├──────────────────────────────────────────────────────────────────────┤
│ Core Domain Services                                                 │
│  ChatController · LlmService (StreamingTextController + JSON Mode)   │
│  ImageGenerationService (Txt2Img / Img2Img / Stage Timings)          │
│  LoraManagerService · TrainingService · PromptAssistantService       │
│  LocalApiServerService (Shelf OpenAI Gateway :4891)                  │
│  ModelManager (SHA-256 & HTTP 206 Resumable) · BenchmarkEngine       │
│  AdaptivePerformanceController · MemoryBudgetManager · ThermalGuard  │
│  InferenceScheduler · InferenceRecoveryService · ContentSafetyService│
├─────────────────────────────┬────────────────────────────────────────┤
│ Android ARM64 Native        │ Windows 10/11 x64 Native               │
│  Kotlin / JNI Telemetry     │  Win32 Shell (`windows/runner/*`)      │
│  llamadart -> llama.cpp     │  `WindowsNativeBridge` (FFI/DXGI/NVML) │
│  stable-diffusion.cpp (CPU) │  `NativeDiffusionBridge` (ABI + Vulkan)│
│  Foreground Task + Wakelock │  `llamadart` (Vulkan / CPU / CUDA12)   │
└─────────────────────────────┴────────────────────────────────────────┘
```

## 2. Memory & Concurrency Discipline
- **`InferenceScheduler`** enforces single-flight exclusivity so LLM weights and Stable Diffusion weights are never resident together unless safe free memory budgets allow; loading one cleanly evicts the other first.
- **`InferenceRecoveryService`** journals active engine loads/generations before calling native FFI so LMKD or GPU driver resets automatically restore safe CPU/default configs on next launch.
- **`StreamingTextController`** batches partial token deltas at display frame cadence (~60 Hz), preserves UTF-16 surrogate pairs and grapheme clusters (Hindi/Indic/emoji) via `characters`, and feeds incremental `_CachedMarkdownBlock` widgets without whole-list re-layout.

## 3. Native C/FFI Contracts
- **`WindowsNativeBridge` (`lib/platform/windows_native_bridge.dart`)**: Queries `kernel32.dll` (`GlobalMemoryStatusEx`, `GetDiskFreeSpaceExW`), `advapi32.dll` registry CPU brand, COM `dxgi.dll` GPU adapters, `nvcuda.dll` driver & compute capability, `nvml.dll` live free/total VRAM + temperature, and `vulkan-1.dll`.
- **`NativeDiffusionBridge` (`lib/platform/native_diffusion_bridge.dart`)**: Binds directly to `stable-diffusion.dll` / `libstable-diffusion.so` symbols (`sd_list_devices`, `sd_get_system_info`, `sd_img_gen_params_init`, `generate_image`) verified against bundled `stable-diffusion-native` C structs.
