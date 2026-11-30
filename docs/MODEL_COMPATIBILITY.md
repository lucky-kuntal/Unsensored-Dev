# Model Compatibility & Recommended Profiles

Unsensored Dev evaluates every model against real device memory budgets, SoC CPU features (`dotprod`/`fp16`), dedicated VRAM (Windows), and thermal headroom before loading (`ModelCompatibilityService` & `MemoryBudgetManager`).

## 1. Curated Image Checkpoints (`assets/models_catalog.json`)

| Model | Quant | Steps / CFG | Best Platform | Notes |
|---|---|---|---|---|
| **SDXS-512 Tiny Distilled (1-Step)** (`sdxs-512-tiny-q8`) | Q8_0 | 1 step · CFG 1.0 | **Android ARM64 & Quick Drafts** | **Recommended** mobile fast draft (512×512 native). |
| **LCM DreamShaper v8 (4-Step)** (`lcm-dreamshaper-v8-gguf`) | Q5_1 | 4 steps · CFG 1.5 | **Android ARM64 & Desktop** | **Recommended** balanced 4-step speed + stylization. |
| **Realistic Vision V5.1 FP16** (`realistic-vision-v5.1-fp16`) | FP16 | 14 steps · CFG 5.5 | **Desktop Vulkan / CUDA GPU** | Unsuitable for fast Android CPU generation (~30+ min warning surfaced on mobile CPU). |
| **DreamShaper 8 Pruned FP16** | FP16 | 16 steps · CFG 7.0 | Desktop GPU | High detail artistic renders. |
| **AbsoluteReality v1.8.1 FP16** | FP16 | 16 steps · CFG 7.0 | Desktop GPU | Realism & portraits. |
| **Stable Diffusion v1.5 Q8_0** | Q8_0 | 14 steps · CFG 7.0 | Desktop / Heavy Mobile | Baseline CreativeML Open RAIL-M checkpoint. |
| **SDXL-Lightning 4-Step Q8** | Q8_0 | 4 steps · CFG 1.0 | **Desktop GPU 6GB+ VRAM** | Experimental 1024px SDXL. |

## 2. Curated Local LLMs

Includes **Gemma 3 4B IT Abliterated** (`Q4_K_M`, Recommended balanced 4B), **Qwen 2.5 1.5B Instruct** (entry tier), **Dolphin 2.9.3 Mistral 7B 32K**, **Dolphin 3.0 Llama 3.1 8B**, **Nous Hermes 3 Llama 3.1 8B**, **Josiefied Qwen3-8B Abliterated**, **L3-8B Stheno v3.2**, **DeepSeek-R1 Llama 8B Abliterated**, **Qwen3.5-9B Abliterated**, **Gemma 2 9B IT Abliterated**, and **Qwen3.5-9B Defiant Fable Heretic**.

## 3. Binary Verification & Cross-Platform Compatibility

- `ModelFileInspector` parses GGUF headers (architecture, layer count, attention head count, quantization type, chat template presence) and `.safetensors` headers before attempting load.
- On desktop x86_64 Windows, weights tagged for `arm64-v8a` are automatically permitted (`AiModelInfo.isCompatibleWithAbis`), because GGUF/Safetensors weights are hardware-agnostic mathematical tensors.
