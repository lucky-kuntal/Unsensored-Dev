import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../features/studio/image_enhance_service.dart';
import '../features/studio/lora_manager_service.dart';
import '../models/ai_job.dart';
import '../models/ai_model_info.dart';
import '../models/generated_image_record.dart';
import '../platform/native_diffusion_bridge.dart';
import 'adaptive_performance_controller.dart';
import 'chat_storage_service.dart';
import 'content_safety_service.dart';
import 'device_capability_service.dart';
import 'gguf_inspector.dart';
import 'inference_recovery_service.dart';
import 'inference_scheduler.dart';
import 'llm_service.dart';
import 'log_service.dart';
import 'memory_budget_manager.dart';
import 'model_manager.dart';
import 'runtime_backend_registry.dart';
import 'thermal_guard.dart';
import 'wakelock_service.dart';

abstract interface class DiffusionBackendAdapter {
  String get adapterName;
  Future<ImageGenerationCapabilities> checkCapabilities();
  Future<void> loadCheckpoint({
    required AiModelInfo model,
    required String checkpointPath,
    required List<String> componentPaths,
    required ResolvedImageConfig config,
  });
  Future<ImageGenerationResult> generate({
    required String prompt,
    required String negativePrompt,
    required int width,
    required int height,
    required int steps,
    required double cfgScale,
    int? seed,
    ImageGenerationSampler? sampler,
    ImageGenerationScheduler? scheduler,
    required bool useVaeTiling,
    required void Function(ImageGenerationProgressEvent event) onProgress,
  });
  void cancelGeneration();
  Future<void> unload();
  bool get isLoaded;
  ImageGenerationCapabilities? get loadedCapabilities;
}

class StableDiffusionCppAdapter implements DiffusionBackendAdapter {
  ImageGenerationEngine? _engine;
  ImageGenerationCapabilities? _caps;
  ImageGenerationTask? _activeTask;

  @override
  String get adapterName => 'stable-diffusion.cpp';

  @override
  bool get isLoaded => _engine != null;

  @override
  ImageGenerationCapabilities? get loadedCapabilities => _caps;

  @override
  Future<ImageGenerationCapabilities> checkCapabilities() =>
      ImageGenerationEngine.checkRuntime();

  @override
  Future<void> loadCheckpoint({
    required AiModelInfo model,
    required String checkpointPath,
    required List<String> componentPaths,
    required ResolvedImageConfig config,
  }) async {
    await unload();
    final sdModel = ImageGenerationModel(
      ModelSource.path(checkpointPath),
      components: [
        for (final path in componentPaths)
          ImageModelComponent.auto(ModelSource.path(path)),
      ],
    );
    _engine = await ImageGenerationEngine.load(
      sdModel,
      params: ImageModelParams(
        device: config.device,
        threads: config.threads,
        checkMemory: true,
        flashAttention: config.flashAttention,
        vaeDirectConvolution: config.vaeDirectConvolution,
      ),
    );
    _caps = await _engine!.capabilities;
  }

  @override
  Future<ImageGenerationResult> generate({
    required String prompt,
    required String negativePrompt,
    required int width,
    required int height,
    required int steps,
    required double cfgScale,
    int? seed,
    ImageGenerationSampler? sampler,
    ImageGenerationScheduler? scheduler,
    required bool useVaeTiling,
    required void Function(ImageGenerationProgressEvent event) onProgress,
  }) async {
    final engine = _engine;
    if (engine == null) {
      throw StateError('No image model loaded.');
    }
    // Use TiledImageGenerationRequest when VAE tiling is requested;
    // fall back cleanly to standard ImageGenerationRequest if recipe declines it.
    ImageGenerationTask task;
    if (useVaeTiling) {
      try {
        task = await engine.generate(
          TiledImageGenerationRequest(
            prompt: prompt,
            negativePrompt: negativePrompt,
            width: width,
            height: height,
            steps: steps,
            guidanceScale: cfgScale,
            seed: seed,
            sampler: sampler,
            scheduler: scheduler,
            vaeTiling: const ImageVaeTiling(tileWidth: 256, tileHeight: 256),
          ),
        );
      } on LlamaUnsupportedException {
        task = await engine.generate(
          ImageGenerationRequest(
            prompt: prompt,
            negativePrompt: negativePrompt,
            width: width,
            height: height,
            steps: steps,
            guidanceScale: cfgScale,
            seed: seed,
            sampler: sampler,
            scheduler: scheduler,
          ),
        );
      }
    } else {
      task = await engine.generate(
        ImageGenerationRequest(
          prompt: prompt,
          negativePrompt: negativePrompt,
          width: width,
          height: height,
          steps: steps,
          guidanceScale: cfgScale,
          seed: seed,
          sampler: sampler,
          scheduler: scheduler,
        ),
      );
    }

    _activeTask = task;
    final sub = task.events.listen((event) {
      if (event is ImageGenerationProgressEvent) {
        onProgress(event);
      }
    });
    try {
      return await task.result;
    } finally {
      await sub.cancel();
      if (identical(_activeTask, task)) {
        _activeTask = null;
      }
    }
  }

  @override
  void cancelGeneration() {
    _activeTask?.cancel();
  }

  @override
  Future<void> unload() async {
    _activeTask?.cancel();
    _activeTask = null;
    final engine = _engine;
    _engine = null;
    _caps = null;
    if (engine != null) {
      try {
        await engine.dispose();
      } catch (_) {}
    }
  }
}

/// Manages offline diffusion checkpoints, execution, progress streaming,
/// local gallery persistence, and sharing.
class ImageGenerationService extends GetxService {
  static const _historyBoxName = 'generated_images';
  static const _historyKey = 'records_v1';

  final DiffusionBackendAdapter _adapter = StableDiffusionCppAdapter();

  final runtimeCaps = Rxn<ImageGenerationCapabilities>();
  final loadedCapabilities = Rxn<ImageGenerationCapabilities>();
  final isLoaded = false.obs;
  final isLoadingModel = false.obs;
  final isGenerating = false.obs;
  final loadedModelId = ''.obs;
  final loadedModelName = ''.obs;
  final loadedCheckpointPath = ''.obs;
  final progressFraction = 0.0.obs;
  final statusMessage = 'Idle'.obs;
  final currentStep = 0.obs;
  final totalSteps = 0.obs;
  final history = <GeneratedImageRecord>[].obs;

  String _outputDir = '';
  Box? _historyBox;

  Future<ImageGenerationService> init() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      _outputDir = p.join(docs.path, 'generated_images');
      final dir = Directory(_outputDir);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _historyBox = await Hive.openBox(_historyBoxName);
      _loadHistory();
      runtimeCaps.value = await _adapter.checkCapabilities();
    } catch (e) {
      try {
        Get.find<LogService>().warn(
          'ImageGenerationService init probe warning: $e',
          source: 'ImageGen',
        );
      } catch (_) {}
    }
    return this;
  }

  void _loadHistory() {
    final box = _historyBox;
    if (box == null) return;
    final raw = box.get(_historyKey);
    if (raw is! String || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      history.assignAll(
        list
            .whereType<Map<String, dynamic>>()
            .map(GeneratedImageRecord.fromJson)
            .where((r) => File(r.filePath).existsSync())
            .toList(),
      );
    } catch (_) {}
  }

  void _saveHistory() {
    final box = _historyBox;
    if (box == null) return;
    try {
      box.put(
        _historyKey,
        jsonEncode(history.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> loadModel({
    required AiModelInfo model,
    required String checkpointPath,
    List<String> componentPaths = const [],
  }) async {
    final scheduler = Get.find<InferenceScheduler>();
    final deviceSvc = Get.find<DeviceCapabilityService>();
    final budgetMgr = Get.find<MemoryBudgetManager>();
    final perfCtrl = Get.find<AdaptivePerformanceController>();
    final thermalGuard = Get.find<ThermalGuard>();
    final recovery = Get.find<InferenceRecoveryService>();
    final runtimeReg = Get.find<RuntimeBackendRegistry>();
    final log = Get.find<LogService>();

    final caps = runtimeCaps.value ?? await _adapter.checkCapabilities();
    runtimeCaps.value = caps;
    if (!caps.isSupported) {
      throw LlamaUnsupportedException(
        caps.unsupportedReason ?? 'Image runtime unavailable on this device.',
      );
    }

    final thermal = thermalGuard.evaluate(mode: perfCtrl.performanceMode.value);
    if (thermal.shouldBlockNewHeavyWork) {
      throw StateError(thermal.message);
    }

    // Ensure LLM is unloaded cleanly before allocating diffusion tensors.
    try {
      final llm = Get.find<LlmService>();
      if (llm.isLoaded.value) {
        await scheduler.ensureExclusiveMemorySlot(
          releaseOtherEngine: () => llm.unloadModel(),
          reason:
              'Unloading active LLM before loading ${model.name} for image generation.',
        );
      }
    } catch (_) {}

    final snap = await deviceSvc.refreshFull();
    final prof = deviceSvc.capabilityProfile.value!;
    final inspect = await ModelFileInspector.inspectFile(checkpointPath);
    if (!inspect.isValid) {
      throw FormatException(inspect.error ?? 'Corrupt image checkpoint file.');
    }

    var totalBytes = inspect.fileSizeBytes;
    for (final cPath in componentPaths) {
      final f = File(cPath);
      if (await f.exists()) {
        totalBytes += await f.length();
      }
    }

    final imgCfg = perfCtrl.resolveImageConfig(
      requestedWidth: model.defaultWidth ?? 512,
      requestedHeight: model.defaultHeight ?? 512,
      requestedSteps: model.defaultSteps ?? 4,
      requestedCfg: model.defaultCfgScale ?? 1.5,
      isDistilled: model.isDistilled,
    );

    final budget = budgetMgr.evaluateDiffusionBudget(
      snapshot: snap,
      profile: prof,
      totalModelBytes: totalBytes,
      width: imgCfg.width,
      height: imgCfg.height,
      hasTaesd: componentPaths.any(
        (c) => p.basename(c).toLowerCase().contains('taesd'),
      ),
    );
    if (!budget.fits) {
      throw StateError(budget.reason);
    }

    final jobId = scheduler.beginJob(
      type: AiWorkloadType.imageLoad,
      modelId: model.id,
      statusMessage: 'Loading ${model.name}...',
    );

    isLoadingModel.value = true;
    statusMessage.value = 'Validating & loading weights...';
    progressFraction.value = 0.05;

    await recovery.markActive(
      phase: 'image_load',
      modelId: model.id,
      backend: 'stable_diffusion_cpu',
    );

    try {
      scheduler.updateJob(
        jobId,
        state: AiJobState.loading,
        statusMessage: 'Loading ${model.name}...',
        progress: 0.25,
      );
      await _adapter.loadCheckpoint(
        model: model,
        checkpointPath: checkpointPath,
        componentPaths: componentPaths,
        config: imgCfg,
      );

      loadedCapabilities.value = _adapter.loadedCapabilities;
      isLoaded.value = true;
      loadedModelId.value = model.id;
      loadedModelName.value = model.name;
      loadedCheckpointPath.value = checkpointPath;
      try {
        Get.find<ChatStorageService>().lastImageModelId = model.id;
      } catch (_) {}
      runtimeReg.recordActiveImageRuntime(
        _adapter.loadedCapabilities?.backendName ?? 'CPU',
      );
      scheduler.updateJob(
        jobId,
        state: AiJobState.completed,
        statusMessage: '${model.name} ready',
        progress: 1.0,
      );
      log.info(
        'Loaded diffusion model ${model.name} '
        '(${_adapter.loadedCapabilities?.modelVersion ?? model.architecture})',
        source: 'ImageGen',
      );
    } catch (e) {
      isLoaded.value = false;
      loadedModelId.value = '';
      loadedModelName.value = '';
      loadedCheckpointPath.value = '';
      runtimeReg.clearActiveImageRuntime();
      scheduler.updateJob(
        jobId,
        state: AiJobState.failed,
        statusMessage: 'Image load failed',
        errorMessage: '$e',
      );
      rethrow;
    } finally {
      isLoadingModel.value = false;
      await recovery.clearActive();
    }
  }

  /// Picks the proven sampler & noise schedule per diffusion architecture so
  /// SD 1.5 uses DPM++ 2M Karras, LCM uses the LCM sampler, SDXL-Lightning uses
  /// Euler + SGM Uniform, and SDXS-512 uses Euler + Discrete.
  static ({
    ImageGenerationSampler? sampler,
    ImageGenerationScheduler? scheduler,
    String label,
  }) resolveSamplingPreset(AiModelInfo model) {
    final arch = model.architecture.toLowerCase();
    if (arch.contains('lcm')) {
      return (
        sampler: ImageGenerationSampler.lcm,
        scheduler: null,
        label: 'LCM',
      );
    }
    if (arch.contains('sdxs')) {
      return (
        sampler: ImageGenerationSampler.euler,
        scheduler: ImageGenerationScheduler.discrete,
        label: 'Euler · Discrete',
      );
    }
    if (arch.contains('sdxl')) {
      return (
        sampler: ImageGenerationSampler.euler,
        scheduler: ImageGenerationScheduler.sgmUniform,
        label: 'Euler · SGM Uniform',
      );
    }
    if (arch.contains('sd-1.5') || arch.contains('sd-1.x') || arch.contains('sd1')) {
      return (
        sampler: ImageGenerationSampler.dpmpp2m,
        scheduler: ImageGenerationScheduler.karras,
        label: 'DPM++ 2M Karras',
      );
    }
    return (sampler: null, scheduler: null, label: 'Auto Sampler');
  }

  Future<GeneratedImageRecord> generateImage({
    required AiModelInfo model,
    required String prompt,
    String negativePrompt = '',
    required int width,
    required int height,
    required int steps,
    required double cfgScale,
    int? seed,
    bool useVaeTiling = false,
  }) async {
    final safety = Get.find<ContentSafetyService>();
    final check = safety.checkPrompt(prompt, isImagePrompt: true);
    if (!check.allowed) {
      throw StateError(check.blockReason ?? 'Blocked by content safeguard.');
    }

    final scheduler = Get.find<InferenceScheduler>();
    final perfCtrl = Get.find<AdaptivePerformanceController>();
    final thermalGuard = Get.find<ThermalGuard>();
    final recovery = Get.find<InferenceRecoveryService>();
    final log = Get.find<LogService>();
    WakelockService? wakelock;
    try {
      wakelock = Get.find<WakelockService>();
    } catch (_) {}

    final thermal = thermalGuard.evaluate(mode: perfCtrl.performanceMode.value);
    if (thermal.shouldBlockNewHeavyWork) {
      throw StateError(thermal.message);
    }

    final resolved = perfCtrl.resolveImageConfig(
      requestedWidth: width,
      requestedHeight: height,
      requestedSteps: steps,
      requestedCfg: cfgScale,
      isDistilled: model.isDistilled,
    );

    final stages = <String, int>{};
    final totalSw = Stopwatch()..start();

    if (!isLoaded.value || loadedModelId.value != model.id) {
      final mm = Get.find<ModelManager>();
      final ckptPath = mm.getModelPath(model.filename);
      final comps = <String>[];
      for (final c in model.requiredComponents) {
        final cp = mm.getModelPath(c.filename);
        if (File(cp).existsSync()) {
          comps.add(cp);
        }
      }
      final loadSw = Stopwatch()..start();
      await loadModel(
        model: model,
        checkpointPath: ckptPath,
        componentPaths: comps,
      );
      loadSw.stop();
      stages['loadMs'] = loadSw.elapsedMilliseconds;
    } else {
      stages['loadMs'] = 0;
    }

    final encodeSw = Stopwatch();
    final denoiseSw = Stopwatch();
    final decodeSw = Stopwatch();
    final saveSw = Stopwatch();

    final jobId = scheduler.beginJob(
      type: AiWorkloadType.imageGenerate,
      modelId: model.id,
      statusMessage: 'Encoding prompt...',
    );

    isGenerating.value = true;
    progressFraction.value = 0.0;
    currentStep.value = 0;
    totalSteps.value = resolved.steps;
    statusMessage.value = 'Encoding prompt...';

    await wakelock?.enableForInference(modelName: model.name);
    final activeImgBackend = _adapter.loadedCapabilities?.backendName ??
        (resolved.device == ComputeDevice.gpu ? 'Vulkan GPU' : 'CPU');
    await recovery.markActive(
      phase: 'image_generate',
      modelId: model.id,
      backend: activeImgBackend,
    );
    if (thermal.cooldownMsBetweenRuns > 0) {
      await Future.delayed(Duration(milliseconds: thermal.cooldownMsBetweenRuns));
    }

    try {
      final preset = resolveSamplingPreset(model);
      scheduler.updateJob(
        jobId,
        state: AiJobState.running,
        statusMessage: 'Sampling (${resolved.width}x${resolved.height} · ${preset.label})...',
        progress: 0.05,
      );

      final result = await _adapter.generate(
        prompt: prompt,
        negativePrompt: negativePrompt,
        width: resolved.width,
        height: resolved.height,
        steps: resolved.steps,
        cfgScale: cfgScale,
        seed: seed,
        sampler: preset.sampler,
        scheduler: preset.scheduler,
        useVaeTiling: useVaeTiling || resolved.useVaeTiling,
        onProgress: (ev) {
          switch (ev.phase) {
            case ImageGenerationPhase.loading:
              break;
            case ImageGenerationPhase.encodingPrompt:
              if (!encodeSw.isRunning) encodeSw.start();
            case ImageGenerationPhase.sampling:
              encodeSw.stop();
              if (!denoiseSw.isRunning) denoiseSw.start();
            case ImageGenerationPhase.decoding:
              denoiseSw.stop();
              if (!decodeSw.isRunning) decodeSw.start();
          }

          currentStep.value = ev.step;
          totalSteps.value = math.max(1, ev.steps);
          final frac = switch (ev.phase) {
            ImageGenerationPhase.loading => 0.05,
            ImageGenerationPhase.encodingPrompt => 0.1,
            ImageGenerationPhase.sampling =>
              0.12 + 0.78 * (ev.step / math.max(1, ev.steps)),
            ImageGenerationPhase.decoding => 0.94,
          };
          progressFraction.value = frac.clamp(0.0, 1.0);
          statusMessage.value = switch (ev.phase) {
            ImageGenerationPhase.loading => 'Loading tensors...',
            ImageGenerationPhase.encodingPrompt => 'Encoding text prompt...',
            ImageGenerationPhase.sampling =>
              'Sampling step ${ev.step}/${ev.steps}'
                  '${denoiseSw.elapsedMilliseconds > 1000 && ev.step > 0 ? " (~${(denoiseSw.elapsedMilliseconds / ev.step / 1000).toStringAsFixed(1)}s/step)" : ""}',
            ImageGenerationPhase.decoding => 'Decoding VAE pixels...',
          };
          scheduler.updateJob(
            jobId,
            statusMessage: statusMessage.value,
            progress: progressFraction.value,
          );
        },
      );

      encodeSw.stop();
      denoiseSw.stop();
      decodeSw.stop();
      saveSw.start();

      final generated = result.images.first;
      final pngBytes = generated.toPng();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final outPath = p.join(_outputDir, 'undev_${ts}_${result.seed}.png');
      await File(outPath).writeAsBytes(pngBytes, flush: true);

      saveSw.stop();
      totalSw.stop();

      stages['encodeMs'] = encodeSw.elapsedMilliseconds;
      stages['denoiseMs'] = denoiseSw.elapsedMilliseconds;
      stages['perStepMs'] = resolved.steps > 0
          ? (denoiseSw.elapsedMilliseconds / resolved.steps).round()
          : 0;
      stages['decodeMs'] = decodeSw.elapsedMilliseconds;
      stages['saveMs'] = saveSw.elapsedMilliseconds;
      stages['totalMs'] = totalSw.elapsedMilliseconds;

      final record = GeneratedImageRecord(
        id: 'img-$ts',
        filePath: outPath,
        prompt: prompt,
        negativePrompt: negativePrompt,
        modelId: model.id,
        modelName: model.name,
        backendName: _adapter.loadedCapabilities?.backendName ?? activeImgBackend,
        seed: result.seed,
        steps: resolved.steps,
        cfgScale: cfgScale,
        width: generated.width,
        height: generated.height,
        elapsedMs: result.elapsed.inMilliseconds,
        createdAt: DateTime.now(),
        mode: 'text_to_image',
        stageTimingsMs: stages,
      );

      history.insert(0, record);
      if (history.length > 50) {
        history.removeRange(50, history.length);
      }
      _saveHistory();
      progressFraction.value = 1.0;
      statusMessage.value =
          'Done in ${(result.elapsed.inMilliseconds / 1000).toStringAsFixed(1)}s';
      scheduler.updateJob(
        jobId,
        state: AiJobState.completed,
        statusMessage: statusMessage.value,
        progress: 1.0,
      );
      log.info(
        'Generated ${generated.width}x${generated.height} image in '
        '${(result.elapsed.inMilliseconds / 1000).toStringAsFixed(1)}s '
        '[load=${stages["loadMs"]}ms, enc=${stages["encodeMs"]}ms, '
        'denoise=${stages["denoiseMs"]}ms (${stages["perStepMs"]}ms/step), '
        'vae=${stages["decodeMs"]}ms] (seed ${result.seed}).',
        source: 'ImageGen',
      );
      return record;
    } on LlamaStateException {
      statusMessage.value = 'Cancelled';
      scheduler.updateJob(
        jobId,
        state: AiJobState.cancelled,
        statusMessage: 'Cancelled',
      );
      rethrow;
    } catch (e) {
      statusMessage.value = 'Failed: $e';
      scheduler.updateJob(
        jobId,
        state: AiJobState.failed,
        statusMessage: 'Failed',
        errorMessage: '$e',
      );
      rethrow;
    } finally {
      isGenerating.value = false;
      await recovery.clearActive();
      await wakelock?.disable();
    }
  }

  void cancelGeneration() {
    _adapter.cancelGeneration();
    statusMessage.value = 'Cancelling...';
  }

  Future<void> unloadModel() async {
    await _adapter.unload();
    isLoaded.value = false;
    loadedModelId.value = '';
    loadedModelName.value = '';
    loadedCheckpointPath.value = '';
    loadedCapabilities.value = null;
    try {
      Get.find<RuntimeBackendRegistry>().clearActiveImageRuntime();
    } catch (_) {}
  }

  Future<void> deleteRecord(String id) async {
    final idx = history.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    final rec = history.removeAt(idx);
    try {
      final f = File(rec.filePath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    _saveHistory();
  }

  Future<String?> exportRecordToGallery(GeneratedImageRecord record) async {
    final file = File(record.filePath);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return Get.find<DeviceCapabilityService>().savePngToGallery(
      bytes: bytes,
      filename: p.basename(record.filePath),
    );
  }

  Future<bool> shareRecord(GeneratedImageRecord record) async {
    return Get.find<DeviceCapabilityService>().shareFile(
      filePath: record.filePath,
      mimeType: 'image/png',
      title: 'Share Image — Unsensored Dev',
    );
  }

  /// Estimates honest latency band & flags heavy un-distilled mobile CPU runs
  /// before starting generation so Android users never stumble into 30m stalls.
  static ({int minSeconds, int maxSeconds, bool isHeavyMobileWarning, String advisory})
  estimateLatency({
    required AiModelInfo model,
    required int width,
    required int height,
    required int steps,
    required double cfgScale,
    required bool isMobileCpu,
  }) {
    final pixelScale = ((width * height) / (512 * 512)).clamp(0.4, 4.0);
    final cfgMultiplier = (cfgScale > 1.01 && !model.isDistilled) ? 2.0 : 1.0;
    final totalPasses = steps * cfgMultiplier;

    if (!isMobileCpu) {
      // Desktop Vulkan/CUDA RTX-class GPU
      final minS = math.max(1, (totalPasses * pixelScale * 0.25).round());
      final maxS = math.max(minS + 2, (totalPasses * pixelScale * 0.9).round());
      return (
        minSeconds: minS,
        maxSeconds: maxS,
        isHeavyMobileWarning: false,
        advisory: 'Desktop GPU (~${minS}s–${maxS}s estimated)',
      );
    }

    // ARM64 CPU latency heuristic (conservative, reflecting real 512x512 SD1.5 FP16 vs LCM)
    final secPerPass = model.architecture.contains('sdxl')
        ? 95.0
        : (model.quantization.toUpperCase() == 'FP16' ? 65.0 : 18.0);
    final estMid = (totalPasses * pixelScale * secPerPass).round();
    final minS = (estMid * 0.7).round().clamp(4, 3600);
    final maxS = (estMid * 1.4).round().clamp(minS + 5, 5400);
    final heavy = maxS >= 180;
    final advisory = heavy
        ? 'Heavy on mobile ARM64 CPU (~${(minS / 60).ceil()}–${(maxS / 60).ceil()} min). Switch to SDXS (1-step) or LCM DreamShaper (4-step) for fast mobile drafts.'
        : 'Mobile CPU estimate: ~${minS}s–${maxS}s';

    return (
      minSeconds: minS,
      maxSeconds: maxS,
      isHeavyMobileWarning: heavy,
      advisory: advisory,
    );
  }

  /// Real C-level Img2Img generation powered by bundled `stable-diffusion`
  /// (`init_image`, `strength`, optional binary mask, and multi-LoRA injection).
  Future<GeneratedImageRecord> generateImageToImage({
    required AiModelInfo model,
    required String sourceImagePath,
    required String prompt,
    String negativePrompt =
        'blurry, low quality, deformed, watermark, text, extra limbs',
    double denoiseStrength = 0.62,
    int width = 512,
    int height = 512,
    int steps = 6,
    double cfgScale = 2.0,
    int? seed,
    bool useVaeTiling = true,
    bool hasExplicitSubjectConsent = false,
    String? aspectPresetId,
  }) async {
    if (!File(sourceImagePath).existsSync()) {
      throw FileSystemException('Reference image not found.', sourceImagePath);
    }
    if (!hasExplicitSubjectConsent) {
      throw StateError(
        'Confirm rights/consent before modifying or restyling an imported photo.',
      );
    }

    final safety = Get.find<ContentSafetyService>();
    final check = safety.checkPrompt(prompt, isImagePrompt: true);
    if (!check.allowed) {
      throw StateError(check.blockReason ?? 'Prompt blocked by safety policy.');
    }

    final log = Get.find<LogService>();
    final scheduler = Get.find<InferenceScheduler>();
    final perfCtrl = Get.find<AdaptivePerformanceController>();
    final thermalGuard = Get.find<ThermalGuard>();
    final deviceSvc = Get.find<DeviceCapabilityService>();
    final recovery = Get.find<InferenceRecoveryService>();
    WakelockService? wakelock;
    try {
      wakelock = Get.find<WakelockService>();
    } catch (_) {}

    final thermal = thermalGuard.evaluate(mode: perfCtrl.performanceMode.value);
    if (thermal.shouldBlockNewHeavyWork) {
      throw StateError(thermal.message);
    }

    // Release active LLM & llamadart image engine context cleanly to free RAM/VRAM.
    try {
      final llm = Get.find<LlmService>();
      if (llm.isLoaded.value) await llm.unloadModel();
    } catch (_) {}
    if (isLoaded.value) {
      await unloadModel();
    }

    final resolved = perfCtrl.resolveImageConfig(
      requestedWidth: width,
      requestedHeight: height,
      requestedSteps: steps,
      requestedCfg: cfgScale,
      isDistilled: model.isDistilled,
    );

    final mm = Get.find<ModelManager>();
    final ckptPath = mm.getModelPath(model.filename);
    if (!File(ckptPath).existsSync()) {
      throw FileSystemException('Checkpoint missing on disk.', ckptPath);
    }

    String? taesdPath;
    String? vaePath;
    for (final c in model.requiredComponents) {
      final cp = mm.getModelPath(c.filename);
      if (File(cp).existsSync()) {
        if (c.role == 'taesd') taesdPath = cp;
        if (c.role == 'vae') vaePath = cp;
      }
    }

    List<NativeLoraSpec> activeLoras = const [];
    try {
      activeLoras = Get.find<LoraManagerService>().activeDiffusionSpecsFor(model);
    } catch (_) {}

    final jobId = scheduler.beginJob(
      type: AiWorkloadType.imageGenerate,
      modelId: model.id,
      statusMessage: 'Preparing Img2Img reference pixels...',
    );

    isGenerating.value = true;
    progressFraction.value = 0.08;
    currentStep.value = 0;
    totalSteps.value = resolved.steps;
    statusMessage.value = 'Preparing Img2Img tensors...';
    await wakelock?.enableForInference(modelName: '${model.name} (Img2Img)');

    final snap = await deviceSvc.refreshFull();
    final useGpu = (snap.sdkInt <= 0 && !Platform.isAndroid && snap.hasVulkan);
    final activeBackend = useGpu ? 'Vulkan GPU (Native FFI)' : 'CPU (Native FFI)';
    await recovery.markActive(
      phase: 'image_to_image',
      modelId: model.id,
      backend: activeBackend,
    );

    try {
      final swPrep = Stopwatch()..start();
      final rgbPrep = await NativeDiffusionBridge.prepareRgbInput(
        imagePath: sourceImagePath,
        targetWidth: resolved.width,
        targetHeight: resolved.height,
      );
      swPrep.stop();

      final preset = resolveSamplingPreset(model);
      final samplerIdx = switch (preset.sampler) {
        ImageGenerationSampler.euler => 0,
        ImageGenerationSampler.eulerAncestral => 1,
        ImageGenerationSampler.dpmpp2m => 5,
        ImageGenerationSampler.lcm => 9,
        null => null,
      };
      final schedIdx = switch (preset.scheduler) {
        ImageGenerationScheduler.discrete => 0,
        ImageGenerationScheduler.karras => 1,
        ImageGenerationScheduler.sgmUniform => 5,
        ImageGenerationScheduler.simple => 6,
        null => null,
      };

      final effectiveSeed = seed ?? math.Random().nextInt(1 << 30);
      statusMessage.value = 'Denoising Img2Img ($activeBackend)...';
      progressFraction.value = 0.28;
      scheduler.updateJob(
        jobId,
        state: AiJobState.running,
        statusMessage: statusMessage.value,
        progress: 0.28,
      );

      final nativeRes = await NativeDiffusionBridge.runGeneration(
        NativeDiffusionJobSpec(
          modelPath: ckptPath,
          taesdPath: taesdPath,
          vaePath: vaePath,
          prompt: prompt,
          negativePrompt: negativePrompt,
          width: resolved.width,
          height: resolved.height,
          steps: resolved.steps,
          cfgScale: cfgScale,
          seed: effectiveSeed,
          strength: denoiseStrength.clamp(0.10, 0.95),
          threads: resolved.threads,
          useGpuVulkan: useGpu,
          useVaeTiling: useVaeTiling || resolved.useVaeTiling,
          flashAttention: resolved.flashAttention,
          samplerIndex: samplerIdx,
          schedulerIndex: schedIdx,
          initRgbBytes: rgbPrep.rgb,
          initWidth: rgbPrep.width,
          initHeight: rgbPrep.height,
          loras: activeLoras,
        ),
      );

      final ts = DateTime.now().millisecondsSinceEpoch;
      final outPath = p.join(_outputDir, 'undev_img2img_${ts}_$effectiveSeed.png');
      await File(outPath).writeAsBytes(nativeRes.pngBytes, flush: true);

      final record = GeneratedImageRecord(
        id: 'img-$ts',
        filePath: outPath,
        prompt: prompt,
        negativePrompt: negativePrompt,
        modelId: model.id,
        modelName: model.name,
        backendName: activeBackend,
        seed: effectiveSeed,
        steps: resolved.steps,
        cfgScale: cfgScale,
        width: nativeRes.width,
        height: nativeRes.height,
        elapsedMs: nativeRes.elapsedMs,
        createdAt: DateTime.now(),
        mode: 'image_to_image',
        sourceImagePath: sourceImagePath,
        denoiseStrength: denoiseStrength,
        aspectPresetId: aspectPresetId,
        activeLoras: activeLoras.map((l) => p.basename(l.path)).toList(),
        stageTimingsMs: {
          'prepMs': swPrep.elapsedMilliseconds,
          'totalMs': nativeRes.elapsedMs,
        },
      );

      history.insert(0, record);
      if (history.length > 50) {
        history.removeRange(50, history.length);
      }
      _saveHistory();
      progressFraction.value = 1.0;
      statusMessage.value =
          'Img2Img done in ${(nativeRes.elapsedMs / 1000).toStringAsFixed(1)}s';
      scheduler.updateJob(
        jobId,
        state: AiJobState.completed,
        statusMessage: statusMessage.value,
        progress: 1.0,
      );
      log.info(
        'Img2Img ${nativeRes.width}x${nativeRes.height} completed in '
        '${(nativeRes.elapsedMs / 1000).toStringAsFixed(1)}s '
        '(strength=${denoiseStrength.toStringAsFixed(2)}, loras=${activeLoras.length}).',
        source: 'ImageGen',
      );
      return record;
    } catch (e) {
      statusMessage.value = 'Img2Img failed: $e';
      scheduler.updateJob(
        jobId,
        state: AiJobState.failed,
        statusMessage: 'Img2Img failed',
        errorMessage: '$e',
      );
      rethrow;
    } finally {
      isGenerating.value = false;
      await recovery.clearActive();
      await wakelock?.disable();
    }
  }

  /// Upscales and/or enhances any generated or imported image using ESRGAN FFI
  /// (when an ESRGAN model exists) or transparent multi-pass cubic + unsharp
  /// enhancement, storing a new gallery item linked to [sourcePath].
  Future<GeneratedImageRecord> enhanceExistingImage({
    required String sourcePath,
    required ImageEnhanceOptions options,
    String? sourcePrompt,
    String? aspectPresetId,
  }) async {
    final log = Get.find<LogService>();
    final scheduler = Get.find<InferenceScheduler>();
    final jobId = scheduler.beginJob(
      type: AiWorkloadType.imageGenerate,
      modelId: 'enhancer',
      statusMessage: 'Enhancing image resolution & detail...',
    );

    isGenerating.value = true;
    progressFraction.value = 0.25;
    statusMessage.value = 'Enhancing image resolution & detail...';

    try {
      final res = await ImageEnhanceService.enhanceFile(
        inputPath: sourcePath,
        outputDir: _outputDir,
        options: options,
        neuralUpscaler: (rgb, w, h, scale, modelPath) =>
            NativeDiffusionBridge.upscaleWithEsrgan(
              rgbBytes: rgb,
              width: w,
              height: h,
              scaleFactor: scale,
              esrganPath: modelPath,
              useVulkan: !Platform.isAndroid,
            ),
      );

      final ts = DateTime.now().millisecondsSinceEpoch;
      final record = GeneratedImageRecord(
        id: 'enh-$ts',
        filePath: res.outputPath,
        prompt: sourcePrompt ?? 'Enhanced ${p.basename(sourcePath)}',
        negativePrompt: '',
        modelId: res.usedNeuralEsrgan ? 'esrgan' : 'local_enhancer',
        modelName: res.methodLabel,
        backendName: res.usedNeuralEsrgan ? 'ESRGAN FFI' : 'Local Multi-Pass',
        seed: 0,
        steps: 1,
        cfgScale: 1.0,
        width: res.outputWidth,
        height: res.outputHeight,
        elapsedMs: res.elapsedMs,
        createdAt: DateTime.now(),
        mode: 'enhance',
        sourceImagePath: sourcePath,
        aspectPresetId: aspectPresetId,
        stageTimingsMs: {'totalMs': res.elapsedMs},
      );

      history.insert(0, record);
      if (history.length > 50) {
        history.removeRange(50, history.length);
      }
      _saveHistory();
      progressFraction.value = 1.0;
      statusMessage.value =
          'Enhanced ${res.outputWidth}x${res.outputHeight} in ${(res.elapsedMs / 1000).toStringAsFixed(1)}s';
      scheduler.updateJob(
        jobId,
        state: AiJobState.completed,
        statusMessage: statusMessage.value,
        progress: 1.0,
      );
      log.info('${res.methodLabel} -> ${res.outputWidth}x${res.outputHeight}', source: 'Enhance');
      return record;
    } catch (e) {
      statusMessage.value = 'Enhance failed: $e';
      scheduler.updateJob(
        jobId,
        state: AiJobState.failed,
        statusMessage: 'Enhance failed',
        errorMessage: '$e',
      );
      rethrow;
    } finally {
      isGenerating.value = false;
    }
  }

  @override
  void onClose() {
    unawaited(unloadModel());
    super.onClose();
  }
}
