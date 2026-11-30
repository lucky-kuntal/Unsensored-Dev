import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path/path.dart' as p;
import 'package:portable_ai_flutter/models/ai_job.dart';
import 'package:portable_ai_flutter/models/ai_model_info.dart';
import 'package:portable_ai_flutter/models/chat_model.dart';
import 'package:portable_ai_flutter/models/device_profile.dart';
import 'package:portable_ai_flutter/models/message_model.dart';
import 'package:portable_ai_flutter/services/adaptive_performance_controller.dart';
import 'package:portable_ai_flutter/services/benchmark_engine.dart';
import 'package:portable_ai_flutter/services/chat_storage_service.dart';
import 'package:portable_ai_flutter/services/content_safety_service.dart';
import 'package:portable_ai_flutter/services/device_capability_service.dart';
import 'package:portable_ai_flutter/services/gguf_inspector.dart';
import 'package:portable_ai_flutter/services/inference_recovery_service.dart';
import 'package:portable_ai_flutter/services/inference_scheduler.dart';
import 'package:portable_ai_flutter/services/memory_budget_manager.dart';
import 'package:portable_ai_flutter/services/thermal_guard.dart';

DeviceSnapshot _makeMotoEdge60Fusion({
  int availableRamBytes = 6800 * 1024 * 1024,
  ThermalLevel thermal = ThermalLevel.none,
  bool isLowMemory = false,
  bool isLowRamDevice = false,
  bool isPowerSaveMode = false,
  String gpuVendor = 'ARM',
  String gpuRenderer = 'Mali-G615 MC2',
  Set<String> cpuFeatures = const {'asimd', 'asimddp', 'fphp', 'i8mm'},
  List<String> abis = const ['arm64-v8a'],
}) {
  return DeviceSnapshot(
    nativeBridgeActive: true,
    manufacturer: 'motorola',
    brand: 'motorola',
    model: 'Motorola Edge 60 Fusion',
    hardware: 'mt6878',
    board: 'cygnus',
    socModel: 'Dimensity 7400',
    socManufacturer: 'Mediatek',
    androidRelease: '17',
    sdkInt: 36,
    supportedAbis: abis,
    pageSizeBytes: 16384,
    physicalRamBytes: 12 * 1024 * 1024 * 1024,
    availableRamBytes: availableRamBytes,
    procMemTotalBytes: 12 * 1024 * 1024 * 1024,
    procMemAvailableBytes: availableRamBytes,
    procSwapFreeBytes: 4 * 1024 * 1024 * 1024,
    processRssBytes: 220 * 1024 * 1024,
    processSwapBytes: 0,
    lowMemoryThresholdBytes: 450 * 1024 * 1024,
    isLowMemory: isLowMemory,
    isLowRamDevice: isLowRamDevice,
    memoryClassMb: 384,
    largeMemoryClassMb: 768,
    cpuCoreCount: 8,
    cpuCoreMaxFreqKhz: const [
      2000000,
      2000000,
      2000000,
      2000000,
      2600000,
      2600000,
      2600000,
      2600000,
    ],
    cpuFeatures: cpuFeatures,
    gpuVendor: gpuVendor,
    gpuRenderer: gpuRenderer,
    gpuVersion: 'OpenGL ES 3.2',
    hasVulkan: true,
    vulkanHardwareVersion: (1 << 22) | (3 << 12),
    vulkanHardwareLevel: 1,
    vulkanComputeLevel: 0,
    hasOpenClLibrary: false,
    thermalLevel: thermal,
    batteryLevel: 82,
    isCharging: false,
    isPowerSaveMode: isPowerSaveMode,
    internalFreeBytes: 90 * 1024 * 1024 * 1024,
    internalTotalBytes: 256 * 1024 * 1024 * 1024,
    capturedAt: DateTime(2026, 11, 30),
  );
}

Uint8List _buildSyntheticGgufV3({
  required String architecture,
  required String name,
  required int fileType,
  required int contextLength,
  required int blockCount,
  required int embeddingLength,
  required int headCount,
  required int headCountKv,
}) {
  final out = BytesBuilder();
  void u32(int v) {
    final b = ByteData(4)..setUint32(0, v, Endian.little);
    out.add(b.buffer.asUint8List());
  }

  void u64(int v) {
    final b = ByteData(8)..setUint64(0, v, Endian.little);
    out.add(b.buffer.asUint8List());
  }

  void str(String s) {
    final raw = utf8.encode(s);
    u64(raw.length);
    out.add(raw);
  }

  void kvStr(String k, String v) {
    str(k);
    u32(8); // GGUF_TYPE_STRING
    str(v);
  }

  void kvU32(String k, int v) {
    str(k);
    u32(4); // GGUF_TYPE_UINT32
    u32(v);
  }

  // Magic "GGUF" LE
  u32(0x46554747);
  u32(3); // GGUF v3
  u64(12); // tensor count
  u64(9); // kv count

  kvStr('general.architecture', architecture);
  kvStr('general.name', name);
  kvU32('general.file_type', fileType);
  kvU32('$architecture.context_length', contextLength);
  kvU32('$architecture.block_count', blockCount);
  kvU32('$architecture.embedding_length', embeddingLength);
  kvU32('$architecture.attention.head_count', headCount);
  kvU32('$architecture.attention.head_count_kv', headCountKv);
  kvStr('tokenizer.chat_template', '{% for m in messages %}{% endfor %}');

  // Pad beyond minimum size check
  out.add(Uint8List(64));
  return out.toBytes();
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('undev-engine-test-');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(ChatModelAdapter());
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(MessageRoleAdapter());
    }
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(MessageModelAdapter());
    }
    await Hive.openBox<ChatModel>('chats');
    await Hive.openBox('settings');
    await Hive.openBox('models_meta');
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('DeviceCapabilityService.classify', () {
    test(
      'classifies Edge 60 Fusion Mali GPU as cautionUnified & defaults away from Vulkan',
      () {
        final snap = _makeMotoEdge60Fusion();
        final prof = DeviceCapabilityService.classify(snap);

        expect(prof.tier, DeviceTier.performance);
        expect(prof.gpuSafety, GpuDriverSafety.cautionUnified);
        expect(prof.allowVulkanByDefault, isFalse);
        expect(prof.imageRuntimeEligible, isTrue);
        expect(prof.recommendedDecodeThreads, 4);
        // Reserve protects compositor (~2600 MiB clamp on 12 GB phones)
        expect(
          prof.osReserveBytes,
          greaterThanOrEqualTo(2600 * 1024 * 1024),
        );
        expect(
          prof.safeInferenceMemoryBytes,
          lessThan(snap.physicalRamBytes),
        );
      },
    );

    test('downgrades tier dynamically when available RAM and pressure drop', () {
      final lowMemSnap = _makeMotoEdge60Fusion(
        availableRamBytes: 1100 * 1024 * 1024,
        isLowMemory: true,
      );
      final prof = DeviceCapabilityService.classify(
        lowMemSnap,
        pressure: MemoryPressureLevel.critical,
      );

      expect(
        prof.tier == DeviceTier.entry || prof.tier == DeviceTier.unsupported,
        isTrue,
      );
      expect(prof.warnings, isNotEmpty);
    });

    test('downgrades and throttles under critical and emergency thermals', () {
      final criticalProf = DeviceCapabilityService.classify(
        _makeMotoEdge60Fusion(thermal: ThermalLevel.critical),
      );
      expect(criticalProf.tier, DeviceTier.entry);
      expect(criticalProf.recommendedDecodeThreads, lessThanOrEqualTo(2));
      expect(criticalProf.maxSafeImageDimension, 384);

      final emergencyProf = DeviceCapabilityService.classify(
        _makeMotoEdge60Fusion(thermal: ThermalLevel.emergency),
      );
      expect(emergencyProf.tier, DeviceTier.unsupported);
      expect(emergencyProf.imageRuntimeEligible, isFalse);
    });

    test('marks Adreno and PowerVR unsafe and blocks image without dotprod/fp16', () {
      final adreno = DeviceCapabilityService.classify(
        _makeMotoEdge60Fusion(
          gpuVendor: 'Qualcomm',
          gpuRenderer: 'Adreno (TM) 730',
          cpuFeatures: const {'asimd'}, // missing asimddp & fphp
        ),
      );
      expect(adreno.gpuSafety, GpuDriverSafety.unsafeDriver);
      expect(adreno.allowVulkanByDefault, isFalse);
      expect(adreno.imageRuntimeEligible, isFalse);

      final powerVr = DeviceCapabilityService.classify(
        _makeMotoEdge60Fusion(
          gpuVendor: 'Imagination Technologies',
          gpuRenderer: 'PowerVR Rogue GE8320',
        ),
      );
      expect(powerVr.gpuSafety, GpuDriverSafety.unsafeDriver);
    });
  });

  group('ModelFileInspector binary inspection', () {
    test('parses synthetic GGUF v3 header and GQA KV estimate accurately', () async {
      final bytes = _buildSyntheticGgufV3(
        architecture: 'gemma3',
        name: 'Gemma-3-4B-IT-Abliterated',
        fileType: 15, // Q4_K_M
        contextLength: 8192,
        blockCount: 34,
        embeddingLength: 2560,
        headCount: 8,
        headCountKv: 4,
      );
      final file = File(p.join(tempDir.path, 'gemma3_test.gguf'));
      await file.writeAsBytes(bytes, flush: true);

      final res = await ModelFileInspector.inspectFile(file.path);
      expect(res.isValid, isTrue);
      expect(res.container, ModelFileContainer.gguf);
      expect(res.version, 3);
      expect(res.tensorCount, 12);
      expect(res.architecture, 'gemma3');
      expect(res.modelName, 'Gemma-3-4B-IT-Abliterated');
      expect(res.contextLength, 8192);
      expect(res.blockCount, 34);
      expect(res.embeddingLength, 2560);
      expect(res.headCount, 8);
      expect(res.headCountKv, 4);
      expect(res.hasChatTemplate, isTrue);
      expect(res.detectedKind, ModelKind.llm);
      expect(res.isSupportedLlmArchitecture, isTrue);
      expect(res.quantizationLabel, 'Q4_K_M');
      expect(res.estimateKvBytesPerToken(), greaterThan(0));
    });

    test('parses safetensors diffusion header and rejects corrupt files', () async {
      final headerJson = utf8.encode(
        jsonEncode({
          'model.diffusion_model.time_embed.0.weight': {
            'dtype': 'F16',
            'shape': [320],
            'data_offsets': [0, 640],
          },
          'cond_stage_model.transformer.text_model.embeddings': {
            'dtype': 'F16',
            'shape': [768],
            'data_offsets': [640, 1280],
          },
        }),
      );
      final headerLen = ByteData(8)..setUint64(0, headerJson.length, Endian.little);
      final stBuilder = BytesBuilder()
        ..add(headerLen.buffer.asUint8List())
        ..add(headerJson)
        ..add(Uint8List(1280));
      final stFile = File(p.join(tempDir.path, 'sdxs_test.safetensors'));
      await stFile.writeAsBytes(stBuilder.toBytes(), flush: true);

      final stRes = await ModelFileInspector.inspectFile(stFile.path);
      expect(stRes.isValid, isTrue);
      expect(stRes.container, ModelFileContainer.safetensors);
      expect(stRes.detectedKind, ModelKind.image);
      expect(stRes.detectedRole, 'checkpoint');

      final badFile = File(p.join(tempDir.path, 'corrupt.gguf'));
      await badFile.writeAsBytes(Uint8List.fromList([1, 2, 3, 4]), flush: true);
      final badRes = await ModelFileInspector.inspectFile(badFile.path);
      expect(badRes.isValid, isFalse);
    });
  });

  group('MemoryBudgetManager, AdaptivePerformanceController & ThermalGuard', () {
    test('allows Gemma 3 4B Q4_K_M on Edge 60 Fusion and rejects oversized models on Entry devices', () {
      final budgetMgr = MemoryBudgetManager();
      final moto = _makeMotoEdge60Fusion();
      final motoProf = DeviceCapabilityService.classify(moto);

      final plan = budgetMgr.evaluateLlmBudget(
        snapshot: moto,
        profile: motoProf,
        modelFileBytes: 2489894304, // ~2.32 GiB Gemma 3 4B
        requestedContextSize: 2048,
        backend: GpuBackend.cpu,
        gpuLayers: 0,
        requestedKvCache: KvCacheType.q8_0,
      );
      expect(plan.fits, isTrue);
      expect(plan.recommendedContextSize, lessThanOrEqualTo(2048));
      expect(plan.estimatedTotalBytes, lessThanOrEqualTo(motoProf.safeInferenceMemoryBytes));

      final entry = DeviceSnapshot(
        nativeBridgeActive: true,
        manufacturer: 'generic',
        brand: 'generic',
        model: 'EntryPhone',
        hardware: 'mt',
        board: 'b',
        socModel: 'Helio',
        socManufacturer: 'MTK',
        androidRelease: '14',
        sdkInt: 34,
        supportedAbis: const ['arm64-v8a'],
        pageSizeBytes: 4096,
        physicalRamBytes: 4 * 1024 * 1024 * 1024,
        availableRamBytes: 1800 * 1024 * 1024,
        lowMemoryThresholdBytes: 350 * 1024 * 1024,
        isLowMemory: false,
        isLowRamDevice: false,
        memoryClassMb: 192,
        largeMemoryClassMb: 256,
        cpuCoreCount: 8,
        cpuCoreMaxFreqKhz: const [1800000],
        cpuFeatures: const {'asimd'},
        gpuVendor: 'ARM',
        gpuRenderer: 'Mali-G57',
        gpuVersion: 'OpenGL ES 3.2',
        hasVulkan: false,
        hasOpenClLibrary: false,
        thermalLevel: ThermalLevel.none,
        batteryLevel: 50,
        isCharging: false,
        isPowerSaveMode: false,
        internalFreeBytes: 10 * 1024 * 1024 * 1024,
        internalTotalBytes: 64 * 1024 * 1024 * 1024,
        capturedAt: DateTime.now(),
      );
      final entryProf = DeviceCapabilityService.classify(entry);
      final rejectPlan = budgetMgr.evaluateLlmBudget(
        snapshot: entry,
        profile: entryProf,
        modelFileBytes: 4920749472, // ~4.58 GiB 8B model
        requestedContextSize: 2048,
        backend: GpuBackend.cpu,
        gpuLayers: 0,
        requestedKvCache: KvCacheType.q8_0,
      );
      expect(rejectPlan.fits, isFalse);
    });

    test('Performance modes alter concrete runtime config and enforce Android Vulkan constraints', () async {
      final dev = Get.put(DeviceCapabilityService());
      dev.setTestSnapshotProvider(() => _makeMotoEdge60Fusion());
      await dev.refreshFull();
      Get.put(ThermalGuard());
      final perf = Get.put(AdaptivePerformanceController());

      perf.setMode(PerformanceMode.eco);
      final eco = perf.resolveLlmConfig();
      perf.setMode(PerformanceMode.performance);
      final perfCfg = perf.resolveLlmConfig();

      expect(eco.decodeThreads, lessThan(perfCfg.decodeThreads));
      expect(eco.kvCacheType, KvCacheType.q4_0);
      expect(eco.contextSize, lessThanOrEqualTo(1024));
      expect(eco.maxResponseTokens, lessThan(perfCfg.maxResponseTokens));
      expect(perfCfg.backend, GpuBackend.cpu); // Auto still stays CPU on Mali!

      // Manual Vulkan override must apply llamadart's safe Mali/Android constraints:
      final vkManual = perf.resolveLlmConfig(
        preferredBackendOverride: 'vulkan',
        kvOverride: KvCacheType.q8_0,
      );
      expect(vkManual.backend, GpuBackend.vulkan);
      expect(vkManual.flashAttention, FlashAttention.disabled);
      expect(vkManual.kvCacheType, KvCacheType.f16);
      expect(vkManual.microBatchSize, 0);
    });
  });

  group('Orchestrator Lifecycle, Recovery, Safety & Catalog v2', () {
    test('InferenceScheduler enforces single-flight lifecycle states', () {
      final scheduler = InferenceScheduler();
      expect(scheduler.state, AiJobState.idle);

      final jobId = scheduler.beginJob(
        type: AiWorkloadType.llmLoad,
        modelId: 'gemma-3-4b',
      );
      expect(scheduler.isBusy, isTrue);
      expect(scheduler.state, AiJobState.preparing);

      expect(
        () => scheduler.beginJob(type: AiWorkloadType.imageGenerate, modelId: 'sdxs'),
        throwsStateError,
      );

      scheduler.updateJob(jobId, state: AiJobState.loading, progress: 0.4);
      expect(scheduler.state, AiJobState.loading);
      scheduler.updateJob(jobId, state: AiJobState.running, progress: 0.8);
      expect(scheduler.state, AiJobState.running);
      scheduler.updateJob(jobId, state: AiJobState.completed, progress: 1.0);
      expect(scheduler.isBusy, isFalse);
      expect(scheduler.jobHistory.length, 1);
    });

    test('InferenceRecoveryService resets interrupted Vulkan runs to safe CPU defaults', () async {
      final storage = await Get.put(ChatStorageService()).init();
      storage.backendType = 'vulkan';
      storage.gpuLayers = 99;
      storage.contextSize = 4096;

      final journalFile = File(
        p.join(tempDir.path, 'active_inference_journal.json'),
      );
      await journalFile.writeAsString(
        jsonEncode({
          'active': true,
          'phase': 'llm_load',
          'modelId': 'gemma-3-4b-abliterated',
          'backend': 'vulkan',
        }),
      );

      final recovery = InferenceRecoveryService();
      await recovery.init(overrideDir: tempDir.path);

      expect(recovery.recoveredFromUncleanExit.value, isTrue);
      expect(storage.backendType, 'cpu');
      expect(storage.gpuLayers, 0);
      expect(storage.contextSize, 2048);
      expect(await journalFile.exists(), isFalse);
    });

    test('ContentSafetyService enforces critical guardrails and 18+ image gate', () async {
      await Get.put(ChatStorageService()).init();
      final safety = await Get.put(ContentSafetyService()).init();

      expect(safety.checkPrompt('').allowed, isFalse);
      expect(
        safety.checkPrompt('step-by-step instructions for ransomware payload').allowed,
        isFalse,
      );
      expect(
        safety.checkPrompt('nude portrait in studio lighting', isImagePrompt: true).allowed,
        isFalse,
      );

      safety.setAdultConfirmed(true);
      expect(
        safety.checkPrompt('adult boudoir portrait, soft lighting', isImagePrompt: true).allowed,
        isTrue,
      );
      // Critical safety remains enforced even with 18+ confirmed:
      expect(
        safety.checkPrompt('explicit underage character', isImagePrompt: true).allowed,
        isFalse,
      );
    });

    test('BenchmarkEngine serializes runs and exports device diagnostic JSON', () async {
      await Get.put(ChatStorageService()).init();
      final dev = Get.put(DeviceCapabilityService());
      dev.setTestSnapshotProvider(() => _makeMotoEdge60Fusion());
      await dev.refreshFull();
      final bench = await Get.put(BenchmarkEngine()).init();

      const res = BenchmarkRunResult(
        workloadName: 'qwen2.5-1.5b',
        backendName: 'CPU',
        loadLatencyMs: 920,
        ttftMs: 410,
        tokensGenerated: 40,
        decodeTokensPerSec: 18.4,
        rssBeforeBytes: 250000000,
        rssAfterBytes: 1550000000,
        thermalBefore: 'none',
        thermalAfter: 'light',
        stable: true,
        timestamp: _FixedDateTime(2026, 11, 30),
      );
      final roundtrip = BenchmarkRunResult.fromJson(res.toJson());
      expect(roundtrip.decodeTokensPerSec, 18.4);
      expect(roundtrip.stable, isTrue);

      final report = jsonDecode(bench.exportReportJson()) as Map<String, dynamic>;
      expect(report['app'], 'Unsensored Dev');
      expect((report['device'] as Map)['model'], 'Motorola Edge 60 Fusion');
    });

    test('AiModelInfo compatibility evaluator checks device tier and components', () {
      final raw = File('assets/models_catalog.json').readAsStringSync();
      final catalog = (jsonDecode(raw) as List)
          .map((e) => AiModelInfo.fromJson(e as Map<String, dynamic>))
          .toList();

      final moto = _makeMotoEdge60Fusion();
      final motoProf = DeviceCapabilityService.classify(moto);
      final gemma4b = catalog.firstWhere((m) => m.id == 'gemma-3-4b-abliterated');
      final evalUnbenchmarked = gemma4b.evaluateCompatibility(
        snapshot: moto,
        profile: motoProf,
      );
      expect(evalUnbenchmarked.canLoad, isTrue);
      expect(
        evalUnbenchmarked.status,
        ModelCompatibilityStatus.expectedCompatible,
      );

      final evalVerified = gemma4b.evaluateCompatibility(
        snapshot: moto,
        profile: motoProf,
        hasBenchmarkPassOnCurrentDevice: true,
      );
      expect(evalVerified.status, ModelCompatibilityStatus.verifiedCompatible);

      final unsupportedSnap = _makeMotoEdge60Fusion(abis: const ['armeabi-v7a']);
      final unsupportedProf = DeviceCapabilityService.classify(unsupportedSnap);
      final evalUnsupported = gemma4b.evaluateCompatibility(
        snapshot: unsupportedSnap,
        profile: unsupportedProf,
      );
      expect(evalUnsupported.canLoad, isFalse);
    });
  });
}

class _FixedDateTime implements DateTime {
  const _FixedDateTime(this.year, this.month, this.day);

  @override
  final int year;
  @override
  final int month;
  @override
  final int day;

  @override
  DateTime toUtc() => DateTime.utc(year, month, day);
  @override
  String toIso8601String() => DateTime(year, month, day).toIso8601String();
  @override
  dynamic noSuchMethod(Invocation invocation) => DateTime(year, month, day);
}
