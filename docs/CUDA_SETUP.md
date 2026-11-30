# Windows GPU & NVIDIA CUDA 12 Setup

Unsensored Dev supports two native acceleration paths on Windows 10/11 x64:

1. **Vulkan Compute (Default Lightweight Build)**: Included by default (`windows-x64: [vulkan, cpu]`) across NVIDIA, AMD Radeon, and Intel Arc/iGPU devices.
2. **NVIDIA CUDA 12 (`ggml-cuda.dll` Sidecar)**: Optional ~728.4 MB native backend in `llamadart` targeting SM 7.5+ NVIDIA GPUs (including RTX 3050 6GB CC 8.6) with genuine cuBLAS acceleration.

## How Unsensored Dev Detects Your Hardware

`WindowsNativeBridge` reads live telemetry via Windows DLLs—never guessed strings:
- `dxgi.dll`: Enumerates discrete & integrated adapters cleanly (and warns about Optimus/hybrid order when integrated graphics appears first).
- `nvcuda.dll` + `nvml.dll`: Reports real CUDA driver version, compute capability (`SM`), live free/total VRAM, GPU utilization, and board temperature.
- `vulkan-1.dll`: Verifies Vulkan API availability.

`RuntimeBackendRegistry` only enables `GpuBackend.cuda` when **both** an NVIDIA CUDA driver AND the bundled `ggml-cuda.dll` sidecar exist. Otherwise it automatically routes to **Vulkan** or **CPU**, and **Strict GPU Backend Lock** prevents silent CPU fallbacks when you explicitly lock a GPU runtime.

## Enabling CUDA 12 for Local Release Builds

Run the repository toggle script before building:

```powershell
.\scripts\enable_cuda_build.ps1 -Mode enable
flutter pub get
flutter build windows --release
```

To restore the lightweight Vulkan + CPU profile for fast `flutter test` iteration:

```powershell
.\scripts\enable_cuda_build.ps1 -Mode disable
flutter pub get
```

> **Prerequisites to compile the Windows runner locally:** Visual Studio 2022 with **Desktop development with C++** (MSVC v143 toolset, Windows 10/11 SDK, CMake). Release builds in GitHub Actions (`.github/workflows/ci.yml` & `release.yml`) compile both `vulkan-cpu` and `cuda12` variants on `windows-latest`.
