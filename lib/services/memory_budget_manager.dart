import 'dart:math' as math;

import 'package:get/get.dart';
import 'package:llamadart/llamadart.dart';

import '../models/device_profile.dart';
import 'gguf_inspector.dart';

class MemoryBudgetPlan {
  final bool fits;
  final int weightsBytes;
  final int kvCacheBytes;
  final int runtimeBufferBytes;
  final int gpuOverheadBytes;
  final int appAndOsReserveBytes;
  final int estimatedTotalBytes;
  final int safeBudgetBytes;
  final int recommendedContextSize;
  final KvCacheType recommendedKvCacheType;
  final bool recommendedUseMmap;
  final String reason;

  const MemoryBudgetPlan({
    required this.fits,
    required this.weightsBytes,
    required this.kvCacheBytes,
    required this.runtimeBufferBytes,
    required this.gpuOverheadBytes,
    required this.appAndOsReserveBytes,
    required this.estimatedTotalBytes,
    required this.safeBudgetBytes,
    required this.recommendedContextSize,
    required this.recommendedKvCacheType,
    required this.recommendedUseMmap,
    required this.reason,
  });

  double get estimatedTotalGb => estimatedTotalBytes / (1024 * 1024 * 1024);
  double get safeBudgetGb => safeBudgetBytes / (1024 * 1024 * 1024);
}

class MemoryBudgetManager extends GetxService {
  MemoryBudgetPlan evaluateLlmBudget({
    required DeviceSnapshot snapshot,
    required DeviceCapabilityProfile profile,
    required int modelFileBytes,
    required int requestedContextSize,
    required GpuBackend backend,
    required int gpuLayers,
    required KvCacheType requestedKvCache,
    GgufInspectionResult? gguf,
  }) {
    final safeBudget = profile.safeInferenceMemoryBytes;
    final kvElemBytes = switch (requestedKvCache) {
      KvCacheType.f16 => 2.0,
      KvCacheType.q8_0 => 1.0,
      KvCacheType.q4_0 => 0.5,
    };

    // Estimate KV bytes per token from GGUF or safe default (128 KB/tok @ f16)
    final bytesPerTokF16 =
        gguf?.estimateKvBytesPerToken(bytesPerElement: 2.0) ?? 131072;

    // Logit/compute scratch buffer scales with vocab & batch size (Gemma 3 = 256k vocab).
    final vocab = gguf?.vocabSize ?? 128000;
    final baseRuntimeScratch =
        vocab > 200000 ? 280 * 1024 * 1024 : 180 * 1024 * 1024;
    final gpuOverhead = (backend != GpuBackend.cpu && gpuLayers > 0)
        ? 380 * 1024 * 1024
        : 0;

    int calcTotal(int ctx, double elemBytes) {
      final perTok =
          (bytesPerTokF16 * (elemBytes / 2.0)).round().clamp(4096, 2097152);
      final kv = ctx * perTok;
      return modelFileBytes + kv + baseRuntimeScratch + gpuOverhead;
    }

    var effectiveCtx = requestedContextSize.clamp(512, 8192);
    var effectiveKv = requestedKvCache;
    final modelTrainCtx = gguf?.contextLength;
    if (modelTrainCtx != null && modelTrainCtx > 0) {
      effectiveCtx = math.min(effectiveCtx, modelTrainCtx);
    }

    var totalNeeded = calcTotal(effectiveCtx, kvElemBytes);

    // Step down context and quantize KV cache automatically if initial ask exceeds safe budget.
    if (totalNeeded > safeBudget && effectiveKv == KvCacheType.f16) {
      effectiveKv = KvCacheType.q8_0;
      totalNeeded = calcTotal(effectiveCtx, 1.0);
    }
    if (totalNeeded > safeBudget && effectiveCtx > 2048) {
      effectiveCtx = 2048;
      totalNeeded = calcTotal(effectiveCtx, kvElemBytesFor(effectiveKv));
    }
    if (totalNeeded > safeBudget && effectiveCtx > 1024) {
      effectiveCtx = 1024;
      totalNeeded = calcTotal(effectiveCtx, kvElemBytesFor(effectiveKv));
    }
    if (totalNeeded > safeBudget && effectiveCtx > 512) {
      effectiveCtx = 512;
      totalNeeded = calcTotal(effectiveCtx, kvElemBytesFor(effectiveKv));
    }

    final fits = totalNeeded <= safeBudget &&
        profile.tier != DeviceTier.unsupported;

    final kvBytes =
        (effectiveCtx * (bytesPerTokF16 * (kvElemBytesFor(effectiveKv) / 2.0)))
            .round();

    // Use mmap on mobile when file fits comfortably; disable mmap if OS reports
    // high page pressure and physical headroom can hold weights directly.
    final useMmap = snapshot.sdkInt == 0 || !snapshot.isLowMemory;

    final reason = fits
        ? 'Fits safely (${_gb(totalNeeded)} needed <= ${_gb(safeBudget)} budget).'
        : 'Requires ~${_gb(totalNeeded)} working memory, exceeding safe budget (${_gb(safeBudget)}). '
            'Select a smaller quantization (1B-3B Q4_K_M) or free background apps.';

    return MemoryBudgetPlan(
      fits: fits,
      weightsBytes: modelFileBytes,
      kvCacheBytes: kvBytes,
      runtimeBufferBytes: baseRuntimeScratch,
      gpuOverheadBytes: gpuOverhead,
      appAndOsReserveBytes: profile.osReserveBytes,
      estimatedTotalBytes: totalNeeded,
      safeBudgetBytes: safeBudget,
      recommendedContextSize: effectiveCtx,
      recommendedKvCacheType: effectiveKv,
      recommendedUseMmap: useMmap,
      reason: reason,
    );
  }

  MemoryBudgetPlan evaluateDiffusionBudget({
    required DeviceSnapshot snapshot,
    required DeviceCapabilityProfile profile,
    required int totalModelBytes,
    required int width,
    required int height,
    bool hasTaesd = false,
  }) {
    final weightsExpanded = (totalModelBytes * 1.25).round();
    final vaeWork = hasTaesd ? 180 * 1024 * 1024 : 520 * 1024 * 1024;
    final latentScale = ((width * height) / (512 * 512)).clamp(0.5, 4.0);
    final runtimeBuf = (vaeWork * latentScale).round();
    final total = weightsExpanded + runtimeBuf;
    final hasDiscreteVram = profile.safeVramBytes > 0;
    final effectiveBudget = hasDiscreteVram
        ? math.max(profile.safeVramBytes, profile.safeInferenceMemoryBytes)
        : profile.safeInferenceMemoryBytes;
    final fits = total <= effectiveBudget && profile.imageRuntimeEligible;

    final maxDim = fits
        ? math.min(width, profile.maxSafeImageDimension)
        : 384;

    return MemoryBudgetPlan(
      fits: fits,
      weightsBytes: weightsExpanded,
      kvCacheBytes: 0,
      runtimeBufferBytes: runtimeBuf,
      gpuOverheadBytes: hasDiscreteVram ? (runtimeBuf ~/ 2) : 0,
      appAndOsReserveBytes: profile.osReserveBytes,
      estimatedTotalBytes: total,
      safeBudgetBytes: effectiveBudget,
      recommendedContextSize: maxDim,
      recommendedKvCacheType: KvCacheType.f16,
      recommendedUseMmap: true,
      reason: fits
          ? 'Image pipeline fits (${_gb(total)} <= ${_gb(effectiveBudget)} ${hasDiscreteVram ? "VRAM/RAM" : "safe"} budget).'
          : 'Image pipeline needs ~${_gb(total)}, exceeding safe budget (${_gb(effectiveBudget)}). Use TAESD or a smaller checkpoint.',
    );
  }

  static double kvElemBytesFor(KvCacheType t) => switch (t) {
        KvCacheType.f16 => 2.0,
        KvCacheType.q8_0 => 1.0,
        KvCacheType.q4_0 => 0.5,
      };

  static String _gb(int bytes) =>
      '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
