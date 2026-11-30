import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:path/path.dart' as p;

import '../models/ai_model_info.dart';
import 'chat_storage_service.dart';
import 'device_capability_service.dart';
import 'image_generation_service.dart';
import 'llm_service.dart';
import 'log_service.dart';
import 'model_compatibility_service.dart';
import 'model_manager.dart';
import 'runtime_backend_registry.dart';

class BenchmarkRunResult {
  final String workloadName;
  final String backendName;
  final int loadLatencyMs;
  final int ttftMs;
  final int tokensGenerated;
  final double decodeTokensPerSec;
  final int rssBeforeBytes;
  final int rssAfterBytes;
  final String thermalBefore;
  final String thermalAfter;
  final bool stable;
  final String? error;
  final DateTime timestamp;

  const BenchmarkRunResult({
    required this.workloadName,
    required this.backendName,
    required this.loadLatencyMs,
    required this.ttftMs,
    required this.tokensGenerated,
    required this.decodeTokensPerSec,
    required this.rssBeforeBytes,
    required this.rssAfterBytes,
    required this.thermalBefore,
    required this.thermalAfter,
    required this.stable,
    this.error,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'workloadName': workloadName,
        'backendName': backendName,
        'loadLatencyMs': loadLatencyMs,
        'ttftMs': ttftMs,
        'tokensGenerated': tokensGenerated,
        'decodeTokensPerSec': decodeTokensPerSec,
        'rssBeforeBytes': rssBeforeBytes,
        'rssAfterBytes': rssAfterBytes,
        'thermalBefore': thermalBefore,
        'thermalAfter': thermalAfter,
        'stable': stable,
        if (error != null) 'error': error,
        'timestamp': timestamp.toIso8601String(),
      };

  factory BenchmarkRunResult.fromJson(Map<String, dynamic> json) =>
      BenchmarkRunResult(
        workloadName: json['workloadName'] as String? ?? '',
        backendName: json['backendName'] as String? ?? 'CPU',
        loadLatencyMs: (json['loadLatencyMs'] as num?)?.toInt() ?? 0,
        ttftMs: (json['ttftMs'] as num?)?.toInt() ?? 0,
        tokensGenerated: (json['tokensGenerated'] as num?)?.toInt() ?? 0,
        decodeTokensPerSec:
            (json['decodeTokensPerSec'] as num?)?.toDouble() ?? 0.0,
        rssBeforeBytes: (json['rssBeforeBytes'] as num?)?.toInt() ?? -1,
        rssAfterBytes: (json['rssAfterBytes'] as num?)?.toInt() ?? -1,
        thermalBefore: json['thermalBefore'] as String? ?? 'unavailable',
        thermalAfter: json['thermalAfter'] as String? ?? 'unavailable',
        stable: json['stable'] == true,
        error: json['error'] as String?,
        timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
            DateTime.now(),
      );
}

/// Real on-device calibration & benchmark runner (CPU vs optional Vulkan).
class BenchmarkEngine extends GetxService {
  final isRunning = false.obs;
  final statusMessage = ''.obs;
  final recentResults = <BenchmarkRunResult>[].obs;

  Future<BenchmarkEngine> init() async {
    try {
      final raw = Get.find<ChatStorageService>().lastBenchmarkJson;
      if (raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        recentResults.assignAll(
          decoded
              .whereType<Map<String, dynamic>>()
              .map(BenchmarkRunResult.fromJson),
        );
      }
    } catch (_) {}
    return this;
  }

  /// Runs a real deterministic GGUF benchmark on the selected local model file.
  Future<BenchmarkRunResult> runLlmCalibration({
    required String modelFilename,
    bool testVulkanCandidateToo = false,
  }) async {
    if (isRunning.value) {
      throw StateError('A benchmark is already running.');
    }

    isRunning.value = true;
    final storage = Get.find<ChatStorageService>();
    final deviceSvc = Get.find<DeviceCapabilityService>();
    final llm = Get.find<LlmService>();
    final mm = Get.find<ModelManager>();
    final compat = Get.find<ModelCompatibilityService>();
    final log = Get.find<LogService>();

    final path = mm.getModelPath(modelFilename);
    final savedBackend = storage.backendType;
    final savedLayers = storage.gpuLayers;

    try {
      // Phase 1: Measure verified CPU baseline with persistent threadpool
      statusMessage.value = 'Benchmarking CPU baseline...';
      final cpuResult = await _measureSingleLlmRun(
        modelPath: path,
        modelFilename: modelFilename,
        backendPref: 'cpu',
        gpuLayers: 0,
        storage: storage,
        deviceSvc: deviceSvc,
        llm: llm,
      );
      _recordResult(cpuResult);

      if (cpuResult.stable) {
        compat.markVerifiedOnCurrentDevice(modelFilename);
      }

      if (!testVulkanCandidateToo ||
          !(deviceSvc.snapshot.value?.hasVulkan ?? false)) {
        return cpuResult;
      }

      // Phase 2: Optional calibration test on Vulkan
      statusMessage.value = 'Calibrating Vulkan backend...';
      final vkResult = await _measureSingleLlmRun(
        modelPath: path,
        modelFilename: modelFilename,
        backendPref: 'vulkan',
        gpuLayers: 99,
        storage: storage,
        deviceSvc: deviceSvc,
        llm: llm,
      );
      _recordResult(vkResult);

      final vkFaster = vkResult.stable &&
          cpuResult.stable &&
          vkResult.decodeTokensPerSec > cpuResult.decodeTokensPerSec * 1.15 &&
          vkResult.ttftMs <= cpuResult.ttftMs * 1.3;

      storage.calibratedVulkanFastest = vkFaster;
      if (vkFaster) {
        storage.backendType = 'vulkan';
        storage.gpuLayers = 99;
        statusMessage.value =
            'Selected Vulkan (${vkResult.decodeTokensPerSec.toStringAsFixed(1)} t/s vs CPU ${cpuResult.decodeTokensPerSec.toStringAsFixed(1)} t/s).';
        log.info(statusMessage.value, source: 'Benchmark');
        return vkResult;
      } else {
        storage.backendType = 'cpu';
        storage.gpuLayers = 0;
        statusMessage.value =
            'Selected CPU (${cpuResult.decodeTokensPerSec.toStringAsFixed(1)} t/s; faster/safer than Vulkan).';
        log.info(statusMessage.value, source: 'Benchmark');
        return cpuResult;
      }
    } catch (e) {
      storage.backendType = savedBackend;
      storage.gpuLayers = savedLayers;
      rethrow;
    } finally {
      isRunning.value = false;
    }
  }

  Future<BenchmarkRunResult> _measureSingleLlmRun({
    required String modelPath,
    required String modelFilename,
    required String backendPref,
    required int gpuLayers,
    required ChatStorageService storage,
    required DeviceCapabilityService deviceSvc,
    required LlmService llm,
  }) async {
    storage.backendType = backendPref;
    storage.gpuLayers = gpuLayers;

    final before = await deviceSvc.refreshLive() ?? deviceSvc.snapshot.value;
    final rssBefore = before?.processRssBytes ?? -1;
    final thermBefore = before?.thermalLevel.name ?? 'unavailable';

    final loadWatch = Stopwatch()..start();
    try {
      await llm.unloadModel();
      await llm.loadModel(modelPath, overrideContextSize: 1024);
      loadWatch.stop();

      var textOut = '';
      await for (final tok in llm.generate(
        messages: const [
          {
            'role': 'user',
            'content': 'Reply in 25 words: summarize why offline AI helps privacy.',
          }
        ],
        temperature: 0.0,
        maxTokensOverride: 40,
        seed: 42,
      )) {
        textOut += tok;
      }

      final after = await deviceSvc.refreshLive() ?? deviceSvc.snapshot.value;
      return BenchmarkRunResult(
        workloadName: p.basenameWithoutExtension(modelFilename),
        backendName: llm.activeBackendLabel.value,
        loadLatencyMs: loadWatch.elapsedMilliseconds,
        ttftMs: llm.lastTtftMs.value,
        tokensGenerated: llm.lastGenerationTokens.value,
        decodeTokensPerSec: llm.lastGenerationSpeed.value,
        rssBeforeBytes: rssBefore,
        rssAfterBytes: after?.processRssBytes ?? -1,
        thermalBefore: thermBefore,
        thermalAfter: after?.thermalLevel.name ?? 'unavailable',
        stable: textOut.trim().isNotEmpty && llm.lastGenerationTokens.value > 0,
        timestamp: DateTime.now(),
      );
    } catch (e) {
      loadWatch.stop();
      final after = await deviceSvc.refreshLive() ?? deviceSvc.snapshot.value;
      await llm.unloadModel();
      return BenchmarkRunResult(
        workloadName: p.basenameWithoutExtension(modelFilename),
        backendName: backendPref.toUpperCase(),
        loadLatencyMs: loadWatch.elapsedMilliseconds,
        ttftMs: 0,
        tokensGenerated: 0,
        decodeTokensPerSec: 0,
        rssBeforeBytes: rssBefore,
        rssAfterBytes: after?.processRssBytes ?? -1,
        thermalBefore: thermBefore,
        thermalAfter: after?.thermalLevel.name ?? 'unavailable',
        stable: false,
        error: '$e',
        timestamp: DateTime.now(),
      );
    }
  }

  /// Runs a real Diffusion checkpoint benchmark (load time + generation latency).
  Future<BenchmarkRunResult> runImageCalibration(AiModelInfo model) async {
    if (isRunning.value) {
      throw StateError('A benchmark is already running.');
    }
    isRunning.value = true;
    final imgService = Get.find<ImageGenerationService>();
    final deviceSvc = Get.find<DeviceCapabilityService>();
    final mm = Get.find<ModelManager>();
    final compat = Get.find<ModelCompatibilityService>();

    final before = await deviceSvc.refreshLive() ?? deviceSvc.snapshot.value;
    final rssBefore = before?.processRssBytes ?? -1;
    final thermBefore = before?.thermalLevel.name ?? 'unavailable';

    final ckptPath = mm.getModelPath(model.filename);
    if (!File(ckptPath).existsSync()) {
      isRunning.value = false;
      throw Exception('Model file not downloaded: ${model.filename}');
    }

    final comps = <String>[
      for (final c in model.requiredComponents)
        if (File(mm.getModelPath(c.filename)).existsSync())
          mm.getModelPath(c.filename),
    ];

    final loadWatch = Stopwatch()..start();
    try {
      statusMessage.value = 'Loading image checkpoint for calibration...';
      await imgService.unloadModel();
      await imgService.loadModel(
        model: model,
        checkpointPath: ckptPath,
        componentPaths: comps,
      );
      loadWatch.stop();

      statusMessage.value = 'Generating calibration frame (512x512)...';
      final rec = await imgService.generateImage(
        model: model,
        prompt: 'a clean minimalist geometric cube on obsidian glass, studio lighting',
        width: model.defaultWidth ?? 512,
        height: model.defaultHeight ?? 512,
        steps: (model.defaultSteps ?? 4).clamp(1, 4),
        cfgScale: model.defaultCfgScale ?? 1.5,
        seed: 42,
      );

      compat.markVerifiedOnCurrentDevice(model.id);
      final after = await deviceSvc.refreshLive() ?? deviceSvc.snapshot.value;
      final res = BenchmarkRunResult(
        workloadName: '${model.name} (${rec.width}x${rec.height}, ${rec.steps} steps)',
        backendName: rec.backendName,
        loadLatencyMs: loadWatch.elapsedMilliseconds,
        ttftMs: rec.elapsedMs,
        tokensGenerated: rec.steps,
        decodeTokensPerSec:
            rec.elapsedMs > 0 ? rec.steps / (rec.elapsedMs / 1000.0) : 0,
        rssBeforeBytes: rssBefore,
        rssAfterBytes: after?.processRssBytes ?? -1,
        thermalBefore: thermBefore,
        thermalAfter: after?.thermalLevel.name ?? 'unavailable',
        stable: true,
        timestamp: DateTime.now(),
      );
      _recordResult(res);
      return res;
    } catch (e) {
      loadWatch.stop();
      final after = await deviceSvc.refreshLive() ?? deviceSvc.snapshot.value;
      final res = BenchmarkRunResult(
        workloadName: model.name,
        backendName: 'stable_diffusion.cpp',
        loadLatencyMs: loadWatch.elapsedMilliseconds,
        ttftMs: 0,
        tokensGenerated: 0,
        decodeTokensPerSec: 0,
        rssBeforeBytes: rssBefore,
        rssAfterBytes: after?.processRssBytes ?? -1,
        thermalBefore: thermBefore,
        thermalAfter: after?.thermalLevel.name ?? 'unavailable',
        stable: false,
        error: '$e',
        timestamp: DateTime.now(),
      );
      _recordResult(res);
      rethrow;
    } finally {
      isRunning.value = false;
    }
  }

  void _recordResult(BenchmarkRunResult result) {
    recentResults.insert(0, result);
    if (recentResults.length > 20) {
      recentResults.removeRange(20, recentResults.length);
    }
    try {
      Get.find<ChatStorageService>().lastBenchmarkJson =
          jsonEncode(recentResults.map((e) => e.toJson()).toList());
    } catch (_) {}
  }

  static String sanitizeDiagnosticText(String raw) {
    var out = raw;
    out = out.replaceAllMapped(
      RegExp(r'([A-Za-z]:\\Users\\)([^\\\/\s]+)', caseSensitive: false),
      (m) => '${m.group(1)}<redacted>',
    );
    out = out.replaceAllMapped(
      RegExp(r'(/home/|/Users/)([^/\s]+)'),
      (m) => '${m.group(1)}<redacted>',
    );
    out = out.replaceAllMapped(
      RegExp(r'(/data/user/\d+/)([^/\s]+)'),
      (m) => '${m.group(1)}<redacted>',
    );
    out = out.replaceAllMapped(
      RegExp(r'(/storage/emulated/)\d+'),
      (m) => '${m.group(1)}<redacted>',
    );
    return out;
  }

  String exportReportJson() {
    final s = Get.find<DeviceCapabilityService>().snapshot.value;
    final prof = Get.find<DeviceCapabilityService>().capabilityProfile.value;
    final reg = Get.isRegistered<RuntimeBackendRegistry>()
        ? Get.find<RuntimeBackendRegistry>()
        : null;
    final logs = Get.isRegistered<LogService>()
        ? Get.find<LogService>()
            .logs
            .reversed
            .take(60)
            .toList()
            .reversed
            .map((e) => sanitizeDiagnosticText(e.formatted))
            .toList()
        : const <String>[];
    final installedIds = Get.isRegistered<ModelManager>()
        ? Get.find<ModelManager>().downloadedModels.toList()
        : const <String>[];

    return const JsonEncoder.withIndent('  ').convert({
      'app': 'Unsensored Dev',
      'license': 'PolyForm-Noncommercial-1.0.0',
      'exportedAt': DateTime.now().toIso8601String(),
      'platform': {
        'os': Platform.operatingSystem,
        'processors': Platform.numberOfProcessors,
        'is64Bit': true,
      },
      'device': s == null
          ? null
          : {
              'manufacturer': s.manufacturer,
              'model': s.model,
              'soc': s.socModel,
              'android': s.androidRelease,
              'physicalRamGb': s.physicalRamGb,
              'availableRamGb': s.availableRamGb,
              'gpuRenderer': s.gpuRenderer,
              'gpuVendor': s.gpuVendor,
              'dedicatedVramTotalGb': s.dedicatedVramTotalGb,
              'dedicatedVramFreeGb': s.dedicatedVramFreeGb,
              'hasVulkan': s.hasVulkan,
              'vulkanHardwareVersion': s.vulkanHardwareVersion,
              'vulkanProbe': s.vulkanProbe?.toJson(),
              'hasCuda': s.hasCuda,
              'cudaComputeCapability': s.cudaComputeCapability,
              'cudaDriverVersion': s.cudaDriverVersion,
              'pageSizeBytes': s.pageSizeBytes,
              'tier': prof?.tierLabel,
              'thermalLevel': s.thermalLevel.name,
              'thermalCelsius': s.thermalCelsius,
            },
      if (reg != null)
        'backends': {
          'activeLlm': reg.activeLlmBackend.value,
          'activeLlmGpuLayers': reg.activeLlmGpuLayers.value,
          'activeImage': reg.activeImageBackend.value,
          'llmCandidates': [
            for (final b in reg.llmBackends)
              {
                'id': b.id,
                'name': b.displayName,
                'available': b.available,
                'recommended': b.recommended,
                'note': sanitizeDiagnosticText(b.note),
              },
          ],
        },
      'installedModelFiles': installedIds.map(p.basename).toList(),
      'benchmarks': recentResults.map((e) => e.toJson()).toList(),
      'recentLogs': logs,
    });
  }

  Future<File> writeSanitizedReportFile([Directory? targetDir]) async {
    final dir = targetDir ??
        Directory(
          p.join(Directory.systemTemp.path, 'unsensored_dev_diagnostics'),
        );
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final ts = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final out = File(p.join(dir.path, 'unsensored_dev_diagnostic_$ts.json'));
    await out.writeAsString(exportReportJson());
    return out;
  }
}
