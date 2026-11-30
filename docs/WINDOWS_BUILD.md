# Windows 10/11 x64 Build Guide

## Prerequisites
- Windows 10 or Windows 11 (x64)
- Flutter SDK `stable` (`flutter config --enable-windows-desktop`)
- **Visual Studio 2022** with the **Desktop development with C++** workload (MSVC v143, CMake, Windows 10/11 SDK)
- *(Optional for NVIDIA CUDA bundling)*: NVIDIA GPU driver (RTX / Turing+ recommended); see `docs/CUDA_SETUP.md`.

## Variant 1: Vulkan + CPU Build (Default Lightweight Profile)

```powershell
.\scripts\enable_cuda_build.ps1 -Mode disable
flutter pub get
flutter build windows --release
```

Output runner directory:
`build\windows\x64\runner\Release\`

## Variant 2: NVIDIA CUDA 12 + Vulkan + CPU Build (~728.4 MB CUDA Sidecar)

```powershell
.\scripts\enable_cuda_build.ps1 -Mode enable
flutter pub get
flutter build windows --release
```

## CI Compilation
Both Windows x64 variants are built, zipped, and SHA-256 hashed automatically on `windows-latest` runners inside `.github/workflows/ci.yml` and `.github/workflows/release.yml`.
