# Contributing to Unsensored Dev

Thank you for contributing to **Unsensored Dev** (`https://github.com/lucky-kuntal/Unsensored-Dev`), maintained by **Lucky Kuntal** (`@lucky-kuntal`).

## Licensing & CLA Note
Unsensored Dev is a **source-available, non-commercial** software project licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE) (with permissive MIT/BSD/Apache-2.0 third-party dependencies documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)). By submitting a pull request, you confirm that:
1. Your contribution is original work (or you have the right to submit it under a compatible permissive or PolyForm Noncommercial 1.0.0 license).
2. You do not introduce copyleft (GPL/AGPL/SSPL) runtime dependencies into the Flutter or native binaries.
3. No proprietary secrets, tokens, personal paths, or unauthorized third-party datasets are included.

## Engineering Standards
- **Zero Fake Features**: Never ship simulated training, fabricated benchmarks, mock GPU metrics, or dead UI buttons. Every control must map to real executed behavior or clearly surface an honest capability block.
- **No Silent Hardware Fallbacks**: If the user selects CUDA or Vulkan and initialization fails, surface an actionable error and explicit recovery option rather than silently running 10x slower on CPU without telling the user.
- **Cross-Platform Parity**: Shared logic belongs in `lib/core`, `lib/services`, `lib/design`, and `lib/features`; platform-specific APIs belong behind `lib/platform/` and `native/`.
- **Verification**:
  - Run `flutter analyze` with zero errors.
  - Run `flutter test` and add unit/widget tests for every bugfix or feature.
  - Inspect modified native code (`android/app/src/main/cpp`, `windows/runner`) for memory safety and ABI hygiene.

## Commit & Pull Request Guidelines
- Use concise imperative commit messages (e.g., `feat(studio): add tiled ESRGAN & Lanczos upscaler`, `fix(windows): probe live DXGI/NVML free VRAM`).
- Reference exact tested hardware (OS, CPU, GPU/VRAM, backend) and test output in your PR description. Never fabricate numbers for hardware you did not run on.
