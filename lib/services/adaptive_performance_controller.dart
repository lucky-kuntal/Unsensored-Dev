import 'dart:io';
import 'dart:math' as math;

import 'package:get/get.dart';
import 'package:llamadart/llamadart.dart';

import '../models/device_profile.dart';
import '../platform/windows_native_bridge.dart';
import 'chat_storage_service.dart';
import 'device_capability_service.dart';
import 'thermal_guard.dart';

class ResolvedLlmConfig {
  final GpuBackend backend;
  final int gpuLayers;
  final int contextSize;
  final KvCacheType kvCacheType;
  final FlashAttention flashAttention;
  final int decodeThreads;
  final int batchThreads;
  final int batchSize;
  final int microBatchSize;
  final bool useMmap;
  final int maxResponseTokens;
  final String rationale;

  const ResolvedLlmConfig({
    required this.backend,
    required this.gpuLayers,
    required this.contextSize,
    required this.kvCacheType,
    required this.flashAttention,
    required this.decodeThreads,
    required this.batchThreads,
    required this.batchSize,
    required this.microBatchSize,
    required this.useMmap,
    required this.maxResponseTokens,
    required this.rationale,
  });
}

class ResolvedImageConfig {
  final ComputeDevice device;
  final int threads;
  final int width;
  final int height;
  final int steps;
  final double cfgScale;
  final bool flashAttention;
  final bool? vaeDirectConvolution;
  final bool useVaeTiling;

  const ResolvedImageConfig({
    required this.device,
    required this.threads,
    required this.width,
    required this.height,
    required this.steps,
    required this.cfgScale,
    required this.flashAttention,
    required this.vaeDirectConvolution,
    required this.useVaeTiling,
  });
}

/// Translates Performance Mode + Device Capability + Thermal State into
/// concrete native execution parameters for both LLM and Diffusion runtimes.
class AdaptivePerformanceController extends GetxService {
  final performanceMode = PerformanceMode.auto.obs;

  final DeviceCapabilityService _device = Get.find<DeviceCapabilityService>();
  final ThermalGuard _thermal = Get.find<ThermalGuard>();

  Future<AdaptivePerformanceController> init() async {
    try {
      final storage = Get.find<ChatStorageService>();
      performanceMode.value = _parseMode(storage.performanceMode);
    } catch (_) {}
    return this;
  }

  void setMode(PerformanceMode mode) {
    performanceMode.value = mode;
    try {
      final storage = Get.find<ChatStorageService>();
      storage.performanceMode = mode.name;
      // Sync user-visible knobs dynamically unless manually customized during session
      final cap = _device.capabilityProfile.value;
      if (cap != null) {
        final cfg = resolveLlmConfig();
        storage.contextSize = cfg.contextSize;
      }
    } catch (_) {}
  }

  ResolvedLlmConfig resolveLlmConfig({
    String? preferredBackendOverride,
    int? preferredContextOverride,
    int? gpuLayersOverride,
    KvCacheType? kvOverride,
    bool? calibratedVulkanFastest,
  }) {
    final s = _device.snapshot.value;
    final mode = performanceMode.value;
    final cap = s != null
        ? DeviceCapabilityService.classify(
            s,
            pressure: _device.memoryPressure.value,
            mode: mode,
          )
        : null;
    final thermal = _thermal.evaluate(mode: mode);

    final cores = s?.cpuCoreCount ?? 8;
    var decodeThreads = cap?.recommendedDecodeThreads ?? math.min(4, cores);
    decodeThreads = math.min(decodeThreads, thermal.maxThreads).clamp(1, 8);

    var batchThreads = cap?.recommendedBatchThreads ?? math.min(6, cores);
    if (mode == PerformanceMode.eco ||
        thermal.action == ThermalAction.cooldownPause) {
      batchThreads = decodeThreads;
    } else if (mode == PerformanceMode.performance &&
        thermal.action == ThermalAction.nominal) {
      batchThreads = math.min(cores, math.max(decodeThreads + 2, 6));
    }

    // Backend policy: on Android Mali/Adreno/PowerVR, CPU + persistent threadpool
    // is the verified fast & safe baseline. Only use Vulkan when explicitly requested
    // OR proven faster & stable via local calibration benchmark.
    var backend = GpuBackend.cpu;
    final isDesktop = (s?.sdkInt ?? 0) <= 0 && !Platform.isAndroid;
    final hasCudaReady =
        isDesktop && (s?.hasCuda ?? false) && WindowsNativeBridge.instance.hasCudaBackendDll;
    final requestedStr = (preferredBackendOverride ?? 'auto').toLowerCase();
    if (requestedStr == 'cuda') {
      backend = hasCudaReady
          ? GpuBackend.cuda
          : (cap?.allowVulkanByDefault == true ? GpuBackend.vulkan : GpuBackend.cpu);
    } else if (requestedStr == 'vulkan') {
      if (cap?.gpuSafety == GpuDriverSafety.unsafeDriver) {
        backend = GpuBackend.cpu;
      } else {
        backend = GpuBackend.vulkan;
      }
    } else if (requestedStr == 'opencl') {
      backend = (s?.hasOpenClLibrary ?? false) &&
              !(s?.gpuRenderer.toLowerCase().contains('mali') ?? false)
          ? GpuBackend.opencl
          : GpuBackend.cpu;
    } else if (requestedStr == 'auto') {
      if (hasCudaReady && mode != PerformanceMode.eco) {
        backend = GpuBackend.cuda;
      } else if (calibratedVulkanFastest == true &&
          cap?.gpuSafety != GpuDriverSafety.unsafeDriver &&
          mode != PerformanceMode.eco) {
        backend = GpuBackend.vulkan;
      } else if (cap?.allowVulkanByDefault == true &&
          mode != PerformanceMode.eco) {
        backend = GpuBackend.vulkan;
      } else {
        backend = GpuBackend.cpu;
      }
    }

    final requestedGpuLayers = gpuLayersOverride ?? 0;
    final gpuLayers = backend == GpuBackend.cpu
        ? 0
        : (requestedGpuLayers > 0 ? requestedGpuLayers : ModelParams.maxGpuLayers);

    // Quantized KV cache cuts context RAM in half and works best with FlashAttention.
    var kvType = kvOverride ??
        switch (mode) {
          PerformanceMode.eco => KvCacheType.q4_0,
          PerformanceMode.balanced => KvCacheType.q8_0,
          PerformanceMode.performance => KvCacheType.q8_0,
          PerformanceMode.auto =>
            (s != null && s.physicalRamGb <= 8.5)
                ? KvCacheType.q4_0
                : KvCacheType.q8_0,
        };
    final flashAttn =
        backend == GpuBackend.vulkan && (s?.sdkInt ?? 0) > 0
            ? FlashAttention.disabled
            : FlashAttention.enabled;
    if (flashAttn == FlashAttention.disabled && kvType != KvCacheType.f16) {
      // llamadart 0.23.1 requires flashAttention != disabled for non-F16 KV.
      kvType = KvCacheType.f16;
    }

    final baseCtx = cap?.recommendedContextSize ?? 2048;
    var ctx = preferredContextOverride ??
        switch (mode) {
          PerformanceMode.eco => math.min(baseCtx, 1024),
          PerformanceMode.balanced => math.min(baseCtx, 2048),
          PerformanceMode.performance => math.min(math.max(baseCtx, 2048), 4096),
          PerformanceMode.auto => math.min(baseCtx, 2048),
        };
    ctx = ctx.clamp(512, 8192);

    // Crucial fix for mobile CPU/Mali latency:
    // Use moderate batches (256/64) instead of huge 512/256 which stalls prefill;
    // on Android Vulkan leave microBatch=0 so llamadart's 8-token Mali cap applies!
    final int batchSize;
    final int microBatchSize;
    if (backend == GpuBackend.vulkan && (s?.sdkInt ?? 0) > 0) {
      batchSize = 128;
      microBatchSize = 0; // lets llamadart apply proven 8-tok Mali fast path
    } else {
      batchSize = switch (mode) {
        PerformanceMode.eco => 128,
        PerformanceMode.balanced => 256,
        PerformanceMode.performance => 512,
        PerformanceMode.auto => 256,
      };
      microBatchSize = switch (mode) {
        PerformanceMode.eco => 32,
        PerformanceMode.balanced => 64,
        PerformanceMode.performance => 128,
        PerformanceMode.auto => 64,
      };
    }

    final maxTokens = switch (mode) {
      PerformanceMode.eco => 768,
      PerformanceMode.balanced => 1536,
      PerformanceMode.performance => 2048,
      PerformanceMode.auto => 1536,
    };

    final useMmap = s == null || !s.isLowMemory;

    return ResolvedLlmConfig(
      backend: backend,
      gpuLayers: gpuLayers,
      contextSize: ctx,
      kvCacheType: kvType,
      flashAttention: flashAttn,
      decodeThreads: decodeThreads,
      batchThreads: batchThreads,
      batchSize: batchSize,
      microBatchSize: microBatchSize,
      useMmap: useMmap,
      maxResponseTokens: maxTokens,
      rationale:
          '${mode.name.toUpperCase()} · ${backend.name.toUpperCase()} · '
          '$decodeThreads/$batchThreads threads · ctx $ctx · kv ${kvType.name}',
    );
  }

  ResolvedImageConfig resolveImageConfig({
    required int requestedWidth,
    required int requestedHeight,
    required int requestedSteps,
    required double requestedCfg,
    bool isDistilled = false,
  }) {
    final s = _device.snapshot.value;
    final mode = performanceMode.value;
    final thermal = _thermal.evaluate(mode: mode);
    final cap = _device.capabilityProfile.value;

    final maxDim = math.min(
      cap?.maxSafeImageDimension ?? 512,
      thermal.maxImageDimension,
    );

    int snapDim(int d) =>
        (d.clamp(256, maxDim) ~/ 64 * 64).clamp(256, maxDim);

    final w = snapDim(requestedWidth);
    final h = snapDim(requestedHeight);
    final maxSteps = isDistilled ? 8 : thermal.maxImageSteps;
    final steps = requestedSteps.clamp(1, maxSteps);
    final threads = math.min(
      s?.performanceCoreCount ?? 4,
      thermal.maxThreads,
    ).clamp(1, 6);

    final isDesktop = (s?.sdkInt ?? 0) <= 0 && !Platform.isAndroid;
    final useDesktopVulkanGpu = isDesktop &&
        (s?.hasVulkan ?? false) &&
        mode != PerformanceMode.eco;

    // On Android arm64, stable-diffusion-native uses CPU (dotprod/fp16).
    // On desktop Windows/Linux with Vulkan GPU, select ComputeDevice.gpu for
    // hardware acceleration; fallback to CPU only when Vulkan is unavailable.
    return ResolvedImageConfig(
      device: useDesktopVulkanGpu ? ComputeDevice.gpu : ComputeDevice.cpu,
      threads: isDesktop
          ? (s?.cpuCoreCount ?? 8).clamp(4, 12)
          : threads,
      width: w,
      height: h,
      steps: steps,
      cfgScale: requestedCfg,
      flashAttention: true,
      vaeDirectConvolution: null,
      useVaeTiling: !useDesktopVulkanGpu &&
          (w > 512 || h > 512 || (s != null && s.physicalRamGb < 10)),
    );
  }

  static PerformanceMode _parseMode(String raw) {
    return PerformanceMode.values.firstWhere(
      (m) => m.name == raw.toLowerCase(),
      orElse: () => PerformanceMode.auto,
    );
  }
}
