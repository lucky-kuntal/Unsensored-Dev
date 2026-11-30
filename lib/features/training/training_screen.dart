import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../design/design.dart';
import '../../services/model_manager.dart';
import 'training_service.dart';

/// Cross-platform Training Studio:
/// - Handles real dataset import, SHA-256 duplicate rejection, caption editing,
///   ownership attestation, and ZIP bundle export on all platforms.
/// - Executes real isolated PyTorch + PEFT + Diffusers LoRA training on
///   Windows/Linux CUDA hosts after strict preflight checks.
class TrainingScreen extends StatefulWidget {
  const TrainingScreen({super.key, this.embeddedInDesktopShell = false});

  final bool embeddedInDesktopShell;

  @override
  State<TrainingScreen> createState() => _TrainingScreenState();
}

class _TrainingScreenState extends State<TrainingScreen> {
  final TrainingService _train = Get.find<TrainingService>();
  final ModelManager _models = Get.find<ModelManager>();
  final TextEditingController _runNameCtrl =
      TextEditingController(text: 'undev_style_lora');
  final TextEditingController _triggerCtrl =
      TextEditingController(text: 'undev_style');

  double _rank = 8;
  double _steps = 200;
  double _lrScale = 1.0; // 1e-4

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_train.preflight.value == null) {
        _train.runPreflightCheck();
      }
    });
  }

  @override
  void dispose() {
    _runNameCtrl.dispose();
    _triggerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final body = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
      child: Obx(() {
        final report = _train.preflight.value;
        final items = _train.datasetItems;
        final busy = _train.isTraining.value;
        final localImageModels = _models.catalog
            .where((m) =>
                m.isImage &&
                m.format == 'safetensors' &&
                _models.isModelDownloaded(m))
            .toList();

        return ListView(
          padding: EdgeInsets.fromLTRB(
            widget.embeddedInDesktopShell ? 24 : 0,
            widget.embeddedInDesktopShell ? 20 : MediaQuery.paddingOf(context).top + 58,
            widget.embeddedInDesktopShell ? 24 : 0,
            36,
          ),
          children: [
            LargeTitle(
              'Training Studio',
              subtitle: Platform.isAndroid
                  ? 'Dataset Prep · Captions · Windows CUDA Bundle Export'
                  : 'Real PyTorch + PEFT Local LoRA Fine-Tuning',
              trailing: CapsuleButton(
                label: _train.isRunningPreflight.value
                    ? 'Probing…'
                    : 'Run Preflight',
                icon: Icons.memory_rounded,
                style: CapsuleStyle.tinted,
                compact: true,
                onPressed: _train.isRunningPreflight.value
                    ? null
                    : () => _train.runPreflightCheck(),
              ),
            ),
            const SizedBox(height: 10),

            // ── Environment Preflight Card ──────────────────────────
            InsetGroup(
              header: 'Training Backend & Environment',
              footer: report?.advisory ??
                  'Checks live Python, PyTorch CUDA availability, and free VRAM without simulating.',
              children: [
                IosRow(
                  leading: IconTile(
                    Icons.terminal_rounded,
                    color: report?.readyForTraining == true
                        ? AppColors.green
                        : AppColors.orange,
                  ),
                  title: report == null
                      ? 'Checking training environment...'
                      : !report.supportedOnPlatform
                          ? 'Mobile ARM64 — Dataset Prep Mode'
                          : report.readyForTraining
                              ? '${report.gpuName ?? "CUDA GPU"} Ready (${report.vramFreeMb}/${report.vramTotalMb} MiB VRAM)'
                              : 'Python / CUDA Packages Incomplete',
                  subtitle: report == null
                      ? 'Probing host interpreter'
                      : !report.supportedOnPlatform
                          ? 'Train exported bundles on your Windows NVIDIA CUDA desktop'
                          : 'Python ${report.pythonVersion} · Torch ${report.torchVersion ?? "Missing"} · Missing: ${report.missingPackages.isEmpty ? "None" : report.missingPackages.join(", ")}',
                  chevron: false,
                  trailing: report != null &&
                          report.supportedOnPlatform &&
                          !report.readyForTraining
                      ? CapsuleButton(
                          label: 'Copy Pip',
                          style: CapsuleStyle.tinted,
                          compact: true,
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: report.advisory),
                            );
                            showGlassToast(
                              context,
                              'Copied pip install command',
                            );
                          },
                        )
                      : null,
                ),
              ],
            ),

            const SizedBox(height: 10),

            // ── Dataset Curation & Ownership Attestation ───────────
            InsetGroup(
              header: 'Dataset (${items.length} unique images)',
              footer:
                  'SHA-256 deduplication rejects exact duplicates automatically. Sibling .txt captions are imported when present.',
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _triggerCtrl,
                          style: AppType.body.copyWith(color: context.text),
                          decoration: const InputDecoration(
                            labelText: 'Default Trigger Word',
                            hintText: 'e.g. undev_style',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      CapsuleButton(
                        label: 'Add Images',
                        icon: Icons.add_photo_alternate_rounded,
                        style: CapsuleStyle.filled,
                        compact: true,
                        onPressed: busy ? null : _pickDatasetImages,
                      ),
                      const SizedBox(width: 8),
                      if (items.isNotEmpty)
                        GlassIconButton(
                          icon: Icons.delete_sweep_rounded,
                          size: 36,
                          tooltip: 'Clear dataset',
                          onPressed: busy ? null : _train.clearDataset,
                        ),
                    ],
                  ),
                ),
                IosRow(
                  leading: IconTile(
                    Icons.verified_user_rounded,
                    color: _train.consentAttested.value
                        ? AppColors.green
                        : AppColors.red,
                  ),
                  title: 'Dataset Ownership & Consent Attestation',
                  subtitle:
                      'I own these images or have documented rights and consent for training.',
                  chevron: false,
                  trailing: IosSwitch(
                    value: _train.consentAttested.value,
                    onChanged:
                        busy ? null : (v) => _train.consentAttested.value = v,
                  ),
                ),
                if (items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 230,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.78,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, idx) {
                        final ds = items[idx];
                        return Container(
                          decoration: BoxDecoration(
                            color: context.surface,
                            borderRadius: BorderRadius.circular(Radii.row),
                            border: Border.all(
                              color: context.separator,
                              width: 0.6,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ClipRRect(
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(Radii.row),
                                      ),
                                      child: Image.file(
                                        File(ds.imagePath),
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: GestureDetector(
                                        onTap: busy
                                            ? null
                                            : () => _train.removeItem(ds.id),
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: const BoxDecoration(
                                            color: Colors.black54,
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(
                                            Icons.close_rounded,
                                            size: 14,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 6,
                                      bottom: 6,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black54,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '${ds.width}×${ds.height}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(8),
                                child: TextFormField(
                                  initialValue: ds.caption,
                                  maxLines: 2,
                                  enabled: !busy,
                                  style: AppType.caption.copyWith(
                                    color: context.text,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    hintText: 'Caption tags...',
                                  ),
                                  onChanged: (v) =>
                                      _train.updateCaption(ds.id, v),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 10),

            // ── LoRA Training Config & Actions ─────────────────────
            InsetGroup(
              header: 'LoRA Hyperparameters (6GB VRAM Tuned)',
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _runNameCtrl,
                        enabled: !busy,
                        style: AppType.body.copyWith(color: context.text),
                        decoration: const InputDecoration(
                          labelText: 'LoRA Output Name',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            'LoRA Rank: ${_rank.round()}',
                            style: AppType.subhead.copyWith(color: context.text),
                          ),
                          const Spacer(),
                          Text(
                            'Steps: ${_steps.round()}',
                            style: AppType.subhead.copyWith(color: context.text),
                          ),
                        ],
                      ),
                      Slider(
                        value: _rank,
                        min: 4,
                        max: 32,
                        divisions: 7,
                        onChanged: busy ? null : (v) => setState(() => _rank = v),
                      ),
                      Slider(
                        value: _steps,
                        min: 50,
                        max: 800,
                        divisions: 15,
                        onChanged:
                            busy ? null : (v) => setState(() => _steps = v),
                      ),
                      Row(
                        children: [
                          Text(
                            'Learning Rate: ${(_lrScale * 1e-4).toStringAsExponential(1)}',
                            style: AppType.caption.copyWith(
                              color: context.textM,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: _lrScale,
                        min: 0.25,
                        max: 3.0,
                        divisions: 11,
                        onChanged:
                            busy ? null : (v) => setState(() => _lrScale = v),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          CapsuleButton(
                            label: 'Export Dataset Bundle (.zip)',
                            icon: Icons.archive_outlined,
                            style: CapsuleStyle.tinted,
                            onPressed: busy || items.isEmpty
                                ? null
                                : () async {
                                    try {
                                      final path =
                                          await _train.exportDatasetBundle(
                                        runName: _runNameCtrl.text.trim(),
                                        rank: _rank.round(),
                                        steps: _steps.round(),
                                        learningRate: _lrScale * 1e-4,
                                      );
                                      if (context.mounted) {
                                        showGlassToast(
                                          context,
                                          'Saved bundle: $path',
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        showGlassToast(context, '$e');
                                      }
                                    }
                                  },
                          ),
                          if (!busy)
                            CapsuleButton(
                              label: 'Start Real LoRA Training',
                              icon: Icons.play_arrow_rounded,
                              style: CapsuleStyle.filled,
                              onPressed: report?.readyForTraining == true &&
                                      items.length >= 4 &&
                                      _train.consentAttested.value
                                  ? () async {
                                      try {
                                        final base = localImageModels.isNotEmpty
                                            ? _models.getModelPath(
                                                localImageModels.first.filename,
                                              )
                                            : null;
                                        await _train.startTraining(
                                          runName: _runNameCtrl.text.trim(),
                                          baseModelPathOrRepo: base,
                                          rank: _rank.round(),
                                          steps: _steps.round(),
                                          learningRate: _lrScale * 1e-4,
                                        );
                                      } catch (e) {
                                        if (context.mounted) {
                                          showGlassToast(context, '$e');
                                        }
                                      }
                                    }
                                  : null,
                            )
                          else
                            CapsuleButton(
                              label: 'Stop Worker',
                              icon: Icons.stop_rounded,
                              style: CapsuleStyle.tinted,
                              color: AppColors.red,
                              onPressed: () => _train.cancelTraining(),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // ── Live Training Telemetry & Logs ─────────────────────
            InsetGroup(
              header: 'Live Telemetry',
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _train.statusMessage.value,
                        style: AppType.headline.copyWith(color: context.text),
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: _train.totalSteps.value > 0
                            ? (_train.currentStep.value /
                                    _train.totalSteps.value)
                                .clamp(0.0, 1.0)
                            : 0.0,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        children: [
                          TagCapsule(
                            'Loss ${_train.currentLoss.value.toStringAsFixed(4)}',
                          ),
                          if (_train.peakVramMb.value > 0)
                            TagCapsule('${_train.peakVramMb.value} MiB VRAM'),
                          if (_train.etaSeconds.value > 0)
                            TagCapsule('ETA ${_train.etaSeconds.value}s'),
                        ],
                      ),
                      if (_train.trainingLogs.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          height: 140,
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: context.surface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: ListView(
                            children: [
                              for (final line in _train.trainingLogs.reversed)
                                Text(
                                  line,
                                  style: AppType.mono.copyWith(
                                    fontSize: 11,
                                    color: context.textM,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      }),
    );

    if (widget.embeddedInDesktopShell) return body;

    return Scaffold(
      backgroundColor: context.bg,
      body: Stack(
        children: [
          body,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: FrostedTopBar(
              leading: GlassIconButton(
                icon: Icons.arrow_back_ios_new_rounded,
                iconSize: 18,
                tooltip: 'Back',
                onPressed: Get.back,
              ),
              title: 'Training Studio',
              showTitle: true,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDatasetImages() async {
    final res = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.image,
    );
    if (res == null || res.files.isEmpty) return;
    final paths = res.files
        .map((f) => f.path)
        .whereType<String>()
        .where((p) => p.isNotEmpty)
        .toList();
    if (paths.isEmpty) return;
    final stats = await _train.importImages(
      paths,
      triggerWord: _triggerCtrl.text.trim().isEmpty
          ? 'undev_style'
          : _triggerCtrl.text.trim(),
    );
    if (mounted) {
      showGlassToast(
        context,
        'Added ${stats.added} images · skipped ${stats.duplicatesSkipped} duplicates',
      );
    }
  }
}
