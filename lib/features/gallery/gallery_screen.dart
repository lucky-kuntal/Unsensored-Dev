import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../design/design.dart';
import '../../models/generated_image_record.dart';
import '../../services/image_generation_service.dart';
import '../studio/image_aspect_presets.dart';
import '../studio/image_enhance_service.dart';

/// Gallery & Interactive Before/After Inspector + Local/ESRGAN Enhancement.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({
    super.key,
    this.embeddedInDesktopShell = false,
    this.onSendToImg2Img,
  });

  final bool embeddedInDesktopShell;
  final void Function(String imagePath, String prompt)? onSendToImg2Img;

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  final ImageGenerationService _imgSvc = Get.find<ImageGenerationService>();
  String _modeFilter = 'all'; // all | text_to_image | image_to_image | enhance

  @override
  Widget build(BuildContext context) {
    final body = Obx(() {
      final all = _imgSvc.history;
      final items = _modeFilter == 'all'
          ? all
          : all.where((r) => r.mode == _modeFilter).toList();

      return ListView(
        padding: EdgeInsets.fromLTRB(
          widget.embeddedInDesktopShell ? 24 : 0,
          widget.embeddedInDesktopShell
              ? 20
              : MediaQuery.paddingOf(context).top + 58,
          widget.embeddedInDesktopShell ? 24 : 0,
          36,
        ),
        children: [
          LargeTitle(
            'Gallery',
            subtitle: '${all.length} generated & enhanced assets',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final opt in const [
                    ('all', 'All'),
                    ('text_to_image', 'Txt2Img'),
                    ('image_to_image', 'Img2Img'),
                    ('enhance', 'Enhanced'),
                  ]) ...[
                    ChoiceChip(
                      label: Text(opt.$2),
                      selected: _modeFilter == opt.$1,
                      onSelected: (_) => setState(() => _modeFilter = opt.$1),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 28),
              child: Center(
                child: Text(
                  'No artworks in this category yet.\nGenerate in Image Studio to see results and before/after comparisons.',
                  textAlign: TextAlign.center,
                  style: AppType.subhead.copyWith(color: context.textM),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 280,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.78,
                ),
                itemCount: items.length,
                itemBuilder: (context, idx) {
                  final rec = items[idx];
                  final exists = File(rec.filePath).existsSync();
                  return GestureDetector(
                    onTap: () => _openInspector(context, rec),
                    child: Container(
                      decoration: BoxDecoration(
                        color: context.cell,
                        borderRadius: BorderRadius.circular(Radii.card),
                        border: Border.all(color: context.separator, width: 0.6),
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
                                    top: Radius.circular(Radii.card),
                                  ),
                                  child: exists
                                      ? Image.file(
                                          File(rec.filePath),
                                          fit: BoxFit.cover,
                                        )
                                      : const Center(
                                          child: Icon(Icons.broken_image_outlined),
                                        ),
                                ),
                                Positioned(
                                  left: 8,
                                  top: 8,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${rec.width}×${rec.height}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                                if (rec.sourceImagePath != null)
                                  Positioned(
                                    right: 8,
                                    top: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.black87,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'Compare',
                                        style: TextStyle(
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
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rec.prompt,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.caption.copyWith(
                                    color: context.text,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${rec.modelName} · ${(rec.elapsedMs / 1000).toStringAsFixed(1)}s',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.caption2.copyWith(
                                    color: context.textM,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      );
    });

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
              title: 'Gallery',
              showTitle: true,
            ),
          ),
        ],
      ),
    );
  }

  void _openInspector(BuildContext context, GeneratedImageRecord rec) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _GalleryInspectorSheet(
        record: rec,
        onSendToImg2Img: widget.onSendToImg2Img,
      ),
    );
  }
}

class _GalleryInspectorSheet extends StatefulWidget {
  const _GalleryInspectorSheet({
    required this.record,
    this.onSendToImg2Img,
  });

  final GeneratedImageRecord record;
  final void Function(String imagePath, String prompt)? onSendToImg2Img;

  @override
  State<_GalleryInspectorSheet> createState() => _GalleryInspectorSheetState();
}

class _GalleryInspectorSheetState extends State<_GalleryInspectorSheet> {
  final ImageGenerationService _imgSvc = Get.find<ImageGenerationService>();
  double _compareSplit = 0.5;
  bool _enhancing = false;
  final int _scale = 2;
  String? _esrganPath;

  @override
  Widget build(BuildContext context) {
    final rec = widget.record;
    final hasCompare =
        rec.sourceImagePath != null && File(rec.sourceImagePath!).existsSync();

    return GlassSurface(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
      ),
      blur: 28,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: context.textD.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.row),
                child: AspectRatio(
                  aspectRatio: rec.width / rec.height.clamp(1, 4096),
                  child: hasCompare
                      ? _BeforeAfterSlider(
                          beforePath: rec.sourceImagePath!,
                          afterPath: rec.filePath,
                          split: _compareSplit,
                          onChanged: (v) => setState(() => _compareSplit = v),
                        )
                      : Image.file(File(rec.filePath), fit: BoxFit.contain),
                ),
              ),
              if (hasCompare) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      'Drag comparison divider (Before / After)',
                      style: AppType.caption.copyWith(color: context.textM),
                    ),
                    const Spacer(),
                    Text(
                      '${(_compareSplit * 100).round()}%',
                      style: AppType.mono.copyWith(color: context.text),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                rec.prompt,
                style: AppType.body.copyWith(color: context.text),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  TagCapsule('${rec.width}×${rec.height}'),
                  TagCapsule('${rec.steps} steps · CFG ${rec.cfgScale}'),
                  TagCapsule('Seed ${rec.seed}'),
                  TagCapsule('${(rec.elapsedMs / 1000).toStringAsFixed(1)}s'),
                  TagCapsule(rec.backendName),
                  if (rec.denoiseStrength != null)
                    TagCapsule('Strength ${rec.denoiseStrength!.toStringAsFixed(2)}'),
                  for (final lora in rec.activeLoras)
                    TagCapsule('LoRA: $lora'),
                ],
              ),
              if (rec.stageTimingsMs.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Stage timings: ${rec.stageTimingsMs.entries.map((e) => '${e.key}=${e.value}ms').join(' · ')}',
                  style: AppType.caption2.copyWith(color: context.textM),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  CapsuleButton(
                    label: _enhancing ? 'Enhancing...' : 'Enhance $_scale×',
                    icon: Icons.hd_rounded,
                    style: CapsuleStyle.filled,
                    compact: true,
                    onPressed: _enhancing ? null : () => _runEnhance(context),
                  ),
                  CapsuleButton(
                    label: _esrganPath != null ? 'ESRGAN Set' : 'Optional ESRGAN',
                    icon: Icons.auto_fix_high_rounded,
                    style: CapsuleStyle.tinted,
                    compact: true,
                    onPressed: () async {
                      final picked = await FilePicker.platform.pickFiles();
                      final path = picked?.files.single.path;
                      if (path != null && path.isNotEmpty) {
                        setState(() => _esrganPath = path);
                      }
                    },
                  ),
                  if (widget.onSendToImg2Img != null)
                    CapsuleButton(
                      label: 'Send to Img2Img',
                      icon: Icons.tune_rounded,
                      style: CapsuleStyle.tinted,
                      compact: true,
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onSendToImg2Img!(rec.filePath, rec.prompt);
                      },
                    ),
                  CapsuleButton(
                    label: '1080×1920 Story',
                    icon: Icons.crop_portrait_rounded,
                    style: CapsuleStyle.tinted,
                    compact: true,
                    onPressed: _enhancing
                        ? null
                        : () => _runExportPreset(
                              context,
                              ImageAspectPresets.exportById('reels_story'),
                            ),
                  ),
                  CapsuleButton(
                    label: 'Copy Prompt',
                    icon: Icons.copy_rounded,
                    style: CapsuleStyle.tinted,
                    compact: true,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: rec.prompt));
                      showGlassToast(context, 'Prompt copied');
                    },
                  ),
                  CapsuleButton(
                    label: 'Export PNG',
                    icon: Icons.download_rounded,
                    style: CapsuleStyle.tinted,
                    compact: true,
                    onPressed: () async {
                      final saved = await _imgSvc.exportRecordToGallery(rec);
                      if (context.mounted) {
                        showGlassToast(
                          context,
                          saved != null ? 'Saved: $saved' : 'Export failed',
                        );
                      }
                    },
                  ),
                  CapsuleButton(
                    label: 'Delete',
                    icon: Icons.delete_outline_rounded,
                    style: CapsuleStyle.tinted,
                    color: AppColors.red,
                    compact: true,
                    onPressed: () async {
                      await _imgSvc.deleteRecord(rec.id);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runEnhance(BuildContext context) async {
    setState(() => _enhancing = true);
    try {
      final enhanced = await _imgSvc.enhanceExistingImage(
        sourcePath: widget.record.filePath,
        sourcePrompt: widget.record.prompt,
        options: ImageEnhanceOptions(
          scaleFactor: _scale,
          esrganModelPath: _esrganPath,
        ),
      );
      if (context.mounted) {
        Navigator.of(context).pop();
        showGlassToast(
          context,
          'Created ${enhanced.width}×${enhanced.height} (${enhanced.backendName})',
        );
      }
    } catch (e) {
      if (context.mounted) showGlassToast(context, 'Enhance failed: $e');
    } finally {
      if (mounted) setState(() => _enhancing = false);
    }
  }

  Future<void> _runExportPreset(
    BuildContext context,
    ImageExportPreset preset,
  ) async {
    setState(() => _enhancing = true);
    try {
      final enhanced = await _imgSvc.enhanceExistingImage(
        sourcePath: widget.record.filePath,
        sourcePrompt:
            '${widget.record.prompt} [Rendered ${widget.record.width}×${widget.record.height} · Resampled to ${preset.targetWidth}×${preset.targetHeight}]',
        aspectPresetId: preset.id,
        options: ImageEnhanceOptions(
          targetWidth: preset.targetWidth,
          targetHeight: preset.targetHeight,
          esrganModelPath: _esrganPath,
        ),
      );
      if (context.mounted) {
        Navigator.of(context).pop();
        showGlassToast(
          context,
          'Exported ${enhanced.width}×${enhanced.height} (${preset.label})',
        );
      }
    } catch (e) {
      if (context.mounted) showGlassToast(context, 'Preset failed: $e');
    } finally {
      if (mounted) setState(() => _enhancing = false);
    }
  }
}

class _BeforeAfterSlider extends StatelessWidget {
  const _BeforeAfterSlider({
    required this.beforePath,
    required this.afterPath,
    required this.split,
    required this.onChanged,
  });

  final String beforePath;
  final String afterPath;
  final double split;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.clamp(1.0, 4096.0);
        return GestureDetector(
          onHorizontalDragUpdate: (d) {
            final next = (d.localPosition.dx / w).clamp(0.05, 0.95);
            onChanged(next);
          },
          onTapDown: (d) {
            final next = (d.localPosition.dx / w).clamp(0.05, 0.95);
            onChanged(next);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.file(File(afterPath), fit: BoxFit.cover),
              ClipRect(
                clipper: _LeftSplitClipper(fraction: split),
                child: Image.file(File(beforePath), fit: BoxFit.cover),
              ),
              Positioned(
                left: (w * split) - 1,
                top: 0,
                bottom: 0,
                child: Container(width: 2, color: Colors.white),
              ),
              Positioned(
                left: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  color: Colors.black54,
                  child: const Text(
                    'Before',
                    style: TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  color: Colors.black54,
                  child: const Text(
                    'After',
                    style: TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  const _LeftSplitClipper({required this.fraction});

  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, 0, size.width * fraction.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(_LeftSplitClipper oldClipper) =>
      oldClipper.fraction != fraction;
}
