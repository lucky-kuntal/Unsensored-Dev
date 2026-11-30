import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path/path.dart' as p;

import '../models/ai_job.dart';
import '../models/ai_model_info.dart';
import '../models/device_profile.dart';
import 'adaptive_performance_controller.dart';
import 'chat_storage_service.dart';
import 'content_safety_service.dart';
import 'device_capability_service.dart';
import 'gguf_inspector.dart';
import 'image_generation_service.dart';
import 'inference_recovery_service.dart';
import 'inference_scheduler.dart';
import 'log_service.dart';
import 'memory_budget_manager.dart';
import 'model_compatibility_service.dart';
import 'runtime_backend_registry.dart';
import 'thermal_guard.dart';
import 'wakelock_service.dart';

final class _MetricsObserver extends LlamaEngineObserver {
  final void Function(LlamaOperationResult result) onCompleted;

  _MetricsObserver(this.onCompleted);

  @override
  LlamaOperationObserver? onStart(LlamaOperation operation) {
    if (operation is LlamaChatOperation) {
      return _ChatMetricsOpObserver(onCompleted);
    }
    return null;
  }
}

final class _ChatMetricsOpObserver extends LlamaOperationObserver {
  final void Function(LlamaOperationResult result) onCompleted;

  _ChatMetricsOpObserver(this.onCompleted);

  @override
  void onEnd(LlamaOperationResult result) {
    onCompleted(result);
  }
}

/// Adaptive Universal GGUF LLM Engine powered by `llamadart 0.23.1`
/// (llama.cpp v1.1.0-2 with persistent CPU threadpool, quantized KV cache,
/// pre-load GGUF inspection, RAM budgeting, thermal protection, and stall recovery).
class LlmService extends GetxService {
  LlamaEngine? _engine;
  LlamaBackend? _backend;

  final isLoaded = false.obs;
  final isGenerating = false.obs;
  final loadedModelPath = ''.obs;
  final activeBackendLabel = 'None'.obs;
  final activeGpuLayers = 0.obs;
  final activeContextSize = 0.obs;
  final activeKvCacheType = 'q8_0'.obs;
  final tokensPerSecond = 0.0.obs;
  final lastGenerationTokens = 0.obs;
  final lastGenerationSpeed = 0.0.obs;
  final lastTtftMs = 0.obs;
  final lastInspection = Rxn<GgufInspectionResult>();

  // ── Loading progress tracking ──────────────────────────────
  final isLoadingModel = false.obs;
  final loadingProgress = 0.0.obs;
  final loadingStatusMsg = ''.obs;
  bool _loadingCancelled = false;

  Future<void> _activeCompletionWatchdog = Future<void>.value();
  Timer? _stallWatchdog;

  String get loadedModelFilename {
    final path = loadedModelPath.value;
    if (path.isEmpty) return '';
    return p.basename(path);
  }

  String get publicModelId {
    final filename = loadedModelFilename;
    if (filename.isEmpty) return 'local';
    final stem = filename.toLowerCase().endsWith('.gguf')
        ? filename.substring(0, filename.length - 5)
        : p.basenameWithoutExtension(filename);
    return stem
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
  }

  Future<LlmService> init() async {
    return this;
  }

  void cancelLoading() {
    _loadingCancelled = true;
  }

  /// Load a GGUF model from [path] with full validation, RAM budget check,
  /// adaptive threading, quantized KV cache, and automatic CPU fallback.
  Future<void> loadModel(String path, {int? overrideContextSize}) async {
    final log = _tryFind<LogService>();
    final storage = Get.find<ChatStorageService>();
    final scheduler = _tryFind<InferenceScheduler>();
    final deviceSvc = _tryFind<DeviceCapabilityService>();
    final budgetMgr = _tryFind<MemoryBudgetManager>();
    final perfCtrl = _tryFind<AdaptivePerformanceController>();
    final thermalGuard = _tryFind<ThermalGuard>();
    final recovery = _tryFind<InferenceRecoveryService>();
    final runtimeReg = _tryFind<RuntimeBackendRegistry>();
    final compat = _tryFind<ModelCompatibilityService>();
    final wakelockService = _tryFind<WakelockService>();

    final file = File(path);
    if (!await file.exists()) {
      log?.error('Model file not found: $path', source: 'LLM');
      throw Exception('Model file not found: $path');
    }

    // Release active diffusion engine first if loaded so we never double-allocate RAM.
    final imgService = _tryFind<ImageGenerationService>();
    if (imgService != null && imgService.isLoaded.value) {
      if (scheduler != null) {
        await scheduler.ensureExclusiveMemorySlot(
          releaseOtherEngine: () => imgService.unloadModel(),
          reason: 'Unloading active image model before loading GGUF LLM.',
        );
      } else {
        await imgService.unloadModel();
      }
    }

    final filename = p.basename(path);
    final jobId = scheduler?.beginJob(
      type: AiWorkloadType.llmLoad,
      modelId: filename,
      statusMessage: 'Inspecting GGUF header...',
    );

    _loadingCancelled = false;
    isLoadingModel.value = true;
    loadingProgress.value = 0.04;
    loadingStatusMsg.value = 'Inspecting GGUF architecture & tensors...';

    // Step 1: Fast binary GGUF inspection before allocating native C++ memory
    final inspection = await ModelFileInspector.inspectFile(path);
    lastInspection.value = inspection;
    if (!inspection.isValid) {
      _failJob(scheduler, jobId, inspection.error ?? 'Corrupt GGUF header.');
      _resetLoadingState();
      throw FormatException(inspection.error ?? 'Invalid GGUF model file.');
    }
    if (inspection.detectedKind == ModelKind.image ||
        !inspection.isSupportedLlmArchitecture &&
            inspection.architecture != 'unknown') {
      final msg =
          '${inspection.architecture} appears to be a diffusion/non-LLM checkpoint; '
          'open it in Image Studio instead.';
      _failJob(scheduler, jobId, msg);
      _resetLoadingState();
      throw FormatException(msg);
    }

    if (_engine != null || isLoaded.value) {
      loadingStatusMsg.value = 'Unloading previous model...';
      loadingProgress.value = 0.08;
      await _fullTeardown();
      await Future.delayed(const Duration(milliseconds: 200));
      if (_loadingCancelled) {
        _cancelJob(scheduler, jobId);
        _resetLoadingState();
        return;
      }
    }

    // Step 2: Live device telemetry, thermal guard & adaptive config
    final snapshot = await deviceSvc?.refreshFull();
    final profile = deviceSvc?.capabilityProfile.value;
    final thermal = thermalGuard?.evaluate(
      mode: perfCtrl?.performanceMode.value ?? PerformanceMode.auto,
    );
    if (thermal != null && thermal.shouldBlockNewHeavyWork) {
      _failJob(scheduler, jobId, thermal.message);
      _resetLoadingState();
      throw StateError(thermal.message);
    }

    final kvEnum = switch (storage.kvCacheType) {
      'f16' => KvCacheType.f16,
      'q4_0' => KvCacheType.q4_0,
      _ => KvCacheType.q8_0,
    };

    var resolved = perfCtrl?.resolveLlmConfig(
          preferredBackendOverride: storage.backendType,
          preferredContextOverride: overrideContextSize ?? storage.contextSize,
          gpuLayersOverride: storage.gpuLayers,
          kvOverride: kvEnum,
          calibratedVulkanFastest: storage.calibratedVulkanFastest,
        ) ??
        ResolvedLlmConfig(
          backend: GpuBackend.cpu,
          gpuLayers: 0,
          contextSize: storage.contextSize.clamp(512, 4096),
          kvCacheType: KvCacheType.q8_0,
          flashAttention: FlashAttention.enabled,
          decodeThreads: 4,
          batchThreads: 6,
          batchSize: 256,
          microBatchSize: 64,
          useMmap: true,
          maxResponseTokens: 1536,
          rationale: 'Default CPU fallback config',
        );

    // Step 3: Exact memory budget validation BEFORE touching native llama.cpp
    if (budgetMgr != null && snapshot != null && profile != null) {
      final budget = budgetMgr.evaluateLlmBudget(
        snapshot: snapshot,
        profile: profile,
        modelFileBytes: inspection.fileSizeBytes,
        requestedContextSize: resolved.contextSize,
        backend: resolved.backend,
        gpuLayers: resolved.gpuLayers,
        requestedKvCache: resolved.kvCacheType,
        gguf: inspection,
      );
      if (!budget.fits) {
        _failJob(scheduler, jobId, budget.reason);
        _resetLoadingState();
        throw StateError(budget.reason);
      }
      // Adopt budget-clamped safe context / KV type / mmap setting cleanly.
      if (budget.recommendedContextSize < resolved.contextSize ||
          budget.recommendedKvCacheType != resolved.kvCacheType) {
        resolved = ResolvedLlmConfig(
          backend: resolved.backend,
          gpuLayers: resolved.gpuLayers,
          contextSize: budget.recommendedContextSize,
          kvCacheType: budget.recommendedKvCacheType,
          flashAttention: resolved.flashAttention,
          decodeThreads: resolved.decodeThreads,
          batchThreads: resolved.batchThreads,
          batchSize: resolved.batchSize,
          microBatchSize: resolved.microBatchSize,
          useMmap: budget.recommendedUseMmap,
          maxResponseTokens: resolved.maxResponseTokens,
          rationale: resolved.rationale,
        );
      }
    }

    try {
      _backend = LlamaBackend();
      _engine = LlamaEngine(
        _backend!,
        observers: [_MetricsObserver(_handleOperationEnd)],
      );
    } catch (e) {
      _backend = null;
      _engine = null;
      _failJob(scheduler, jobId, 'Engine init failed: $e');
      _resetLoadingState();
      log?.error('Engine init failed: $e', source: 'LLM');
      rethrow;
    }

    Timer? progressTimer;
    try {
      final sizeGb =
          (inspection.fileSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2);
      loadingStatusMsg.value =
          'Loading ${inspection.architecture} ($sizeGb GB)...';
      loadingProgress.value = 0.14;
      if (jobId != null) {
        scheduler?.updateJob(
          jobId,
          state: AiJobState.loading,
          statusMessage: loadingStatusMsg.value,
          progress: 0.2,
        );
      }

      progressTimer =
          Timer.periodic(const Duration(milliseconds: 240), (timer) {
        if (_loadingCancelled) {
          timer.cancel();
          return;
        }
        final current = loadingProgress.value;
        if (current < 0.94) {
          loadingProgress.value = current + (0.94 - current) * 0.05;
        }
      });

      final params = _buildModelParams(resolved);
      await recovery?.markActive(
        phase: 'llm_load',
        modelId: filename,
        backend: resolved.backend.name,
      );

      log?.info(
        'Loading $filename (${inspection.architecture}/${inspection.quantizationLabel}) -> '
        '${resolved.rationale}',
        source: 'LLM',
      );

      try {
        await _engine!.setModel(
          LlamaModel(ModelSource.path(path)),
          params: params,
        );
      } catch (gpuError) {
        if (resolved.backend != GpuBackend.cpu && !_loadingCancelled) {
          if (storage.strictBackendSelection) {
            throw StateError(
              'Strict ${resolved.backend.name.toUpperCase()} backend failed to initialize: $gpuError. Disable Strict GPU Lock in Settings or switch backend.',
            );
          }
          log?.warn(
            '${resolved.backend.name} load failed ($gpuError); falling back to CPU...',
            source: 'LLM',
          );
          loadingStatusMsg.value = 'GPU init failed ($gpuError); switching to CPU...';
          await _fullTeardown();
          _backend = LlamaBackend();
          _engine = LlamaEngine(
            _backend!,
            observers: [_MetricsObserver(_handleOperationEnd)],
          );
          final cpuResolved = ResolvedLlmConfig(
            backend: GpuBackend.cpu,
            gpuLayers: 0,
            contextSize: resolved.contextSize,
            kvCacheType: resolved.kvCacheType,
            flashAttention: FlashAttention.enabled,
            decodeThreads: resolved.decodeThreads,
            batchThreads: resolved.batchThreads,
            batchSize: 256,
            microBatchSize: 64,
            useMmap: resolved.useMmap,
            maxResponseTokens: resolved.maxResponseTokens,
            rationale: 'CPU fallback after GPU failure',
          );
          await _engine!.setModel(
            LlamaModel(ModelSource.path(path)),
            params: _buildModelParams(cpuResolved),
          );
          resolved = cpuResolved;
        } else {
          rethrow;
        }
      }

      progressTimer.cancel();

      if (_loadingCancelled) {
        await _fullTeardown();
        _cancelJob(scheduler, jobId);
        _resetLoadingState();
        return;
      }

      final rawBackend = await _engine!.getBackendName();
      final actualBackend = rawBackend.trim().isEmpty
          ? resolved.backend.name.toUpperCase()
          : rawBackend;
      final actualGpuLayers = await _engine!.getResolvedGpuLayers() ?? 0;

      loadingProgress.value = 1.0;
      loadingStatusMsg.value = 'Ready ($actualBackend)';
      isLoaded.value = true;
      loadedModelPath.value = path;
      activeBackendLabel.value = actualBackend;
      activeGpuLayers.value = actualGpuLayers;
      activeContextSize.value = resolved.contextSize;
      activeKvCacheType.value = resolved.kvCacheType.name;
      runtimeReg?.recordActiveLlmRuntime(
        backendName: actualBackend,
        gpuLayers: actualGpuLayers,
      );
      compat?.markVerifiedOnCurrentDevice(filename);

      scheduler?.updateJob(
        jobId!,
        state: AiJobState.completed,
        statusMessage: 'Loaded on $actualBackend',
        progress: 1.0,
      );

      log?.info(
        'Loaded $filename cleanly on backend=$actualBackend '
        '(offloadedLayers=$actualGpuLayers, ctx=${resolved.contextSize}, kv=${resolved.kvCacheType.name})',
        source: 'LLM',
      );

      await wakelockService?.enableForInference(
        modelName: p.basenameWithoutExtension(path),
      );
      await Future.delayed(const Duration(milliseconds: 160));
    } catch (e) {
      progressTimer?.cancel();
      isLoaded.value = false;
      loadedModelPath.value = '';
      await _fullTeardown();
      _failJob(scheduler, jobId, '$e');
      log?.error('Model load failed: $e', source: 'LLM');
      rethrow;
    } finally {
      _resetLoadingState();
      await recovery?.clearActive();
    }
  }

  ModelParams _buildModelParams(ResolvedLlmConfig cfg) {
    final computeDev = switch (cfg.backend) {
      GpuBackend.cpu => ComputeDevice.cpu,
      GpuBackend.auto => ComputeDevice.auto,
      _ => ComputeDevice.gpu,
    };
    return ModelParams(
      device: computeDev,
      preferredBackend: cfg.backend,
      gpuLayers: cfg.backend == GpuBackend.cpu ? 0 : cfg.gpuLayers,
      contextSize: cfg.contextSize,
      numberOfThreads: cfg.decodeThreads,
      numberOfThreadsBatch: cfg.batchThreads,
      batchSize: cfg.batchSize,
      microBatchSize: cfg.microBatchSize,
      useMmap: cfg.useMmap,
      flashAttention: cfg.flashAttention,
      cacheTypeK: cfg.kvCacheType,
      cacheTypeV: cfg.kvCacheType,
    );
  }

  void _handleOperationEnd(LlamaOperationResult result) {
    final usage = result.usage;
    if (usage != null && usage.completionTokens > 0) {
      lastGenerationTokens.value = usage.completionTokens;
    }
  }

  void _resetLoadingState() {
    isLoadingModel.value = false;
    loadingProgress.value = 0.0;
    loadingStatusMsg.value = '';
    _loadingCancelled = false;
  }

  static final _stopPatterns = RegExp(
    r'<\|end\|>'
    r'|<\|eot_id\|>'
    r'|<\|endoftext\|>'
    r'|<\|im_end\|>'
    r'|<\|im_start\|>'
    r'|<end_of_turn>'
    r'|<start_of_turn>'
    r'|<\|assistant\|>'
    r'|<\|user\|>'
    r'|<\|system\|>'
    r'|<\|pad\|>'
    r'|</s>'
    r'|<s>'
    r'|\[INST\]'
    r'|\[/INST\]'
    r'|\[end\]',
  );

  /// Streams chat tokens using llamadart's native Jinja template engine,
  /// context window trimming, first-token stall watchdog, and TPS measurement.
  Stream<String> generate({
    required List<Map<String, String>> messages,
    String? systemPrompt,
    double temperature = 0.7,
    int? maxTokensOverride,
    int? seed,
    List<String> stopSequences = const [],
    bool jsonMode = false,
  }) async* {
    if (_engine == null || !isLoaded.value) {
      throw StateError('No model loaded. Call loadModel() first.');
    }
    if (isGenerating.value) {
      throw StateError('Another generation is already in progress.');
    }

    // Critical safety check on the newest user message.
    final lastUserText = messages
        .lastWhere((m) => m['role'] == 'user', orElse: () => const {})['content'] ??
        '';
    if (lastUserText.isNotEmpty) {
      final safety = _tryFind<ContentSafetyService>();
      final check = safety?.checkPrompt(lastUserText, isImagePrompt: false);
      if (check != null && !check.allowed) {
        throw StateError(check.blockReason ?? 'Prompt blocked by safety policy.');
      }
    }

    final thermal = _tryFind<ThermalGuard>()?.evaluate(
      mode: _tryFind<AdaptivePerformanceController>()?.performanceMode.value ??
          PerformanceMode.auto,
    );
    if (thermal != null && thermal.shouldBlockNewHeavyWork) {
      throw StateError(thermal.message);
    }

    final effectiveSystemPrompt = jsonMode
        ? '${(systemPrompt ?? '').trim()}\nReturn strictly valid RFC-8259 JSON with no markdown fences or extra commentary.'
            .trim()
        : systemPrompt?.trim();

    final rawMessages = <LlamaChatMessage>[
      if (effectiveSystemPrompt != null && effectiveSystemPrompt.isNotEmpty)
        LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text: effectiveSystemPrompt,
        ),
      for (final msg in messages)
        if ((msg['content'] ?? '').isNotEmpty)
          LlamaChatMessage.fromText(
            role: switch (msg['role']) {
              'system' => LlamaChatRole.system,
              'assistant' => LlamaChatRole.assistant,
              _ => LlamaChatRole.user,
            },
            text: msg['content']!,
          ),
    ];

    final llamaMessages = await _trimToContextBudget(rawMessages);
    final perfCfg =
        _tryFind<AdaptivePerformanceController>()?.resolveLlmConfig();
    final maxTok = maxTokensOverride ?? (perfCfg?.maxResponseTokens ?? 1536);

    final params = GenerationParams(
      temp: temperature,
      topK: 40,
      topP: 0.92,
      minP: 0.05,
      penalty: 1.08,
      maxTokens: maxTok,
      seed: seed,
      stopSequences: stopSequences,
      reusePromptPrefix: true,
      streamBatchTokenThreshold: 2,
      streamBatchByteThreshold: 48,
    );

    await for (final token in _streamEngineCreate(
      llamaMessages,
      params: params,
      cleanStops: true,
      workloadType: AiWorkloadType.llmChat,
    )) {
      yield token;
    }
  }

  /// Validates and pretty-formats JSON output produced when JSON mode is on.
  static ({bool valid, String? error, String normalized}) validateJsonOutput(
    String raw,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (valid: false, error: 'Empty response', normalized: '');
    }
    try {
      final decoded = jsonDecode(trimmed);
      return (
        valid: true,
        error: null,
        normalized: const JsonEncoder.withIndent('  ').convert(decoded),
      );
    } catch (_) {
      final objStart = trimmed.indexOf('{');
      final objEnd = trimmed.lastIndexOf('}');
      if (objStart >= 0 && objEnd > objStart) {
        try {
          final slice = trimmed.substring(objStart, objEnd + 1);
          final decoded = jsonDecode(slice);
          return (
            valid: true,
            error: null,
            normalized: const JsonEncoder.withIndent('  ').convert(decoded),
          );
        } catch (e) {
          return (valid: false, error: '$e', normalized: trimmed);
        }
      }
      return (
        valid: false,
        error: 'Response is not valid JSON.',
        normalized: trimmed,
      );
    }
  }

  /// OpenAI Local API completion entrypoint sharing the exact hardened pipeline.
  Stream<String> generateChatCompletion({
    required List<LlamaChatMessage> messages,
    GenerationParams params = const GenerationParams(),
  }) async* {
    if (_engine == null || !isLoaded.value) {
      throw StateError('No model loaded. Call loadModel() first.');
    }
    if (isGenerating.value) {
      throw StateError('Another generation is already in progress.');
    }

    final trimmed = await _trimToContextBudget(messages);
    await for (final token in _streamEngineCreate(
      trimmed,
      params: params,
      cleanStops: false,
      workloadType: AiWorkloadType.apiChat,
    )) {
      yield token;
    }
  }

  Stream<String> _streamEngineCreate(
    List<LlamaChatMessage> messages, {
    required GenerationParams params,
    required bool cleanStops,
    required AiWorkloadType workloadType,
  }) async* {
    final scheduler = _tryFind<InferenceScheduler>();
    final recovery = _tryFind<InferenceRecoveryService>();
    final log = _tryFind<LogService>();

    final jobId = scheduler?.beginJob(
      type: workloadType,
      modelId: loadedModelFilename,
      statusMessage: 'Evaluating prompt...',
    );

    isGenerating.value = true;
    tokensPerSecond.value = 0.0;
    lastTtftMs.value = 0;

    final totalWatch = Stopwatch()..start();
    final decodeWatch = Stopwatch();
    var chunkCount = 0;
    var sawFirstToken = false;
    var stalled = false;

    await recovery?.markActive(
      phase: 'llm_generate',
      modelId: loadedModelFilename,
      backend: activeBackendLabel.value,
    );

    void armStallTimer(Duration limit) {
      _stallWatchdog?.cancel();
      _stallWatchdog = Timer(limit, () {
        if (isGenerating.value) {
          stalled = true;
          log?.warn(
            'Generation watchdog triggered after ${limit.inSeconds}s without token output (${activeBackendLabel.value}).',
            source: 'Watchdog',
          );
          _engine?.cancelGeneration();
        }
      });
    }

    armStallTimer(const Duration(seconds: 95));

    try {
      await for (final chunk in _engine!.create(
        messages,
        params: params,
        toolChoice: ToolChoice.none,
      )) {
        if (stalled) break;
        final choice = chunk.choices.isNotEmpty ? chunk.choices.first : null;
        final raw = choice?.delta.content;
        if (raw == null || raw.isEmpty) continue;

        final out = cleanStops ? raw.replaceAll(_stopPatterns, '') : raw;
        if (out.isEmpty) continue;

        if (!sawFirstToken) {
          sawFirstToken = true;
          lastTtftMs.value = totalWatch.elapsedMilliseconds;
          decodeWatch.start();
          if (jobId != null) {
            scheduler?.updateJob(
              jobId,
              state: AiJobState.running,
              statusMessage: 'Streaming (${activeBackendLabel.value})...',
            );
          }
        }
        armStallTimer(const Duration(seconds: 35));

        chunkCount += 1;
        final approxTokens =
            mathMaxInt(chunkCount, (out.length / 4).ceil());
        final decSec = decodeWatch.elapsedMilliseconds / 1000.0;
        if (decSec > 0.05) {
          tokensPerSecond.value =
              (chunkCount * 1.5) / decSec; // smoothed live rate until final count
          if (approxTokens > 0 && lastGenerationTokens.value > chunkCount) {
            tokensPerSecond.value = lastGenerationTokens.value / decSec;
          }
        }
        yield out;
      }

      if (stalled && !sawFirstToken) {
        log?.error(
          'Model produced 0 tokens before watchdog timeout on ${activeBackendLabel.value}. '
          'If using Vulkan, switch to CPU in Settings or run Calibration.',
          source: 'Watchdog',
        );
        throw TimeoutException(
          'No tokens emitted within 95s on ${activeBackendLabel.value}. '
          'Try CPU mode or a smaller context.',
        );
      }

      final decSec = decodeWatch.elapsedMilliseconds / 1000.0;
      if (decSec > 0 && lastGenerationTokens.value > 0) {
        lastGenerationSpeed.value = lastGenerationTokens.value / decSec;
        tokensPerSecond.value = lastGenerationSpeed.value;
      } else if (totalWatch.elapsedMilliseconds > 0) {
        lastGenerationSpeed.value =
            chunkCount / (totalWatch.elapsedMilliseconds / 1000.0);
        tokensPerSecond.value = lastGenerationSpeed.value;
      }

      if (jobId != null) {
        scheduler?.updateJob(
          jobId,
          state: AiJobState.completed,
          statusMessage:
              '${lastGenerationTokens.value} tok @ ${lastGenerationSpeed.value.toStringAsFixed(1)} t/s',
          progress: 1.0,
        );
      }
    } catch (e) {
      if (jobId != null) {
        scheduler?.updateJob(
          jobId,
          state: AiJobState.failed,
          statusMessage: 'Generation failed',
          errorMessage: '$e',
        );
      }
      rethrow;
    } finally {
      _stallWatchdog?.cancel();
      _stallWatchdog = null;
      totalWatch.stop();
      decodeWatch.stop();
      isGenerating.value = false;
      await recovery?.clearActive();
      _activeCompletionWatchdog = Future<void>.value();
    }
  }

  /// Drops oldest non-system conversation turns cleanly so history always fits
  /// inside `activeContextSize` without overflowing prompt ingestion.
  Future<List<LlamaChatMessage>> _trimToContextBudget(
    List<LlamaChatMessage> messages,
  ) async {
    final ctx = activeContextSize.value > 0 ? activeContextSize.value : 2048;
    final budget = (ctx * 0.72).round();
    if (messages.length <= 2) return messages;

    final systemMsgs =
        messages.where((m) => m.role == LlamaChatRole.system).toList();
    final convo =
        messages.where((m) => m.role != LlamaChatRole.system).toList();

    while (convo.length > 1) {
      final totalChars = [
        ...systemMsgs,
        ...convo,
      ].fold<int>(0, (acc, m) => acc + m.content.length);
      final estToks = (totalChars / 3.4).ceil();
      if (estToks <= budget) break;
      convo.removeAt(0);
    }

    return [...systemMsgs, ...convo];
  }

  Future<int> countTokens(String text) async {
    if (_engine == null || !isLoaded.value) return 0;
    try {
      return await _engine!.getTokenCount(text);
    } catch (_) {
      return (text.length / 4).ceil();
    }
  }

  Future<void> stopGeneration() async {
    _stallWatchdog?.cancel();
    _engine?.cancelGeneration();
    isGenerating.value = false;
    final scheduler = _tryFind<InferenceScheduler>();
    if (scheduler != null && scheduler.isBusy) {
      scheduler.resetToIdle();
    }
    await _activeCompletionWatchdog;
  }

  Future<void> _fullTeardown() async {
    _stallWatchdog?.cancel();
    if (_engine != null) {
      try {
        await _engine!.dispose();
      } catch (_) {}
      _engine = null;
    }
    _backend = null;
    isLoaded.value = false;
    loadedModelPath.value = '';
    activeBackendLabel.value = 'None';
    activeGpuLayers.value = 0;
    tokensPerSecond.value = 0.0;
    _tryFind<RuntimeBackendRegistry>()?.clearActiveLlmRuntime();
  }

  Future<void> unloadModel() async {
    await _fullTeardown();
    try {
      final wakelockService = Get.find<WakelockService>();
      await wakelockService.disable();
    } catch (_) {}
  }

  T? _tryFind<T>() {
    try {
      return Get.find<T>();
    } catch (_) {
      return null;
    }
  }

  void _failJob(InferenceScheduler? scheduler, String? id, String error) {
    if (scheduler != null && id != null) {
      scheduler.updateJob(
        id,
        state: AiJobState.failed,
        statusMessage: error,
        errorMessage: error,
      );
    }
  }

  void _cancelJob(InferenceScheduler? scheduler, String? id) {
    if (scheduler != null && id != null) {
      scheduler.updateJob(
        id,
        state: AiJobState.cancelled,
        statusMessage: 'Cancelled',
      );
    }
  }

  static int mathMaxInt(int a, int b) => a > b ? a : b;

  @override
  void onClose() {
    unawaited(_fullTeardown());
    super.onClose();
  }
}
