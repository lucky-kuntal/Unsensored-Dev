import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../controllers/model_controller.dart';
import '../design/design.dart';
import '../models/device_profile.dart';
import '../services/adaptive_performance_controller.dart';
import '../services/benchmark_engine.dart';
import '../services/device_capability_service.dart';
import '../services/image_generation_service.dart';
import '../services/inference_scheduler.dart';
import '../services/llm_service.dart';
import '../services/model_manager.dart';
import '../services/runtime_backend_registry.dart';
import '../services/thermal_guard.dart';

class PerformanceMonitorScreen extends StatefulWidget {
  const PerformanceMonitorScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<PerformanceMonitorScreen> createState() =>
      _PerformanceMonitorScreenState();
}

class _PerformanceMonitorScreenState extends State<PerformanceMonitorScreen> {
  final _scrollCtrl = ScrollController();
  bool _scrolled = false;
  bool _probingVulkan = false;
  bool _compareVulkan = false;
  String? _selectedBenchTarget;

  late final DeviceCapabilityService _device;
  late final AdaptivePerformanceController _perf;
  late final ThermalGuard _thermal;
  late final InferenceScheduler _scheduler;
  late final LlmService _llm;
  late final ImageGenerationService _imgSvc;
  late final BenchmarkEngine _bench;
  late final ModelController _modelCtrl;
  late final ModelManager _manager;
  late final RuntimeBackendRegistry _registry;

  @override
  void initState() {
    super.initState();
    _device = Get.find<DeviceCapabilityService>();
    _perf = Get.find<AdaptivePerformanceController>();
    _thermal = Get.find<ThermalGuard>();
    _scheduler = Get.find<InferenceScheduler>();
    _llm = Get.find<LlmService>();
    _imgSvc = Get.find<ImageGenerationService>();
    _bench = Get.find<BenchmarkEngine>();
    _modelCtrl = Get.find<ModelController>();
    _manager = Get.find<ModelManager>();
    _registry = Get.find<RuntimeBackendRegistry>();

    _scrollCtrl.addListener(_onScroll);
    final dl = _manager.downloadedModels;
    if (dl.isNotEmpty) {
      _selectedBenchTarget = dl.first;
    }
    _device.refreshLive();
  }

  void _onScroll() {
    final s = _scrollCtrl.offset > 36;
    if (s != _scrolled) setState(() => _scrolled = s);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _probeVulkan() async {
    setState(() => _probingVulkan = true);
    try {
      final probe = await _device.probeVulkanHardware();
      if (mounted) {
        showGlassToast(
          context,
          probe.available
              ? 'Vulkan: ${probe.deviceName}'
              : 'Vulkan probe: ${probe.error}',
          icon: probe.available
              ? Icons.check_circle_rounded
              : Icons.info_outline_rounded,
          iconColor: probe.available ? AppColors.green : AppColors.orange,
        );
      }
    } finally {
      if (mounted) setState(() => _probingVulkan = false);
    }
  }

  Future<void> _runCalibration() async {
    final target = _selectedBenchTarget;
    if (target == null || target.isEmpty) {
      showGlassToast(
        context,
        'Download a model in Models first.',
        icon: Icons.download_rounded,
        iconColor: AppColors.orange,
      );
      return;
    }

    final modelInfo = _modelCtrl.getModelInfo(target);
    try {
      if (modelInfo != null && modelInfo.isImage) {
        final res = await _bench.runImageCalibration(modelInfo);
        if (mounted) {
          showGlassToast(
            context,
            res.stable
                ? 'Image calibration: ${(res.ttftMs / 1000).toStringAsFixed(1)}s'
                : 'Image calibration failed',
            iconColor: res.stable ? AppColors.green : AppColors.red,
          );
        }
      } else {
        final res = await _bench.runLlmCalibration(
          modelFilename: target,
          testVulkanCandidateToo: _compareVulkan,
        );
        if (mounted) {
          showGlassToast(
            context,
            res.stable
                ? '${res.backendName}: ${res.decodeTokensPerSec.toStringAsFixed(1)} tok/s'
                : 'Calibration failed',
            iconColor: res.stable ? AppColors.green : AppColors.red,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        await showGlassAlert(
          context: context,
          title: 'Calibration Error',
          message: e.toString().replaceFirst('Exception: ', ''),
          actions: const [GlassAlertAction(label: 'OK', isDefault: true)],
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = FrostedTopBar.heightOf(context);
    final bottomPad = MediaQuery.viewPaddingOf(context).bottom + 36;

    final body = Stack(
      children: [
        Obx(() {
          final snap = _device.snapshot.value;
          final prof = _device.capabilityProfile.value;
          final pressure = _device.memoryPressure.value;
          final mode = _perf.performanceMode.value;
          final thermal = _thermal.evaluate(mode: mode);
          final job = _scheduler.currentJob.value;
          final benchRunning = _bench.isRunning.value;
          final benchStatus = _bench.statusMessage.value;
          final results = _bench.recentResults;
          final downloaded = _manager.downloadedModels;

          final tierColor = switch (prof?.tier) {
            DeviceTier.flagship => AppColors.green,
            DeviceTier.performance => IosPalette.cyan,
            DeviceTier.standard => IosPalette.blue,
            DeviceTier.entry => AppColors.orange,
            _ => AppColors.red,
          };

          final safetyColor = switch (prof?.gpuSafety) {
            GpuDriverSafety.safe => AppColors.green,
            GpuDriverSafety.cautionUnified => AppColors.orange,
            _ => AppColors.red,
          };

          final rssMb = snap != null && snap.processRssBytes > 0
              ? (snap.processRssBytes / (1024 * 1024)).toStringAsFixed(0)
              : 'N/A';

          final usedMemFraction = snap != null && snap.physicalRamBytes > 0
              ? (1.0 -
                      (snap.effectiveAvailableRamBytes /
                          snap.physicalRamBytes))
                  .clamp(0.0, 1.0)
              : 0.0;

          return ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: ListView(
              controller: _scrollCtrl,
              padding: EdgeInsets.only(top: topInset + 6, bottom: bottomPad),
              children: [
                LargeTitle(
                  'Performance',
                  subtitle: 'Device Intelligence, Thermal & Calibration',
                  trailing: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: GlassIconButton(
                      icon: Icons.refresh_rounded,
                      size: 36,
                      iconSize: 19,
                      tooltip: 'Refresh Telemetry',
                      onPressed: () {
                        Haptics.tick();
                        _device.refreshFull();
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 6),

                // ── Device Intelligence Profile ──────────────────
                InsetGroup(
                  header: 'Device Intelligence Profile',
                  footer: prof?.warnings.isNotEmpty == true
                      ? prof!.warnings.join(' ')
                      : null,
                  dividerIndent: 58,
                  children: [
                    IosRow(
                      leading: IconTile(
                        Icons.memory_rounded,
                        color: tierColor,
                      ),
                      title: snap == null
                          ? 'Detecting Hardware…'
                          : '${snap.manufacturer} ${snap.model}',
                      subtitle: snap == null
                          ? 'Polling native bridge'
                          : '${snap.sdkInt > 0 ? "SoC" : "CPU"}: '
                              '${snap.socModel.isNotEmpty ? snap.socModel : snap.hardware} · '
                              '${snap.sdkInt > 0 ? "Android ${snap.androidRelease} (API ${snap.sdkInt})" : snap.androidRelease}',
                      chevron: false,
                      trailing: TagCapsule(
                        prof?.tierLabel ?? 'Probing',
                        color: tierColor,
                      ),
                    ),
                    if (snap != null) ...[
                      IosRow(
                        leading: const IconTile(
                          Icons.developer_board_rounded,
                          color: IosPalette.blue,
                        ),
                        title: '${snap.cpuCoreCount} CPU Cores (${snap.performanceCoreCount} Perf)',
                        subtitle: [
                          if (snap.hasNeon ||
                              snap.hasDotProd ||
                              snap.hasFp16 ||
                              snap.hasI8mm ||
                              snap.hasSve)
                            'ISAs: ${[
                              if (snap.hasNeon) 'NEON',
                              if (snap.hasDotProd) 'DotProd',
                              if (snap.hasFp16) 'FP16',
                              if (snap.hasI8mm) 'I8MM',
                              if (snap.hasSve) 'SVE',
                            ].join(' · ')}',
                          'Page ${snap.pageSizeBytes}B',
                        ].join(' · '),
                        chevron: false,
                      ),
                      IosRow(
                        leading: IconTile(
                          Icons.videogame_asset_rounded,
                          color: safetyColor,
                        ),
                        title: snap.gpuRenderer.isNotEmpty
                            ? snap.gpuRenderer
                            : 'GPU Renderer Unknown',
                        subtitle: prof?.gpuSafetyReason ?? '',
                        chevron: false,
                        trailing: TagCapsule(
                          prof?.gpuSafety.name ?? 'unknown',
                          color: safetyColor,
                        ),
                      ),
                      if (snap.vulkanProbe != null)
                        IosRow(
                          title: 'Native Vulkan Probe',
                          subtitle: snap.vulkanProbe!.available
                              ? '${snap.vulkanProbe!.deviceName} · API ${VulkanProbeSummary.formatVersion(snap.vulkanProbe!.driverApiVersion)} · subgroup ${snap.vulkanProbe!.subgroupSize}'
                              : snap.vulkanProbe!.error,
                          chevron: false,
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                        child: CapsuleButton(
                          label: _probingVulkan
                              ? 'Probing Vulkan JNI…'
                              : 'Run Native C++ Vulkan Probe',
                          icon: Icons.biotech_rounded,
                          style: CapsuleStyle.tinted,
                          expand: true,
                          onPressed: _probingVulkan ? null : _probeVulkan,
                        ),
                      ),
                    ],
                  ],
                ),

                // ── Live Memory, Thermal & Storage ───────────────
                if (snap != null && prof != null)
                  InsetGroup(
                    header: 'Live Telemetry & Memory Budget',
                    footer: thermal.message,
                    dividerIndent: 16,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'RAM Used vs Physical',
                                  style: AppType.subhead.copyWith(
                                    color: context.text,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${snap.availableRamGb.toStringAsFixed(2)} GB free / ${snap.physicalRamGb.toStringAsFixed(1)} GB',
                                  style: AppType.footnote
                                      .copyWith(color: context.textM),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            CapsuleProgress(
                              value: usedMemFraction,
                              color: usedMemFraction > 0.85
                                  ? AppColors.red
                                  : usedMemFraction > 0.72
                                      ? AppColors.orange
                                      : AppColors.green,
                              height: 7,
                            ),
                          ],
                        ),
                      ),
                      IosRow(
                        title: 'Safe Inference Budget',
                        subtitle:
                            'Excludes ${(prof.osReserveBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB OS reserve · Pressure: ${pressure.name}',
                        value:
                            '${prof.safeInferenceMemoryGb.toStringAsFixed(2)} GB',
                        chevron: false,
                      ),
                      IosRow(
                        title: 'App Native Process Memory (VmRSS)',
                        subtitle:
                            snap.isLowMemory ? 'Android Low-Memory Flag SET' : 'Android Low-Memory Flag Clear',
                        value: '$rssMb MB',
                        chevron: false,
                      ),
                      IosRow(
                        title: 'Thermal & Battery Guard',
                        subtitle:
                            'Battery ${snap.batteryLevel}%${snap.isCharging ? " (Charging)" : ""}'
                            '${snap.batteryTempCelsius != null ? " · ${snap.batteryTempCelsius!.toStringAsFixed(1)}°C" : ""}'
                            '${snap.isPowerSaveMode ? " · Power Saver ON" : ""}',
                        value: snap.thermalCelsius != null
                            ? '${snap.thermalLevel.name.toUpperCase()} (${snap.thermalCelsius!.toStringAsFixed(0)}°C)'
                            : snap.thermalLevel.name.toUpperCase(),
                        chevron: false,
                      ),
                      IosRow(
                        title: 'Free Internal Storage',
                        value: '${snap.internalFreeGb.toStringAsFixed(1)} GB',
                        chevron: false,
                      ),
                    ],
                  ),

                // ── Orchestrator & Active Runtime ────────────────
                InsetGroup(
                  header: 'Active Orchestrator & Runtimes',
                  dividerIndent: 58,
                  children: [
                    IosRow(
                      leading: IconTile(
                        Icons.sync_rounded,
                        color: job.isActive ? AppColors.orange : AppColors.green,
                      ),
                      title: 'Job Lifecycle: ${job.state.name.toUpperCase()}',
                      subtitle: job.statusMessage.isNotEmpty
                          ? job.statusMessage
                          : 'Single-flight resource mutex idle',
                      chevron: false,
                      trailing: job.isActive
                          ? TagCapsule(
                              '${(job.progress * 100).round()}%',
                              color: AppColors.orange,
                            )
                          : null,
                    ),
                    IosRow(
                      leading: IconTile(
                        Icons.chat_rounded,
                        color: _llm.isLoaded.value
                            ? AppColors.green
                            : context.textD,
                      ),
                      title: _llm.isLoaded.value
                          ? _llm.loadedModelFilename
                          : 'LLM Engine Unloaded',
                      subtitle: _llm.isLoaded.value
                          ? 'Active: ${_llm.activeBackendLabel.value} (${_llm.activeGpuLayers.value} GPU layers) · '
                              'ctx ${_llm.activeContextSize.value} · KV ${_llm.activeKvCacheType.value}'
                              '${_llm.lastGenerationSpeed.value > 0 ? " · ${_llm.lastGenerationSpeed.value.toStringAsFixed(1)} tok/s" : ""}'
                          : 'Verified runtime backends ready via llama.cpp v1.1.0-2',
                      chevron: false,
                    ),
                    IosRow(
                      leading: IconTile(
                        Icons.image_rounded,
                        color: _imgSvc.isLoaded.value
                            ? IosPalette.cyan
                            : context.textD,
                      ),
                      title: _imgSvc.isLoaded.value
                          ? _imgSvc.loadedModelName.value
                          : 'Diffusion Engine Unloaded',
                      subtitle: _imgSvc.isLoaded.value
                          ? 'Running on ${_registry.activeImageBackend.value}'
                          : 'stable-diffusion.cpp available offline on CPU arm64-v8a',
                      chevron: false,
                    ),
                  ],
                ),

                // ── Real On-Device Benchmark & Calibration ───────
                InsetGroup(
                  header: 'On-Device Calibration & Benchmark',
                  footer:
                      'Measures actual model load time, TTFT, decode tok/s, process RSS delta, and thermal impact — zero simulated numbers.',
                  dividerIndent: 16,
                  children: [
                    if (downloaded.isEmpty)
                      IosRow(
                        title: 'No Downloaded Model Found',
                        subtitle:
                            'Download any LLM GGUF or Image checkpoint in Models to run calibration.',
                        onTap: () => Get.toNamed('/models'),
                      )
                    else ...[
                      IosRow(
                        title: 'Benchmark Target Model',
                        subtitle: _selectedBenchTarget ?? downloaded.first,
                        onTap: () => _pickBenchmarkTarget(context, downloaded),
                      ),
                      if (snap?.hasVulkan == true)
                        IosRow(
                          title: 'Compare Experimental Vulkan GPU',
                          subtitle:
                              'Tests Vulkan vs CPU and switches default ONLY if >15% faster & stable',
                          chevron: false,
                          trailing: IosSwitch(
                            value: _compareVulkan,
                            activeColor: AppColors.orange,
                            onChanged: (v) =>
                                setState(() => _compareVulkan = v),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (benchRunning) ...[
                              const CapsuleProgress(value: null, height: 6),
                              const SizedBox(height: 8),
                              Text(
                                benchStatus,
                                style: AppType.footnote
                                    .copyWith(color: context.textM),
                              ),
                              const SizedBox(height: 10),
                            ],
                            CapsuleButton(
                              label: benchRunning
                                  ? 'Calibration Running…'
                                  : 'Run Real On-Device Calibration',
                              icon: Icons.speed_rounded,
                              style: CapsuleStyle.filled,
                              expand: true,
                              onPressed: benchRunning || job.isActive
                                  ? null
                                  : _runCalibration,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),

                // ── Calibration Results History ──────────────────
                if (results.isNotEmpty)
                  InsetGroup(
                    header: 'Recorded Benchmarks (${results.length})',
                    dividerIndent: 16,
                    children: [
                      for (final r in results.take(8))
                        IosRow(
                          title: '${r.workloadName} · ${r.backendName}',
                          subtitle: r.stable
                              ? 'Load ${r.loadLatencyMs}ms · First ${r.ttftMs}ms · '
                                  '${r.decodeTokensPerSec.toStringAsFixed(1)} tok/s · Thermal ${r.thermalBefore}→${r.thermalAfter}'
                              : 'Failed (${r.backendName}): ${r.error ?? "unstable"}',
                          chevron: false,
                          trailing: TagCapsule(
                            r.stable ? 'Stable' : 'Failed',
                            color: r.stable ? AppColors.green : AppColors.red,
                          ),
                        ),
                    ],
                  ),

                // ── Sanitized Diagnostic Report Export ───────────
                InsetGroup(
                  header: 'Sanitized Diagnostic Report',
                  footer:
                      'Includes hardware profile, active compute backends, calibration benchmarks, and redacted logs. Zero prompts, chats, or user directories.',
                  dividerIndent: 16,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Expanded(
                            child: CapsuleButton(
                              label: 'Copy JSON Report',
                              icon: Icons.copy_rounded,
                              style: CapsuleStyle.tinted,
                              expand: true,
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: _bench.exportReportJson()),
                                );
                                showGlassToast(
                                  context,
                                  'Sanitized diagnostic JSON copied',
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: CapsuleButton(
                              label: 'Save JSON File',
                              icon: Icons.download_rounded,
                              style: CapsuleStyle.filled,
                              expand: true,
                              onPressed: () async {
                                final file =
                                    await _bench.writeSanitizedReportFile();
                                if (!context.mounted) return;
                                showGlassToast(
                                  context,
                                  'Saved ${file.uri.pathSegments.last}',
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: FrostedTopBar(
            leading: widget.embedded
                ? null
                : GlassIconButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    iconSize: 18,
                    tooltip: 'Back',
                    onPressed: Get.back,
                  ),
            title: 'Performance',
            showTitle: _scrolled,
          ),
        ),
      ],
    );

    if (widget.embedded) return body;
    return Scaffold(backgroundColor: context.bg, body: body);
  }

  void _pickBenchmarkTarget(BuildContext context, List<String> downloaded) {
    showGlassSheet(
      context: context,
      builder: (sheetCtx) => SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHeader(title: 'Select Model to Benchmark'),
            InsetGroup(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              dividerIndent: 58,
              children: [
                for (final f in downloaded)
                  IosRow(
                    leading: IconTile(
                      Icons.model_training_rounded,
                      color: f == _selectedBenchTarget
                          ? AppColors.green
                          : IosPalette.blue,
                    ),
                    title: _modelCtrl.getModelInfo(f)?.name ?? f,
                    subtitle: f,
                    trailing: f == _selectedBenchTarget
                        ? const Icon(Icons.check_rounded, color: AppColors.green)
                        : null,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      setState(() => _selectedBenchTarget = f);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
