import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/model_controller.dart';
import '../design/design.dart';
import '../models/ai_model_info.dart';
import '../services/image_generation_service.dart';
import '../services/model_compatibility_service.dart';
import '../services/model_manager.dart';
import '../widgets/model_card.dart';

class ModelLibraryScreen extends StatelessWidget {
  final bool embedded;
  const ModelLibraryScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    if (embedded) {
      return const _ModelLibraryBody(embedded: true);
    }
    return Scaffold(
      backgroundColor: context.bg,
      extendBody: true,
      body: const _ModelLibraryBody(embedded: false),
    );
  }
}

enum _Filter { all, llm, image, saved, custom }

class _ModelLibraryBody extends StatefulWidget {
  final bool embedded;
  const _ModelLibraryBody({required this.embedded});

  @override
  State<_ModelLibraryBody> createState() => _ModelLibraryBodyState();
}

class _ModelLibraryBodyState extends State<_ModelLibraryBody> {
  final _scrollCtrl = ScrollController();
  final _searchCtrl = TextEditingController();
  StreamSubscription<int>? _reselectSub;

  _Filter _filter = _Filter.all;
  bool _recommendedOnly = false;
  String _query = '';
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _reselectSub = TabReselect.stream.listen((tab) {
      if (tab == 2 && _scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 550),
          curve: Curves.fastOutSlowIn,
        );
      }
    });
  }

  void _onScroll() {
    final s = _scrollCtrl.hasClients && _scrollCtrl.offset > 44;
    if (s != _scrolled) setState(() => _scrolled = s);
  }

  @override
  void dispose() {
    _reselectSub?.cancel();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<ModelController>();
    final manager = Get.find<ModelManager>();
    final compat = Get.find<ModelCompatibilityService>();
    final imgSvc = Get.find<ImageGenerationService>();
    final topPad = FrostedTopBar.heightOf(context) + 6;
    final bottomPad = widget.embedded
        ? Metrics.bottomChromeSpace(context)
        : MediaQuery.viewPaddingOf(context).bottom + 28;

    return Stack(
      children: [
        Positioned.fill(
          child: Obx(() {
            final allCatalog = ctrl.catalog.toList();
            final downloaded = manager.downloadedModels.toList();
            // Touch observables so download progress updates live
            final _ = manager.activeDownloads.length;
            // ignore: unused_local_variable
            final tick = manager.tick.value;
            final loadedImgId = imgSvc.loadedModelId.value;
            final isImgLoaded = imgSvc.isLoaded.value;

            List<AiModelInfo> filtered = switch (_filter) {
              _Filter.llm => allCatalog.where((m) => m.isLlm).toList(),
              _Filter.image => allCatalog.where((m) => m.isImage).toList(),
              _Filter.saved => allCatalog
                  .where((m) => downloaded.contains(m.filename))
                  .toList(),
              _Filter.custom => allCatalog.where((m) => m.isCustom).toList(),
              _Filter.all => allCatalog,
            };

            if (_recommendedOnly) {
              filtered = filtered
                  .where((m) => m.recommended || m.isDistilled)
                  .toList();
            }

            final q = _query.trim().toLowerCase();
            if (q.isNotEmpty) {
              filtered = filtered
                  .where(
                    (m) =>
                        m.name.toLowerCase().contains(q) ||
                        m.filename.toLowerCase().contains(q) ||
                        m.badge.toLowerCase().contains(q) ||
                        m.architecture.toLowerCase().contains(q),
                  )
                  .toList();
            }

            final activeFilename = ctrl.selectedModelFilename.value;
            if (activeFilename != null) {
              filtered.sort((a, b) {
                if (a.filename == activeFilename) return -1;
                if (b.filename == activeFilename) return 1;
                return 0;
              });
            }

            final uncataloged = (_filter == _Filter.all ||
                    _filter == _Filter.saved)
                ? downloaded
                    .where((f) =>
                        !allCatalog.any((m) => m.filename == f) &&
                        !allCatalog.any((m) =>
                            m.requiredComponents.any((c) => c.filename == f)))
                    .where((f) => q.isEmpty || f.toLowerCase().contains(q))
                    .toList()
                : <String>[];

            return RepaintBoundary(
              child: ListView(
                controller: _scrollCtrl,
                padding: EdgeInsets.only(top: topPad, bottom: bottomPad),
              children: [
                LargeTitle(
                  'Models',
                  subtitle: '${downloaded.length} on device · ${allCatalog.length} in catalog',
                ),

                // ── Squircle search field ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: context.cell,
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: SizedBox(
                      height: 42,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _query = v),
                        style: AppType.callout.copyWith(color: context.text),
                        decoration: InputDecoration(
                          filled: false,
                          hintText: 'Search models or GGUF files…',
                          hintStyle: AppType.callout.copyWith(
                            color: context.textD,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            size: 19,
                            color: context.textM,
                          ),
                          suffixIcon: _query.isNotEmpty
                              ? GestureDetector(
                                  onTap: () {
                                    _searchCtrl.clear();
                                    setState(() => _query = '');
                                  },
                                  child: Icon(
                                    Icons.cancel_rounded,
                                    size: 17,
                                    color: context.textD,
                                  ),
                                )
                              : null,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── Segmented filter ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: PillSegmentedControl<_Filter>(
                    value: _filter,
                    onChanged: (f) => setState(() => _filter = f),
                    segments: const [
                      Segment(_Filter.all, 'All'),
                      Segment(_Filter.llm, 'LLM'),
                      Segment(_Filter.image, 'Image'),
                      Segment(_Filter.saved, 'Saved'),
                      Segment(_Filter.custom, 'Custom'),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Fast Drafts & Recommended'),
                        selected: _recommendedOnly,
                        onSelected: (v) =>
                            setState(() => _recommendedOnly = v),
                      ),
                    ],
                  ),
                ),

                // ── Uncataloged local files ──
                if (uncataloged.isNotEmpty)
                  InsetGroup(
                    header: 'Local Files',
                    dividerIndent: 56,
                    children: uncataloged.map((filename) {
                      final active =
                          ctrl.selectedModelFilename.value == filename &&
                              ctrl.isModelLoaded;
                      return IosRow(
                        leading: IconTile(
                          Icons.insert_drive_file_rounded,
                          color: active ? AppColors.green : IosPalette.blue,
                        ),
                        title: filename,
                        subtitle: 'Imported GGUF file',
                        chevron: false,
                        trailing: active
                            ? const TagCapsule('Active', color: AppColors.green)
                            : CapsuleButton(
                                label: 'Load',
                                compact: true,
                                onPressed: () => ctrl.loadModel(filename),
                              ),
                      );
                    }).toList(),
                  ),

                // ── Empty states ──
                if (allCatalog.isEmpty)
                  _EmptyState(
                    icon: Icons.layers_clear_outlined,
                    title: 'Catalog is empty',
                    subtitle: 'Tap + in the top corner to import a .gguf model.',
                  )
                else if (filtered.isEmpty)
                  _EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'No matching models',
                    subtitle: 'Try switching filters or importing a custom GGUF.',
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(32, 0, 32, 8),
                    child: Text(
                      '${_filter == _Filter.all ? "AVAILABLE" : _filter.name.toUpperCase()} (${filtered.length})',
                      style: AppType.sectionHeader.copyWith(
                        color: context.textM,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: List.generate(filtered.length, (index) {
                        final model = filtered[index];
                        final isDl = downloaded.contains(model.filename);
                        final isActiveDownload =
                            manager.isDownloading(model.filename);
                        final dlState =
                            manager.getDownloadState(model.filename);
                        final eval = compat.evaluateCatalogModel(model);
                        final shaVerified =
                            manager.verifiedChecksums.containsKey(model.filename) ||
                                model.sha256 != null;
                        final compsOk =
                            manager.areRequiredComponentsDownloaded(model);
                        final modelLoaded = model.isImage
                            ? (isImgLoaded && loadedImgId == model.id)
                            : (ctrl.selectedModelFilename.value ==
                                    model.filename &&
                                ctrl.isModelLoaded);

                        final card = ModelCard(
                          model: model,
                          isDownloaded: isDl,
                          isCurrentlyDownloading: isActiveDownload,
                          downloadState: dlState,
                          isLoaded: modelLoaded,
                          isLoadingModel:
                              ctrl.loadingModelFilename.value == model.filename,
                          loadingStatusMsg: ctrl.loadingStatusMsg.value,
                          loadingProgress: ctrl.loadingProgress.value,
                          compatibility: eval,
                          isVerifiedChecksum: shaVerified,
                          componentsReady: compsOk,
                          onDownload: () => ctrl.downloadModel(model),
                          onCancelDownload: () =>
                              ctrl.cancelDownload(model.filename),
                          onLoad: () => ctrl.loadModel(model.filename),
                          onDelete: () => _confirmDelete(context, ctrl, model),
                          onRemoveCustom: () =>
                              _confirmRemoveCustom(context, ctrl, model),
                          onCancelLoad: ctrl.cancelLoadModel,
                          onUnload: model.isImage
                              ? imgSvc.unloadModel
                              : ctrl.unloadCurrentModel,
                        );

                        return RepaintBoundary(child: card);
                      }),
                    ),
                  ),
                ],
              ],
            ),
            );
          }),
        ),

        // ── Frosted top bar ──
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
            title: 'Models',
            showTitle: _scrolled,
            actions: [
              GlassIconButton(
                icon: Icons.add_rounded,
                iconSize: 22,
                tooltip: 'Import Model',
                onPressed: () {
                  Haptics.select();
                  _showImportSheet(context, ctrl);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    ModelController ctrl,
    AiModelInfo model,
  ) async {
    Haptics.warn();
    final ok = await showGlassAlert<bool>(
      context: context,
      title: 'Delete Model File?',
      message: 'Delete "${model.name}"? This frees ${model.sizeGb} GB on device.',
      actions: [
        const GlassAlertAction(label: 'Cancel', value: false),
        const GlassAlertAction(
          label: 'Delete',
          value: true,
          isDestructive: true,
          isDefault: true,
        ),
      ],
    );
    if (ok == true) {
      ctrl.deleteModel(model.filename);
      if (context.mounted) {
        showGlassToast(
          context,
          'Deleted ${model.name}',
          icon: Icons.delete_outline_rounded,
        );
      }
    }
  }

  Future<void> _confirmRemoveCustom(
    BuildContext context,
    ModelController ctrl,
    AiModelInfo model,
  ) async {
    Haptics.warn();
    final ok = await showGlassAlert<bool>(
      context: context,
      title: 'Remove Custom Model?',
      message:
          'Remove "${model.name}" from your library and delete any downloaded file?',
      actions: [
        const GlassAlertAction(label: 'Cancel', value: false),
        const GlassAlertAction(
          label: 'Remove',
          value: true,
          isDestructive: true,
          isDefault: true,
        ),
      ],
    );
    if (ok == true) {
      ctrl.deleteCustomModel(model);
      if (context.mounted) {
        showGlassToast(
          context,
          'Removed from library',
          icon: Icons.delete_outline_rounded,
        );
      }
    }
  }

  void _showImportSheet(BuildContext context, ModelController ctrl) {
    showGlassSheet(
      context: context,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHeader(title: 'Import Model'),
            InsetGroup(
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
              dividerIndent: 58,
              children: [
                IosRow(
                  leading: const IconTile(
                    Icons.file_open_rounded,
                    color: IosPalette.blue,
                  ),
                  title: 'Import Model File',
                  subtitle: 'Pick .gguf (LLM), .safetensors, or .ckpt (Image)',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    ctrl.importModelFromFile();
                  },
                ),
                IosRow(
                  leading: const IconTile(
                    Icons.folder_open_rounded,
                    color: AppColors.green,
                  ),
                  title: 'Scan Folder',
                  subtitle: 'Import all .gguf models in a directory',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    ctrl.importFromDirectory();
                  },
                ),
                IosRow(
                  leading: const IconTile(
                    Icons.link_rounded,
                    color: AppColors.orange,
                  ),
                  title: 'Add from Direct URL',
                  subtitle: 'Download a GGUF link from Hugging Face',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _showAddUrlAlert(context, ctrl);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddUrlAlert(
    BuildContext context,
    ModelController ctrl,
  ) async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();

    final submit = await showGlassAlert<bool>(
      context: context,
      title: 'Add Model from URL',
      message: 'Enter a display name and direct .gguf download URL.',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameCtrl,
            style: AppType.subhead.copyWith(color: context.text),
            decoration: InputDecoration(
              hintText: 'Model name (e.g. Llama 3 8B)',
              fillColor: context.bg.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: urlCtrl,
            maxLines: 2,
            minLines: 1,
            keyboardType: TextInputType.url,
            style: AppType.subhead.copyWith(color: context.text),
            decoration: InputDecoration(
              hintText: 'https://huggingface.co/.../model.gguf',
              fillColor: context.bg.withValues(alpha: 0.55),
            ),
          ),
        ],
      ),
      actions: [
        const GlassAlertAction(label: 'Cancel', value: false),
        const GlassAlertAction(
          label: 'Add Model',
          value: true,
          isDefault: true,
        ),
      ],
    );

    if (submit != true || !context.mounted) return;
    final name = nameCtrl.text.trim();
    final url = urlCtrl.text.trim();
    if (name.isEmpty || url.isEmpty) {
      showGlassToast(
        context,
        'Enter both name and URL',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.orange,
      );
      return;
    }
    if (!url.startsWith('http')) {
      showGlassToast(
        context,
        'URL must start with http:// or https://',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.red,
      );
      return;
    }
    ctrl.addCustomUrlModel(name: name, url: url);
    showGlassToast(context, 'Added $name');
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 56),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 42, color: context.textD),
          const SizedBox(height: 14),
          Text(title, style: AppType.headline.copyWith(color: context.text)),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: AppType.footnote.copyWith(color: context.textM),
          ),
        ],
      ),
    );
  }
}
