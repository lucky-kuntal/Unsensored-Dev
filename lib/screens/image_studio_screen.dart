import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:llamadart/llamadart.dart';

import '../controllers/model_controller.dart';
import '../design/design.dart';
import '../features/studio/image_aspect_presets.dart';
import '../features/studio/image_enhance_service.dart';
import '../features/studio/lora_manager_service.dart';
import '../features/studio/lora_sheet.dart';
import '../models/ai_model_info.dart';
import '../models/generated_image_record.dart';
import '../services/adaptive_performance_controller.dart';
import '../services/content_safety_service.dart';
import '../services/device_capability_service.dart';
import '../services/image_generation_service.dart';
import '../services/inference_scheduler.dart';
import '../services/model_compatibility_service.dart';
import '../services/model_manager.dart';
import '../services/prompt_assistant_service.dart';
import '../services/thermal_guard.dart';

class ImageStudioScreen extends StatefulWidget {
  const ImageStudioScreen({
    super.key,
    this.embedded = false,
    this.onOpenModelsTab,
  });

  final bool embedded;
  final VoidCallback? onOpenModelsTab;

  @override
  State<ImageStudioScreen> createState() => _ImageStudioScreenState();
}

class _ImageStudioScreenState extends State<ImageStudioScreen> {
  final _scrollCtrl = ScrollController();
  final _promptCtrl = TextEditingController();
  final _negPromptCtrl = TextEditingController(
    text: 'blurry, low quality, deformed, watermark, text, extra limbs',
  );
  final _seedCtrl = TextEditingController();
  final _customWCtrl = TextEditingController(text: '512');
  final _customHCtrl = TextEditingController(text: '512');

  bool _scrolled = false;
  StreamSubscription<int>? _reselectSub;

  String? _selectedModelId;
  String _mode = 'txt2img'; // txt2img | img2img
  String? _refImagePath;
  double _denoiseStrength = 0.62;
  bool _img2imgConsent = false;
  String _aspectId = '1:1';
  double _steps = 4;
  double _cfgScale = 1.5;
  bool _useRandomSeed = true;
  bool _useVaeTiling = true;
  bool _showNegativePrompt = false;
  bool _enhancingPrompt = false;
  String? _promptSourceLabel;

  late final ImageGenerationService _imgSvc;
  late final ModelController _modelCtrl;
  late final ModelManager _manager;
  late final AdaptivePerformanceController _perfCtrl;
  late final ThermalGuard _thermalGuard;
  late final ContentSafetyService _safety;
  late final InferenceScheduler _scheduler;
  late final DeviceCapabilityService _device;
  late final ModelCompatibilityService _compat;

  @override
  void initState() {
    super.initState();
    _imgSvc = Get.find<ImageGenerationService>();
    _modelCtrl = Get.find<ModelController>();
    _manager = Get.find<ModelManager>();
    _perfCtrl = Get.find<AdaptivePerformanceController>();
    _thermalGuard = Get.find<ThermalGuard>();
    _safety = Get.find<ContentSafetyService>();
    _scheduler = Get.find<InferenceScheduler>();
    _device = Get.find<DeviceCapabilityService>();
    _compat = Get.find<ModelCompatibilityService>();

    _scrollCtrl.addListener(_onScroll);
    _reselectSub = TabReselect.stream.listen((tab) {
      if (tab == 1 && _scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
        );
      }
    });

    _syncInitialModel();
  }

  void _syncInitialModel() {
    final loadedId = _imgSvc.loadedModelId.value;
    if (loadedId.isNotEmpty) {
      _selectedModelId = loadedId;
      _applyModelDefaults(_modelCtrl.getModelById(loadedId));
      return;
    }
    final ready = _readyImageModels();
    if (ready.isNotEmpty) {
      _selectedModelId = ready.first.id;
      _applyModelDefaults(ready.first);
    } else if (_modelCtrl.imageCatalog.isNotEmpty) {
      _selectedModelId = _modelCtrl.imageCatalog.first.id;
      _applyModelDefaults(_modelCtrl.imageCatalog.first);
    }
  }

  void _applyModelDefaults(AiModelInfo? model) {
    if (model == null) return;
    setState(() {
      _steps = (model.defaultSteps ?? (model.isDistilled ? 4 : 16))
          .toDouble()
          .clamp(1.0, 30.0);
      _cfgScale =
          (model.defaultCfgScale ?? (model.isDistilled ? 1.8 : 6.0))
              .clamp(1.0, 12.0);
      // 1-step distilled SDXS-512 was trained exclusively at 512x512 (1:1).
      if (model.architecture.toLowerCase().contains('sdxs')) {
        _aspectId = '1:1';
      }
    });
  }

  void _onScroll() {
    final s = _scrollCtrl.offset > 36;
    if (s != _scrolled) setState(() => _scrolled = s);
  }

  @override
  void dispose() {
    _reselectSub?.cancel();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _promptCtrl.dispose();
    _negPromptCtrl.dispose();
    _seedCtrl.dispose();
    _customWCtrl.dispose();
    _customHCtrl.dispose();
    super.dispose();
  }

  List<AiModelInfo> _readyImageModels() {
    return _modelCtrl.imageCatalog
        .where(
          (m) =>
              _manager.isModelDownloaded(m) &&
              _manager.areRequiredComponentsDownloaded(m),
        )
        .toList(growable: false);
  }

  AiModelInfo? _currentModel() {
    final ready = _readyImageModels();
    if (_selectedModelId != null) {
      for (final m in _modelCtrl.imageCatalog) {
        if (m.id == _selectedModelId) return m;
      }
    }
    if (ready.isNotEmpty) return ready.first;
    if (_modelCtrl.imageCatalog.isNotEmpty) return _modelCtrl.imageCatalog.first;
    return null;
  }

  ({int w, int h}) _baseDimensionsForAspect() {
    final maxDim =
        _device.capabilityProfile.value?.maxSafeImageDimension ?? 512;
    final cap = maxDim.clamp(256, 1024);
    final option = ImageAspectPresets.byId(_aspectId);
    final res = option.resolveDimensions(
      maxDimension: cap,
      customWidth: int.tryParse(_customWCtrl.text.trim()),
      customHeight: int.tryParse(_customHCtrl.text.trim()),
    );
    return (w: res.$1, h: res.$2);
  }

  void _openModelsForImages() {
    if (widget.onOpenModelsTab != null) {
      widget.onOpenModelsTab!();
    } else {
      Get.toNamed('/models');
    }
  }

  Future<void> _loadSelectedCheckpoint(AiModelInfo model) async {
    final ckptPath = _manager.getModelPath(model.filename);
    if (!File(ckptPath).existsSync()) {
      showGlassToast(
        context,
        'Download ${model.name} first from Models.',
        icon: Icons.download_rounded,
        iconColor: AppColors.orange,
      );
      return;
    }
    if (!_manager.areRequiredComponentsDownloaded(model)) {
      showGlassToast(
        context,
        'Required decoder component missing. Re-download in Models.',
        icon: Icons.warning_amber_rounded,
        iconColor: AppColors.orange,
      );
      return;
    }

    final comps = [
      for (final c in model.requiredComponents)
        if (File(_manager.getModelPathByFilename(c.filename)).existsSync())
          _manager.getModelPathByFilename(c.filename),
    ];

    try {
      await _imgSvc.loadModel(
        model: model,
        checkpointPath: ckptPath,
        componentPaths: comps,
      );
      if (mounted) {
        showGlassToast(context, '${model.name} loaded');
      }
    } catch (e) {
      if (mounted) {
        await showGlassAlert(
          context: context,
          title: 'Image Checkpoint Not Loaded',
          message: e.toString().replaceFirst('Exception: ', ''),
          actions: const [GlassAlertAction(label: 'OK', isDefault: true)],
        );
      }
    }
  }

  Future<void> _generate() async {
    FocusScope.of(context).unfocus();
    final model = _currentModel();
    if (model == null) {
      _openModelsForImages();
      return;
    }
    if (!_manager.isModelDownloaded(model) ||
        !_manager.areRequiredComponentsDownloaded(model)) {
      if (mounted) {
        showGlassToast(
          context,
          'Download ${model.name} in Models first',
          icon: Icons.download_rounded,
          iconColor: AppColors.orange,
        );
      }
      _openModelsForImages();
      return;
    }

    final prompt = _promptCtrl.text.trim();
    final safetyCheck = _safety.checkPrompt(prompt, isImagePrompt: true);
    if (!safetyCheck.allowed) {
      if (mounted) {
        await showGlassAlert(
          context: context,
          title: 'Content Safeguard',
          message: safetyCheck.blockReason ?? 'Blocked by content safeguard.',
          actions: [
            if (!_safety.isAdultConfirmed.value &&
                (safetyCheck.blockReason ?? '').contains('18+'))
              GlassAlertAction(
                label: 'Open Settings',
                onPressed: () => Get.toNamed('/settings'),
              ),
            const GlassAlertAction(label: 'OK', isDefault: true),
          ],
        );
      }
      return;
    }

    final dims = _baseDimensionsForAspect();
    final seed = _useRandomSeed ? null : int.tryParse(_seedCtrl.text.trim());

    try {
      final GeneratedImageRecord rec;
      if (_mode == 'img2img') {
        final refPath = _refImagePath;
        if (refPath == null || !File(refPath).existsSync()) {
          if (mounted) {
            showGlassToast(context, 'Select a reference image for Img2Img.');
          }
          return;
        }
        rec = await _imgSvc.generateImageToImage(
          model: model,
          sourceImagePath: refPath,
          prompt: prompt,
          negativePrompt: _negPromptCtrl.text.trim(),
          denoiseStrength: _denoiseStrength,
          width: dims.w,
          height: dims.h,
          steps: _steps.round(),
          cfgScale: _cfgScale,
          seed: seed,
          useVaeTiling: _useVaeTiling,
          hasExplicitSubjectConsent: _img2imgConsent,
          aspectPresetId: _aspectId,
        );
      } else {
        rec = await _imgSvc.generateImage(
          model: model,
          prompt: prompt,
          negativePrompt: _negPromptCtrl.text.trim(),
          width: dims.w,
          height: dims.h,
          steps: _steps.round(),
          cfgScale: _cfgScale,
          seed: seed,
          useVaeTiling: _useVaeTiling,
        );
      }
      _seedCtrl.text = rec.seed.toString();
      if (mounted) {
        showGlassToast(
          context,
          'Generated in ${(rec.elapsedMs / 1000).toStringAsFixed(1)}s',
        );
      }
    } catch (e) {
      if (mounted && !e.toString().contains('Cancelled')) {
        await showGlassAlert(
          context: context,
          title: 'Generation Failed',
          message: e.toString().replaceFirst('Exception: ', ''),
          actions: const [GlassAlertAction(label: 'OK', isDefault: true)],
        );
      }
    }
  }

  Future<void> _pickReferenceImage() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path != null && path.isNotEmpty) {
      setState(() {
        _refImagePath = path;
        _mode = 'img2img';
      });
    }
  }

  Future<void> _enhancePromptIdea() async {
    final raw = _promptCtrl.text.trim();
    if (raw.isEmpty) {
      if (mounted) showGlassToast(context, 'Enter a short prompt idea first');
      return;
    }
    setState(() => _enhancingPrompt = true);
    try {
      PromptAssistantService? pa;
      try {
        pa = Get.find<PromptAssistantService>();
      } catch (_) {
        pa = PromptAssistantService();
      }
      final res = await pa.enhancePrompt(rawInput: raw);
      if (!mounted) return;
      _promptCtrl.text = res.positivePrompt;
      if (res.negativePrompt.isNotEmpty) {
        _negPromptCtrl.text = res.negativePrompt;
      }
      setState(() => _promptSourceLabel = res.sourceLabel);
    } catch (e) {
      if (mounted) showGlassToast(context, 'Prompt assist error: $e');
    } finally {
      if (mounted) setState(() => _enhancingPrompt = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = FrostedTopBar.heightOf(context);
    final bottomPad = MediaQuery.viewPaddingOf(context).bottom +
        (widget.embedded ? Metrics.tabBarHeight + 36 : 32);

    final body = Stack(
      children: [
        Obx(() {
          // Reactive subscriptions for runtime state, downloaded files, device telemetry, history
          _manager.tick.value;
          _manager.downloadedModels.length;
          final caps = _imgSvc.runtimeCaps.value;
          final loadedCaps = _imgSvc.loadedCapabilities.value;
          final isLoaded = _imgSvc.isLoaded.value;
          final isLoading = _imgSvc.isLoadingModel.value;
          final isGenerating = _imgSvc.isGenerating.value;
          final progress = _imgSvc.progressFraction.value;
          final status = _imgSvc.statusMessage.value;
          final step = _imgSvc.currentStep.value;
          final totalSteps = _imgSvc.totalSteps.value;
          final history = _imgSvc.history;
          final perfMode = _perfCtrl.performanceMode.value;
          final thermal = _thermalGuard.evaluate(mode: perfMode);
          final schedulerBusy = _scheduler.isBusy;

          final readyModels = _readyImageModels();
          final selected = _currentModel();
          final dims = _baseDimensionsForAspect();
          final resolvedCfg = _perfCtrl.resolveImageConfig(
            requestedWidth: dims.w,
            requestedHeight: dims.h,
            requestedSteps: _steps.round(),
            requestedCfg: _cfgScale,
            isDistilled: selected?.isDistilled ?? false,
          );
          final latencyEst = selected != null
              ? ImageGenerationService.estimateLatency(
                  model: selected,
                  width: resolvedCfg.width,
                  height: resolvedCfg.height,
                  steps: resolvedCfg.steps,
                  cfgScale: _cfgScale,
                  isMobileCpu: resolvedCfg.device == ComputeDevice.cpu &&
                      (_device.snapshot.value?.sdkInt ?? 0) > 0,
                )
              : null;

          final isSelectedReady = selected != null &&
              _manager.isModelDownloaded(selected) &&
              _manager.areRequiredComponentsDownloaded(selected);
          final isSelectedLoaded =
              isLoaded && selected != null && _imgSvc.loadedModelId.value == selected.id;

          return ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: ListView(
              controller: _scrollCtrl,
              padding: EdgeInsets.only(top: topInset + 6, bottom: bottomPad),
              children: [
                LargeTitle(
                  'Studio',
                  subtitle: 'Offline Stable Diffusion Engine',
                  trailing: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: GlassIconButton(
                      icon: Icons.monitor_heart_rounded,
                      size: 36,
                      iconSize: 18,
                      tooltip: 'Performance Monitor',
                      onPressed: () {
                        Haptics.tick();
                        Get.toNamed('/monitor');
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 6),

                // ── Runtime & Honest Capability Card ─────────────
                InsetGroup(
                  header: 'Image Runtime',
                  footer:
                      'Text-to-Image, Image-to-Image, LoRA adapters, and local enhancement run privately via stable-diffusion.cpp.',
                  dividerIndent: 58,
                  children: [
                    IosRow(
                      leading: IconTile(
                        Icons.auto_awesome_rounded,
                        color: caps?.isSupported == true
                            ? (isLoaded ? AppColors.green : IosPalette.cyan)
                            : AppColors.red,
                      ),
                      title: caps == null
                          ? 'Probing Diffusion Runtime...'
                          : caps.isSupported
                              ? (isLoaded
                                  ? _imgSvc.loadedModelName.value
                                  : 'Runtime Ready (No Checkpoint Loaded)')
                              : 'Runtime Unavailable',
                      subtitle: caps == null
                          ? 'Checking bundled native libraries'
                          : caps.isSupported
                              ? 'Backend: ${loadedCaps?.backendName ?? caps.backendName ?? "CPU"} · '
                                  'v${caps.runtimeVersion ?? "0.4.0"}'
                              : (caps.unsupportedReason ?? 'Not supported on this ABI'),
                      chevron: false,
                      trailing: isLoaded
                          ? CapsuleButton(
                              label: 'Unload',
                              style: CapsuleStyle.tinted,
                              color: AppColors.orange,
                              compact: true,
                              onPressed: isGenerating
                                  ? null
                                  : () {
                                      Haptics.select();
                                      _imgSvc.unloadModel();
                                    },
                            )
                          : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          TagCapsule(
                            'Txt2Img Ready',
                            color: caps?.isSupported == true
                                ? AppColors.green
                                : AppColors.red,
                            icon: Icons.image_rounded,
                          ),
                          const TagCapsule(
                            'VAE Tiling',
                            color: IosPalette.blue,
                            icon: Icons.grid_on_rounded,
                          ),
                          TagCapsule(
                            'Img2Img Ready',
                            color: caps?.isSupported == true || Platform.isWindows || Platform.isAndroid
                                ? AppColors.green
                                : context.textM,
                            icon: Icons.edit_rounded,
                          ),
                          TagCapsule(
                            'Cap: ${resolvedCfg.width}×${resolvedCfg.height} @ ${resolvedCfg.steps}s',
                            color: context.textM,
                          ),
                          if (selected != null)
                            TagCapsule(
                              ImageGenerationService.resolveSamplingPreset(selected).label,
                              color: IosPalette.cyan,
                              icon: Icons.tune_rounded,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),

                // ── Checkpoint Selector ──────────────────────────
                InsetGroup(
                  header: 'Checkpoint',
                  dividerIndent: 58,
                  children: [
                    if (readyModels.isEmpty)
                      IosRow(
                        leading: const IconTile(
                          Icons.download_for_offline_rounded,
                          color: AppColors.orange,
                        ),
                        title: 'No Offline Image Model Downloaded',
                        subtitle:
                            'Download SDXS-512, SD-Turbo, or SD 1.5 GGUF from Models.',
                        onTap: _openModelsForImages,
                      )
                    else
                      IosRow(
                        leading: IconTile(
                          Icons.layers_rounded,
                          color: isSelectedLoaded
                              ? AppColors.green
                              : IosPalette.blue,
                        ),
                        title: selected?.name ?? 'Select Checkpoint',
                        subtitle: selected == null
                            ? null
                            : '${selected.quantization} · ${selected.sizeGb.toStringAsFixed(2)} GB · '
                                '${_compat.evaluateCatalogModel(selected).badgeLabel}',
                        trailing: selected != null && !isSelectedLoaded
                            ? CapsuleButton(
                                label: isLoading ? 'Loading…' : 'Load',
                                style: CapsuleStyle.tinted,
                                compact: true,
                                onPressed: isLoading || isGenerating
                                    ? null
                                    : () => _loadSelectedCheckpoint(selected),
                              )
                            : isSelectedLoaded
                                ? const TagCapsule('Loaded', color: AppColors.green)
                                : null,
                        onTap: () => _showCheckpointPicker(context, readyModels),
                      ),
                    if (_modelCtrl.imageCatalog.isNotEmpty)
                      IosRow(
                        leading: const IconTile(
                          Icons.add_photo_alternate_outlined,
                          color: IosPalette.cyan,
                        ),
                        title: 'Browse & Download Image Models',
                        subtitle:
                            '${readyModels.length} of ${_modelCtrl.imageCatalog.length} checkpoints ready offline',
                        onTap: _openModelsForImages,
                      ),
                  ],
                ),

                // ── Mode Switcher (Txt2Img / Img2Img) ────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: PillSegmentedControl<String>(
                    value: _mode,
                    onChanged: (v) => setState(() => _mode = v),
                    segments: const [
                      Segment('txt2img', 'Text to Image'),
                      Segment('img2img', 'Image to Image'),
                    ],
                  ),
                ),

                if (_mode == 'img2img')
                  InsetGroup(
                    header: 'Reference Photo & Strength',
                    footer:
                        'Preserve (0.35) keeps original framing; Transform (0.62) blends style; Reimagine (0.82) remixes freely.',
                    dividerIndent: 16,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (_refImagePath != null &&
                                    File(_refImagePath!).existsSync())
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.file(
                                      File(_refImagePath!),
                                      width: 64,
                                      height: 64,
                                      fit: BoxFit.cover,
                                    ),
                                  )
                                else
                                  Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(
                                      color: context.surface,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      Icons.image_outlined,
                                      color: context.textD,
                                    ),
                                  ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _refImagePath != null
                                            ? _refImagePath!
                                                .split(RegExp(r'[/\\]'))
                                                .last
                                            : 'No Reference Selected',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppType.subhead.copyWith(
                                          color: context.text,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        children: [
                                          CapsuleButton(
                                            label: _refImagePath == null
                                                ? 'Pick Photo'
                                                : 'Change',
                                            icon: Icons.photo_library_outlined,
                                            style: CapsuleStyle.tinted,
                                            compact: true,
                                            onPressed: _pickReferenceImage,
                                          ),
                                          if (_refImagePath != null)
                                            CapsuleButton(
                                              label: 'Clear',
                                              style: CapsuleStyle.tinted,
                                              color: AppColors.red,
                                              compact: true,
                                              onPressed: () => setState(
                                                () => _refImagePath = null,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final p in const [
                                  ('Preserve', 0.35),
                                  ('Transform', 0.62),
                                  ('Reimagine', 0.82),
                                ])
                                  ChoiceChip(
                                    label: Text('${p.$1} (${p.$2})'),
                                    selected:
                                        (_denoiseStrength - p.$2).abs() < 0.04,
                                    onSelected: (_) => setState(
                                      () => _denoiseStrength = p.$2,
                                    ),
                                  ),
                              ],
                            ),
                            Slider(
                              value: _denoiseStrength,
                              min: 0.15,
                              max: 0.92,
                              divisions: 77,
                              onChanged: (v) =>
                                  setState(() => _denoiseStrength = v),
                            ),
                          ],
                        ),
                      ),
                      IosRow(
                        title: 'Rights & Subject Consent',
                        subtitle:
                            'Confirm you own or have permission to edit this photo.',
                        chevron: false,
                        trailing: IosSwitch(
                          value: _img2imgConsent,
                          onChanged: (v) =>
                              setState(() => _img2imgConsent = v),
                        ),
                      ),
                    ],
                  ),

                // ── Prompt & Generation Settings ─────────────────
                InsetGroup(
                  header: 'Prompt',
                  footer: isGenerating || isLoading
                      ? status
                      : thermal.action == ThermalAction.nominal
                          ? 'Effective execution: ${resolvedCfg.width}×${resolvedCfg.height}, '
                              '${resolvedCfg.steps} steps, ${resolvedCfg.threads} CPU threads.'
                          : '${thermal.message} (${resolvedCfg.width}×${resolvedCfg.height}, '
                              'max ${resolvedCfg.steps} steps, ${resolvedCfg.threads}t)',
                  dividerIndent: 16,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _promptCtrl,
                            maxLines: 4,
                            minLines: 2,
                            style: AppType.body.copyWith(color: context.text),
                            decoration: InputDecoration(
                              hintText:
                                  'Describe the image to synthesize offline (English works best)…',
                              hintStyle: AppType.callout.copyWith(
                                color: context.textD,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                CapsuleButton(
                                  label: _enhancingPrompt
                                      ? 'Expanding…'
                                      : 'Smart Prompt',
                                  icon: Icons.auto_fix_high_rounded,
                                  style: CapsuleStyle.tinted,
                                  color: IosPalette.cyan,
                                  compact: true,
                                  onPressed: _enhancingPrompt
                                      ? null
                                      : _enhancePromptIdea,
                                ),
                                const SizedBox(width: 8),
                                _PromptChip(
                                  label: 'Obsidian Tech',
                                  onTap: () => _promptCtrl.text =
                                      'minimalist obsidian glass monolith floating above dark water, studio rim lighting, architectural photography, crisp 8k details',
                                ),
                                const SizedBox(width: 6),
                                _PromptChip(
                                  label: 'Cyber Portrait',
                                  onTap: () => _promptCtrl.text =
                                      'moody monochrome cyberpunk engineer in rain reflection, neon white rim light, shallow depth of field, 35mm lens',
                                ),
                                const SizedBox(width: 6),
                                _PromptChip(
                                  label: 'Botanical Ink',
                                  onTap: () => _promptCtrl.text =
                                      'fine-line architectural botanical illustration of desert agave, high contrast ink on matte charcoal paper',
                                ),
                              ],
                            ),
                          ),
                          if (_promptSourceLabel != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                _promptSourceLabel!,
                                style: AppType.caption2.copyWith(
                                  color: IosPalette.cyan,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IosRow(
                      title: 'Negative Prompt',
                      subtitle: _showNegativePrompt ? 'Tap to collapse' : _negPromptCtrl.text,
                      onTap: () => setState(
                        () => _showNegativePrompt = !_showNegativePrompt,
                      ),
                    ),
                    if (_showNegativePrompt)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: TextField(
                          controller: _negPromptCtrl,
                          maxLines: 2,
                          style: AppType.footnote.copyWith(color: context.text),
                          decoration: const InputDecoration(
                            hintText: 'Artifacts to avoid (blur, watermark...)',
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Aspect Ratio',
                                style: AppType.subhead.copyWith(
                                  color: context.text,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${dims.w}×${dims.h}',
                                style: AppType.mono.copyWith(
                                  color: context.textM,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final r in ImageAspectPresets.allRatios)
                                ChoiceChip(
                                  label: Text(r.label),
                                  selected: _aspectId == r.id,
                                  onSelected: (_) =>
                                      setState(() => _aspectId = r.id),
                                ),
                            ],
                          ),
                          if (_aspectId == 'custom') ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _customWCtrl,
                                    keyboardType: TextInputType.number,
                                    style: AppType.mono.copyWith(
                                      color: context.text,
                                    ),
                                    decoration: const InputDecoration(
                                      labelText: 'Width (64x)',
                                      isDense: true,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: _customHCtrl,
                                    keyboardType: TextInputType.number,
                                    style: AppType.mono.copyWith(
                                      color: context.text,
                                    ),
                                    decoration: const InputDecoration(
                                      labelText: 'Height (64x)',
                                      isDense: true,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (Get.isRegistered<LoraManagerService>())
                      Obx(() {
                        final loraMgr = Get.find<LoraManagerService>();
                        final activeCount = selected != null
                            ? loraMgr.activeDiffusionSpecsFor(selected).length
                            : loraMgr.adapters.where((a) => a.enabled).length;
                        return IosRow(
                          leading: IconTile(
                            Icons.layers_rounded,
                            color: activeCount > 0
                                ? IosPalette.purple
                                : context.textM,
                          ),
                          title: 'LoRA Adapters',
                          subtitle: activeCount > 0
                              ? '$activeCount active style/subject LoRA(s)'
                              : '${loraMgr.adapters.length} imported · tap to manage',
                          onTap: () => showLoraManagerSheet(
                            context,
                            activeModel: selected,
                          ),
                        );
                      }),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Text(
                                'Inference Steps',
                                style: AppType.body.copyWith(color: context.text),
                              ),
                              const Spacer(),
                              Text(
                                '${_steps.round()}${resolvedCfg.steps != _steps.round() ? " (capped ${resolvedCfg.steps})" : ""}',
                                style: AppType.subhead.copyWith(
                                  color: context.textM,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: _steps.clamp(1.0, 30.0),
                            min: 1,
                            max: 30,
                            divisions: 29,
                            onChanged: (v) => setState(() => _steps = v),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(
                                'CFG Guidance',
                                style: AppType.body.copyWith(color: context.text),
                              ),
                              const Spacer(),
                              Text(
                                _cfgScale.toStringAsFixed(1),
                                style: AppType.subhead.copyWith(
                                  color: context.textM,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: _cfgScale.clamp(1.0, 12.0),
                            min: 1.0,
                            max: 12.0,
                            divisions: 22,
                            onChanged: (v) => setState(() => _cfgScale = v),
                          ),
                          if (selected?.architecture.toLowerCase().contains('sdxs') == true ||
                              _cfgScale <= 1.2)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                selected?.architecture.toLowerCase().contains('sdxs') == true
                                    ? 'SDXS-512 is a tiny 1-step draft model (best at 1:1, Steps 1, CFG 1.0). Switch to Realistic Vision V5.1 or LCM DreamShaper v8 for high quality.'
                                    : 'At CFG 1.0 Negative Prompt is skipped (distilled fast mode).',
                                style: AppType.caption.copyWith(color: AppColors.orange),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IosRow(
                      title: 'Random Seed',
                      subtitle: _useRandomSeed
                          ? 'Fresh deterministic entropy per run'
                          : 'Reproducible fixed integer seed',
                      chevron: false,
                      trailing: IosSwitch(
                        value: _useRandomSeed,
                        onChanged: (v) => setState(() => _useRandomSeed = v),
                      ),
                    ),
                    if (!_useRandomSeed)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                        child: TextField(
                          controller: _seedCtrl,
                          keyboardType: TextInputType.number,
                          style: AppType.mono.copyWith(color: context.text),
                          decoration: const InputDecoration(
                            hintText: 'Seed integer (e.g. 42)',
                          ),
                        ),
                      ),
                    IosRow(
                      title: 'VAE Tiling',
                      subtitle: 'Low-RAM tiled decode for mobile GPUs/CPUs',
                      chevron: false,
                      trailing: IosSwitch(
                        value: _useVaeTiling,
                        onChanged: (v) => setState(() => _useVaeTiling = v),
                      ),
                    ),
                    IosRow(
                      title: '18+ Mature Safeguard Gate',
                      subtitle: _safety.isAdultConfirmed.value
                          ? 'Adult confirmation active (critical blocks stay on)'
                          : 'Blocked NSFW image keywords require 18+ confirmation',
                      chevron: false,
                      trailing: IosSwitch(
                        value: _safety.isAdultConfirmed.value,
                        onChanged: _safety.setAdultConfirmed,
                      ),
                    ),
                    if (latencyEst != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(
                          latencyEst.advisory,
                          style: AppType.caption.copyWith(
                            color: latencyEst.isHeavyMobileWarning
                                ? AppColors.orange
                                : context.textM,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: (isGenerating || isLoading)
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CapsuleProgress(
                                  value: progress <= 0 ? null : progress,
                                  color: IosPalette.cyan,
                                  height: 6,
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    TagCapsule(
                                      totalSteps > 0
                                          ? '$step/$totalSteps'
                                          : '${(progress * 100).round()}%',
                                      color: IosPalette.cyan,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        status,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppType.footnote
                                            .copyWith(color: context.textM),
                                      ),
                                    ),
                                    if (isGenerating)
                                      CapsuleButton(
                                        label: 'Cancel',
                                        icon: Icons.stop_rounded,
                                        style: CapsuleStyle.destructive,
                                        compact: true,
                                        onPressed: () {
                                          Haptics.select();
                                          _imgSvc.cancelGeneration();
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            )
                          : CapsuleButton(
                              label: thermal.shouldBlockNewHeavyWork
                                  ? 'Device Cooling Required'
                                  : isSelectedReady
                                      ? 'Generate Image'
                                      : 'Download Checkpoint First',
                              icon: isSelectedReady
                                  ? Icons.auto_awesome_rounded
                                  : Icons.download_rounded,
                              style: isSelectedReady &&
                                      !thermal.shouldBlockNewHeavyWork
                                  ? CapsuleStyle.filled
                                  : CapsuleStyle.tinted,
                              expand: true,
                              onPressed: (schedulerBusy ||
                                      thermal.shouldBlockNewHeavyWork)
                                  ? null
                                  : (isSelectedReady
                                      ? _generate
                                      : _openModelsForImages),
                            ),
                    ),
                  ],
                ),

                // ── Local Generated Gallery ──────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 0, 32, 8),
                  child: Text(
                    'GALLERY (${history.length})',
                    style: AppType.sectionHeader.copyWith(color: context.textM),
                  ),
                ),
                if (history.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                    child: Center(
                      child: Text(
                        'Generated PNGs saved offline appear here.',
                        style: AppType.footnote.copyWith(color: context.textD),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.84,
                      ),
                      itemCount: history.length,
                      itemBuilder: (context, idx) =>
                          _GalleryTile(
                        record: history[idx],
                        onTap: () => _openImageInspector(context, history[idx]),
                      ),
                    ),
                  ),
              ],
            ),
          );
        }),

        // ── Frosted top bar ──────────────────────────────────────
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
            title: 'Studio',
            showTitle: _scrolled,
            actions: [
              GlassIconButton(
                icon: Icons.photo_library_outlined,
                iconSize: 19,
                tooltip: 'Gallery & Compare',
                onPressed: () {
                  Haptics.tick();
                  Get.toNamed('/gallery');
                },
              ),
              GlassIconButton(
                icon: Icons.model_training_rounded,
                iconSize: 19,
                tooltip: 'Training Studio',
                onPressed: () {
                  Haptics.tick();
                  Get.toNamed('/training');
                },
              ),
              GlassIconButton(
                icon: Icons.monitor_heart_rounded,
                iconSize: 19,
                tooltip: 'Monitor & Benchmark',
                onPressed: () {
                  Haptics.tick();
                  Get.toNamed('/monitor');
                },
              ),
            ],
          ),
        ),
      ],
    );

    if (widget.embedded) return body;
    return Scaffold(backgroundColor: context.bg, body: body);
  }

  void _showCheckpointPicker(BuildContext context, List<AiModelInfo> ready) {
    showGlassSheet(
      context: context,
      builder: (sheetCtx) => SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHeader(title: 'Image Checkpoints'),
            InsetGroup(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              dividerIndent: 58,
              children: [
                for (final m in ready)
                  IosRow(
                    leading: IconTile(
                      Icons.image_rounded,
                      color: m.id == _selectedModelId
                          ? AppColors.green
                          : IosPalette.cyan,
                    ),
                    title: m.name,
                    subtitle:
                        '${m.quantization} · ${m.defaultWidth ?? 512}×${m.defaultHeight ?? 512} · ${m.defaultSteps ?? 4} steps',
                    trailing: m.id == _selectedModelId
                        ? const Icon(Icons.check_rounded, color: AppColors.green)
                        : null,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      setState(() => _selectedModelId = m.id);
                      _applyModelDefaults(m);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _openImageInspector(BuildContext context, GeneratedImageRecord rec) {
    showGlassSheet(
      context: context,
      maxHeightFactor: 0.9,
      builder: (sheetCtx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SheetHeader(
              title: '${rec.width}×${rec.height} · ${(rec.elapsedMs / 1000).toStringAsFixed(1)}s',
              trailing: GlassIconButton(
                icon: Icons.close_rounded,
                size: 32,
                iconSize: 18,
                onPressed: () => Navigator.pop(sheetCtx),
              ),
            ),
            ClipRSuperellipse(
              borderRadius: BorderRadius.circular(Radii.card),
              child: Image.file(
                File(rec.filePath),
                fit: BoxFit.contain,
                width: double.infinity,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              rec.prompt,
              style: AppType.subhead.copyWith(color: context.text),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                TagCapsule(rec.modelName, color: IosPalette.blue),
                TagCapsule('Seed ${rec.seed}', color: context.textM),
                TagCapsule('${rec.steps} steps · CFG ${rec.cfgScale.toStringAsFixed(1)}',
                    color: context.textM),
                TagCapsule(rec.backendName, color: AppColors.green),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: CapsuleButton(
                    label: 'Save PNG',
                    icon: Icons.save_alt_rounded,
                    style: CapsuleStyle.filled,
                    onPressed: () async {
                      final saved = await _imgSvc.exportRecordToGallery(rec);
                      if (context.mounted) {
                        showGlassToast(
                          context,
                          saved != null
                              ? 'Saved to device Pictures'
                              : 'Export failed',
                          icon: saved != null
                              ? Icons.check_circle_rounded
                              : Icons.error_outline_rounded,
                          iconColor:
                              saved != null ? AppColors.green : AppColors.red,
                        );
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CapsuleButton(
                    label: 'Share',
                    icon: Icons.ios_share_rounded,
                    style: CapsuleStyle.tinted,
                    onPressed: () async {
                      await _imgSvc.shareRecord(rec);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                CapsuleButton(
                  label: 'Enhance 2×',
                  icon: Icons.hd_rounded,
                  style: CapsuleStyle.tinted,
                  color: IosPalette.cyan,
                  compact: true,
                  onPressed: () async {
                    Navigator.pop(sheetCtx);
                    try {
                      final enh = await _imgSvc.enhanceExistingImage(
                        sourcePath: rec.filePath,
                        sourcePrompt: rec.prompt,
                        options: const ImageEnhanceOptions(scaleFactor: 2),
                      );
                      if (context.mounted) {
                        showGlassToast(
                          context,
                          'Enhanced ${enh.width}×${enh.height} cleanly',
                        );
                      }
                    } catch (e) {
                      if (context.mounted) showGlassToast(context, 'Enhance failed: $e');
                    }
                  },
                ),
                CapsuleButton(
                  label: 'Img2Img Ref',
                  icon: Icons.tune_rounded,
                  style: CapsuleStyle.tinted,
                  compact: true,
                  onPressed: () {
                    Navigator.pop(sheetCtx);
                    setState(() {
                      _refImagePath = rec.filePath;
                      _mode = 'img2img';
                      _promptCtrl.text = rec.prompt;
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: CapsuleButton(
                    label: 'Reuse Prompt & Seed',
                    icon: Icons.replay_rounded,
                    style: CapsuleStyle.tinted,
                    compact: true,
                    onPressed: () {
                      Navigator.pop(sheetCtx);
                      setState(() {
                        _promptCtrl.text = rec.prompt;
                        _negPromptCtrl.text = rec.negativePrompt;
                        _useRandomSeed = false;
                        _seedCtrl.text = rec.seed.toString();
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                CapsuleButton(
                  label: 'Copy Seed',
                  icon: Icons.copy_rounded,
                  style: CapsuleStyle.tinted,
                  compact: true,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: '${rec.seed}'));
                    if (context.mounted) {
                      showGlassToast(context, 'Seed copied');
                    }
                  },
                ),
                const SizedBox(width: 8),
                CapsuleButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  style: CapsuleStyle.destructive,
                  compact: true,
                  onPressed: () async {
                    Navigator.pop(sheetCtx);
                    await _imgSvc.deleteRecord(rec.id);
                    if (context.mounted) {
                      showGlassToast(context, 'Deleted image');
                    }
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

class _PromptChip extends StatelessWidget {
  const _PromptChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: () {
        Haptics.tick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: ShapeDecoration(
          color: context.cellRaised,
          shape: const StadiumBorder(),
        ),
        child: Text(
          label,
          style: AppType.caption.copyWith(
            color: context.text,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({required this.record, required this.onTap});

  final GeneratedImageRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final file = File(record.filePath);
    return PressScale(
      onTap: () {
        Haptics.tick();
        onTap();
      },
      child: Container(
        decoration: ShapeDecoration(
          color: context.cell,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(Radii.card),
            side: BorderSide(color: context.separator, width: 0.5),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: file.existsSync()
                  ? Image.file(file, fit: BoxFit.cover)
                  : Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: context.textD,
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.prompt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption.copyWith(
                      color: context.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${record.width}×${record.height} · ${(record.elapsedMs / 1000).toStringAsFixed(1)}s · #${record.seed}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption2.copyWith(color: context.textM),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
