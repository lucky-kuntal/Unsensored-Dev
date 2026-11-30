import 'dart:io';

import 'package:get/get.dart';
import 'package:llamadart/llamadart.dart';

import '../models/device_profile.dart';
import '../platform/windows_native_bridge.dart';
import 'device_capability_service.dart';

class RuntimeBackendStatus {
  final String id;
  final String displayName;
  final bool available;
  final bool recommended;
  final String note;

  const RuntimeBackendStatus({
    required this.id,
    required this.displayName,
    required this.available,
    required this.recommended,
    required this.note,
  });
}

/// Probes and exposes genuine available native runtimes (llama.cpp + stable-diffusion.cpp)
/// and tracks which backend is *actually* executing at runtime.
class RuntimeBackendRegistry extends GetxService {
  final DeviceCapabilityService _device = Get.find<DeviceCapabilityService>();

  final imageCapabilities = Rxn<ImageGenerationCapabilities>();
  final activeLlmBackend = 'None'.obs;
  final activeLlmGpuLayers = 0.obs;
  final activeImageBackend = 'Unloaded'.obs;
  final llmBackends = <RuntimeBackendStatus>[].obs;

  Future<RuntimeBackendRegistry> init() async {
    refreshLlmBackends();
    await refreshImageCapabilities();
    return this;
  }

  void refreshLlmBackends() {
    final s = _device.snapshot.value;
    final cap = _device.capabilityProfile.value;
    final isDesktop = !Platform.isAndroid;
    final hasCudaDll =
        isDesktop && WindowsNativeBridge.instance.hasCudaBackendDll;
    final hasCudaDriver = s?.hasCuda ?? false;
    final entries = <RuntimeBackendStatus>[
      if (isDesktop && hasCudaDriver)
        RuntimeBackendStatus(
          id: 'cuda',
          displayName: 'NVIDIA CUDA (${s?.cudaDriverVersion ?? "Driver Ready"})',
          available: hasCudaDll,
          recommended: hasCudaDll,
          note: hasCudaDll
              ? '${s?.gpuRenderer ?? "NVIDIA GPU"}${s?.cudaComputeCapability != null ? " • CC ${s!.cudaComputeCapability}" : ""} • ${(s?.dedicatedVramFreeGb ?? 0).toStringAsFixed(1)}/${(s?.dedicatedVramTotalGb ?? 0).toStringAsFixed(1)} GB VRAM free • ggml-cuda.dll ready.'
              : '${s?.gpuRenderer ?? "NVIDIA GPU"} driver detected, but ggml-cuda.dll sidecar is not bundled in this Vulkan build. Use Vulkan GPU now or enable CUDA build in scripts/enable_cuda_build.ps1.',
        ),
      RuntimeBackendStatus(
        id: 'cpu',
        displayName: Platform.isAndroid
            ? 'ARM64 CPU (NEON / Persistent Pool)'
            : 'Desktop x64 CPU (AVX2 Threadpool)',
        available: true,
        recommended: isDesktop
            ? (!hasCudaDll && cap?.allowVulkanByDefault != true)
            : cap?.allowVulkanByDefault != true,
        note: Platform.isAndroid
            ? (s != null && s.hasDotProd
                ? 'DotProd${s.hasI8mm ? " + I8MM" : ""} + persistent threadpool enabled.'
                : 'Verified baseline CPU backend.')
            : 'Host multi-core CPU fallback (${s?.cpuCoreCount ?? Platform.numberOfProcessors} threads).',
      ),
    ];

    if (Platform.isAndroid) {
      final hasVk = s?.hasVulkan ?? false;
      final isUnsafe = cap?.gpuSafety == GpuDriverSafety.unsafeDriver;
      final isCaution = cap?.gpuSafety == GpuDriverSafety.cautionUnified;
      entries.add(
        RuntimeBackendStatus(
          id: 'vulkan',
          displayName: 'Vulkan GPU Compute',
          available: hasVk && !isUnsafe,
          recommended: cap?.allowVulkanByDefault == true,
          note: isUnsafe
              ? cap!.gpuSafetyReason
              : isCaution
                  ? 'Available for calibration; disabled by default on Mali unified RAM.'
                  : hasVk
                      ? 'Vulkan hardware compute reported.'
                      : 'Vulkan feature not reported.',
        ),
      );
      entries.add(
        RuntimeBackendStatus(
          id: 'opencl',
          displayName: 'OpenCL GPU Compute',
          available: (s?.hasOpenClLibrary ?? false) &&
              !(s?.gpuRenderer.toLowerCase().contains('mali') ?? false),
          recommended: false,
          note: (s?.hasOpenClLibrary ?? false)
              ? 'Adreno OpenCL path only; Mali uses CPU or experimental Vulkan.'
              : 'No vendor libOpenCL.so detected.',
        ),
      );
    } else {
      final hasVk = s?.hasVulkan ?? false;
      entries.add(
        RuntimeBackendStatus(
          id: 'vulkan',
          displayName: 'Vulkan GPU Compute',
          available: hasVk,
          recommended: hasVk && !hasCudaDll,
          note: hasVk
              ? 'Desktop Vulkan compute runtime (${s?.gpuRenderer ?? "GPU"} • ${(s?.dedicatedVramFreeGb ?? 0).toStringAsFixed(1)} GB VRAM free).'
              : 'vulkan-1.dll not detected on host.',
        ),
      );
    }

    llmBackends.assignAll(entries);
  }

  Future<ImageGenerationCapabilities> refreshImageCapabilities() async {
    try {
      final caps = await ImageGenerationEngine.checkRuntime();
      imageCapabilities.value = caps;
      return caps;
    } catch (e) {
      final fallback = ImageGenerationCapabilities(
        isSupported: false,
        unsupportedReason: 'Image runtime check failed: $e',
      );
      imageCapabilities.value = fallback;
      return fallback;
    }
  }

  void recordActiveLlmRuntime({
    required String? backendName,
    required int? gpuLayers,
  }) {
    final resolved = (backendName ?? '').trim();
    activeLlmBackend.value = resolved.isEmpty ? 'CPU' : resolved;
    activeLlmGpuLayers.value = gpuLayers ?? 0;
  }

  void clearActiveLlmRuntime() {
    activeLlmBackend.value = 'None';
    activeLlmGpuLayers.value = 0;
  }

  void recordActiveImageRuntime(String? backendName) {
    final resolved = (backendName ?? '').trim();
    activeImageBackend.value = resolved.isEmpty ? 'CPU' : resolved;
  }

  void clearActiveImageRuntime() {
    activeImageBackend.value = 'Unloaded';
  }
}
