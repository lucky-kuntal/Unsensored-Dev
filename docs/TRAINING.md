# LoRA Training Studio & Adapter Guide

Unsensored Dev separates lightweight **Dataset Preparation** (available everywhere, including Android) from genuine **Isolated CUDA Fine-Tuning** (Windows/Linux NVIDIA CUDA hosts only). It never simulates training curves or loss charts.

## 1. Workflow Overview

1. **Dataset Import & SHA-256 Deduplication** (`TrainingService.importImages`):
   - Accepts local PNG/JPEG/WebP images.
   - Automatically hashes every image with SHA-256 and skips exact duplicates.
   - Imports sibling `.txt` captions when present, or auto-generates trigger captions from your trigger word.
2. **Ownership & Subject Consent Attestation**:
   - Required before launching a training run or exporting a dataset bundle (`consentAttested: true`).
3. **Cross-Platform ZIP Bundle Export**:
   - On Android phones (or PCs without CUDA PyTorch), export your prepared dataset + captions + `metadata.json` into a `.zip` archive cleanly via **Export Dataset ZIP**.
4. **Genuine Local PyTorch + PEFT + Diffusers Training (Desktop CUDA)**:
   - Runs `scripts/lora_trainer/worker.py` in an isolated Python process streaming NDJSON events (`preflight`, `step`, `checkpoint`, `complete`, `error`).
   - Can be cleanly stopped via `TrainingService.cancelTraining()`.

## 2. Installing Python CUDA Dependencies (Windows)

Verify what your PC currently has via **Preflight Check** in **Training Studio**, or install into a dedicated virtual environment:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install torch torchvision --index-url https://download.pytorch.org/whl/cu124
pip install diffusers transformers peft accelerate safetensors pillow
```

## 3. Applying Trained LoRAs in Image Studio

Any `.safetensors` or `.gguf` LoRA imported via **LoRA Adapters** in Image Studio (`LoraManagerService`) is SHA-256 fingerprinted, checked for base architecture compatibility (`SD1.5` vs `SDXL` vs `LLM`), weighted (`0.0–1.5`), and passed cleanly to generation and exposed via `GET /v1/loras`.
