#!/usr/bin/env python3
"""
Unsensored Dev — Isolated Local LoRA Training Worker (Windows x64 / CUDA & Linux)

Author: Lucky Kuntal (lucky-kuntal)
License: PolyForm Noncommercial License 1.0.0

Executes genuine Diffusers + PEFT LoRA fine-tuning on verified user-owned image
datasets, emitting structured NDJSON telemetry events for Flutter UI tracking.
Never simulates loss curves or training progress when CUDA/PyTorch are absent.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import math
import os
import sys
import time
from pathlib import Path


def _emit(payload: dict) -> None:
    print(json.dumps(payload), flush=True)


def run_preflight() -> int:
    missing: list[str] = []
    for mod in ("torch", "diffusers", "transformers", "peft", "accelerate", "safetensors", "PIL"):
        if importlib.util.find_spec(mod) is None:
            missing.append("Pillow" if mod == "PIL" else mod)

    cuda_avail = False
    torch_ver = None
    gpu_name = None
    vram_total_mb = 0
    vram_free_mb = 0

    if "torch" not in missing:
        import torch

        torch_ver = torch.__version__
        cuda_avail = bool(torch.cuda.is_available())
        if cuda_avail:
            gpu_name = torch.cuda.get_device_name(0)
            free_b, total_b = torch.cuda.mem_get_info(0)
            vram_free_mb = int(free_b // (1024 * 1024))
            vram_total_mb = int(total_b // (1024 * 1024))

    ready = len(missing) == 0 and cuda_avail
    report = {
        "type": "preflight",
        "pythonVersion": f"{sys.version_info.major}.{sys.version_info.minor}.{sys.version_info.micro}",
        "torchVersion": torch_ver,
        "cudaAvailable": cuda_avail,
        "gpuName": gpu_name,
        "vramTotalMb": vram_total_mb,
        "vramFreeMb": vram_free_mb,
        "missingPackages": missing,
        "readyForTraining": ready,
        "installHint": (
            "pip install torch torchvision --index-url https://download.pytorch.org/whl/cu124 "
            "diffusers transformers peft accelerate safetensors pillow"
        )
        if missing
        else ("CUDA PyTorch build required for training." if not cuda_avail else "Ready"),
    }
    _emit(report)
    return 0


def run_train(config_path: str) -> int:
    with open(config_path, "r", encoding="utf-8") as f:
        cfg = json.load(f)

    if cfg.get("consentAttested") is not True:
        _emit({"type": "error", "message": "Dataset ownership & consent attestation required."})
        return 2

    missing = [
        m for m in ("torch", "diffusers", "transformers", "peft", "safetensors", "PIL")
        if importlib.util.find_spec(m) is None
    ]
    if missing:
        _emit({
            "type": "error",
            "message": f"Missing Python ML packages: {', '.join(missing)}. Run Preflight check in Training Studio.",
        })
        return 3

    import torch
    import torch.nn.functional as F
    from diffusers import AutoencoderKL, DDPMScheduler, UNet2DConditionModel
    from peft import LoraConfig, get_peft_model_state_dict
    from PIL import Image
    from safetensors.torch import save_file
    from torch.utils.data import DataLoader, Dataset
    from transformers import CLIPTextModel, CLIPTokenizer

    if not torch.cuda.is_available():
        _emit({"type": "error", "message": "PyTorch CUDA device not available. Training aborted honestly."})
        return 4

    device = torch.device("cuda:0")
    free_b, total_b = torch.cuda.mem_get_info(0)
    free_mb = free_b / (1024 * 1024)
    if free_mb < 3200:
        _emit({
            "type": "error",
            "message": f"Only {int(free_mb)} MiB free VRAM detected; need at least ~3200 MiB for 512px LoRA training.",
        })
        return 5

    dataset_items = cfg.get("items", [])
    if len(dataset_items) < 4:
        _emit({"type": "error", "message": "At least 4 dataset images with captions are required."})
        return 6

    base_model_id = cfg.get("baseModelPathOrRepo") or "runwayml/stable-diffusion-v1-5"
    output_dir = Path(cfg["outputDir"])
    output_dir.mkdir(parents=True, exist_ok=True)
    run_name = cfg.get("runName", "undev_lora")
    rank = max(4, min(32, int(cfg.get("rank", 8))))
    lr = float(cfg.get("learningRate", 1e-4))
    max_steps = max(10, int(cfg.get("steps", 200)))
    resolution = 512 if int(cfg.get("resolution", 512)) <= 512 else 640
    grad_accum = max(1, int(cfg.get("gradAccum", 4)))
    save_every = max(25, int(cfg.get("saveEvery", 100)))

    _emit({"type": "status", "message": f"Loading base model ({base_model_id}) in FP16 with gradient checkpointing..."})

    dtype = torch.float16
    is_single_file = os.path.isfile(base_model_id) and base_model_id.endswith(".safetensors")
    if is_single_file:
        from diffusers import StableDiffusionPipeline
        pipe = StableDiffusionPipeline.from_single_file(base_model_id, torch_dtype=dtype)
        tokenizer = pipe.tokenizer
        text_encoder = pipe.text_encoder
        vae = pipe.vae
        unet = pipe.unet
        noise_scheduler = DDPMScheduler.from_config(pipe.scheduler.config)
        del pipe
    else:
        tokenizer = CLIPTokenizer.from_pretrained(base_model_id, subfolder="tokenizer")
        text_encoder = CLIPTextModel.from_pretrained(base_model_id, subfolder="text_encoder", torch_dtype=dtype)
        vae = AutoencoderKL.from_pretrained(base_model_id, subfolder="vae", torch_dtype=dtype)
        unet = UNet2DConditionModel.from_pretrained(base_model_id, subfolder="unet", torch_dtype=dtype)
        noise_scheduler = DDPMScheduler.from_pretrained(base_model_id, subfolder="scheduler")

    vae.requires_grad_(False)
    text_encoder.requires_grad_(False)
    vae.to(device)
    text_encoder.to(device)
    unet.to(device)
    unet.enable_gradient_checkpointing()

    lora_config = LoraConfig(
        r=rank,
        lora_alpha=rank,
        init_lora_weights="gaussian",
        target_modules=["to_k", "to_q", "to_v", "to_out.0"],
    )
    unet.add_adapter(lora_config)
    trainable_params = [p for p in unet.parameters() if p.requires_grad]
    optimizer = torch.optim.AdamW(trainable_params, lr=lr, weight_decay=1e-2)

    class _LocalFolderDataset(Dataset):
        def __init__(self, entries: list[dict]):
            self.entries = entries

        def __len__(self) -> int:
            return len(self.entries)

        def __getitem__(self, idx: int):
            item = self.entries[idx]
            img = Image.open(item["imagePath"]).convert("RGB")
            img = img.resize((resolution, resolution), Image.Resampling.BICUBIC)
            import numpy as np
            arr = (np.array(img).astype("float32") / 127.5) - 1.0
            tensor = torch.from_numpy(arr).permute(2, 0, 1)
            toks = tokenizer(
                item.get("caption", run_name),
                padding="max_length",
                truncation=True,
                max_length=tokenizer.model_max_length,
                return_tensors="pt",
            ).input_ids[0]
            return tensor, toks

    loader = DataLoader(_LocalFolderDataset(dataset_items), batch_size=1, shuffle=True)
    stop_flag = output_dir / ".stop"

    unet.train()
    step = 0
    accum = 0
    running_loss = 0.0
    t_start = time.time()

    while step < max_steps:
        for pixel_values, input_ids in loader:
            if stop_flag.exists():
                _emit({"type": "cancelled", "step": step, "message": "Training interrupted by user."})
                return 0

            pixel_values = pixel_values.to(device, dtype=dtype)
            input_ids = input_ids.to(device)

            with torch.no_grad():
                latents = vae.encode(pixel_values).latent_dist.sample()
                latents = latents * vae.config.scaling_factor
                encoder_hidden_states = text_encoder(input_ids)[0]

            noise = torch.randn_like(latents)
            timesteps = torch.randint(
                0, noise_scheduler.config.num_train_timesteps, (latents.shape[0],), device=device
            ).long()
            noisy_latents = noise_scheduler.add_noise(latents, noise, timesteps)

            model_pred = unet(noisy_latents, timesteps, encoder_hidden_states).sample
            loss = F.mse_loss(model_pred.float(), noise.float(), reduction="mean") / grad_accum
            loss.backward()

            running_loss += float(loss.item()) * grad_accum
            accum += 1

            if accum >= grad_accum:
                torch.nn.utils.clip_grad_norm_(trainable_params, 1.0)
                optimizer.step()
                optimizer.zero_grad(set_to_none=True)
                accum = 0
                step += 1

                elapsed = max(0.01, time.time() - t_start)
                eta = (elapsed / step) * max(0, max_steps - step)
                alloc_mb = int(torch.cuda.max_memory_allocated(0) // (1024 * 1024))
                avg_loss = running_loss / grad_accum
                running_loss = 0.0

                _emit({
                    "type": "step",
                    "step": step,
                    "totalSteps": max_steps,
                    "loss": round(avg_loss, 5),
                    "lr": lr,
                    "vramMb": alloc_mb,
                    "etaSec": int(eta),
                })

                if step % save_every == 0 and step < max_steps:
                    ckpt_path = output_dir / f"{run_name}_step{step}.safetensors"
                    lora_state = {
                        f"unet.{k}": v.detach().cpu().to(torch.float16)
                        for k, v in get_peft_model_state_dict(unet).items()
                    }
                    save_file(lora_state, str(ckpt_path))
                    _emit({"type": "checkpoint", "step": step, "path": str(ckpt_path)})

                if step >= max_steps:
                    break

    final_path = output_dir / f"{run_name}_final.safetensors"
    lora_state = {
        f"unet.{k}": v.detach().cpu().to(torch.float16)
        for k, v in get_peft_model_state_dict(unet).items()
    }
    save_file(lora_state, str(final_path))
    _emit({
        "type": "complete",
        "step": step,
        "totalSteps": max_steps,
        "outputPath": str(final_path),
    })
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", required=True, choices=["preflight", "train"])
    parser.add_argument("--config", required=False)
    args = parser.parse_args()
    if args.mode == "preflight":
        return run_preflight()
    if not args.config:
        _emit({"type": "error", "message": "--config required for train mode."})
        return 1
    return run_train(args.config)


if __name__ == "__main__":
    raise SystemExit(main())
