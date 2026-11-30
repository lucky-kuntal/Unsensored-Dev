import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/ai_model_info.dart';
import '../models/download_state.dart';

class ModelCard extends StatelessWidget {
  final AiModelInfo model;
  final bool isDownloaded;
  final bool isCurrentlyDownloading;
  final DownloadState? downloadState;
  final bool isLoaded;
  final bool isLoadingModel;
  final String loadingStatusMsg;
  final double loadingProgress;
  final VoidCallback onDownload;
  final VoidCallback onCancelDownload;
  final VoidCallback onLoad;
  final VoidCallback onDelete;
  final VoidCallback? onRemoveCustom;
  final VoidCallback? onCancelLoad;
  final VoidCallback? onUnload;
  final ModelCompatibilityEvaluation? compatibility;
  final bool isVerifiedChecksum;
  final bool componentsReady;

  const ModelCard({
    super.key,
    required this.model,
    required this.isDownloaded,
    required this.isCurrentlyDownloading,
    this.downloadState,
    required this.isLoaded,
    required this.isLoadingModel,
    this.loadingStatusMsg = '',
    this.loadingProgress = 0.0,
    required this.onDownload,
    required this.onCancelDownload,
    required this.onLoad,
    required this.onDelete,
    this.onRemoveCustom,
    this.onCancelLoad,
    this.onUnload,
    this.compatibility,
    this.isVerifiedChecksum = false,
    this.componentsReady = true,
  });

  void _openMoreMenu(BuildContext context, BuildContext anchor) {
    final items = <IosMenuItem>[];
    if (isLoaded && onUnload != null) {
      items.add(
        IosMenuItem(
          label: 'Unload from Memory',
          icon: Icons.eject_rounded,
          onTap: onUnload,
        ),
      );
    }
    if (model.isCustom && onRemoveCustom != null) {
      if (items.isNotEmpty) items.add(const IosMenuItem.divider());
      items.add(
        IosMenuItem(
          label: 'Remove from Library',
          icon: Icons.delete_outline_rounded,
          destructive: true,
          onTap: onRemoveCustom,
        ),
      );
    } else if (isDownloaded) {
      if (items.isNotEmpty) items.add(const IosMenuItem.divider());
      items.add(
        IosMenuItem(
          label: 'Delete Model File',
          subtitle: 'Frees ${model.sizeGb} GB',
          icon: Icons.delete_outline_rounded,
          destructive: true,
          onTap: onDelete,
        ),
      );
    }
    if (items.isEmpty) return;
    Haptics.select();
    showIosMenu(context: context, anchorContext: anchor, items: items);
  }

  @override
  Widget build(BuildContext context) {
    final borderColor = isLoaded
        ? AppColors.green.withValues(alpha: 0.45)
        : (isLoadingModel || isCurrentlyDownloading)
            ? AppColors.orange.withValues(alpha: 0.45)
            : context.separator.withValues(alpha: 0.7);

    final labelColor = model.isUncensored
        ? AppColors.uncensored
        : model.isImage
            ? IosPalette.cyan
            : model.isCustom
                ? AppColors.custom
                : AppColors.standard;

    final compat = compatibility;
    final compatColor = switch (compat?.status) {
      ModelCompatibilityStatus.verifiedCompatible => AppColors.green,
      ModelCompatibilityStatus.expectedCompatible => IosPalette.cyan,
      ModelCompatibilityStatus.experimental => AppColors.orange,
      ModelCompatibilityStatus.insufficientResources ||
      ModelCompatibilityStatus.unsupportedArchitecture =>
        AppColors.red,
      _ => context.textD,
    };

    final hasMenu = (model.isCustom && onRemoveCustom != null) || isDownloaded;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: context.cell,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(Radii.card),
            side: BorderSide(color: borderColor, width: isLoaded ? 1.0 : 0.5),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Tags + More button ──
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        TagCapsule(model.label, color: labelColor),
                        if (model.badge.isNotEmpty)
                          TagCapsule(model.badge, color: context.text),
                        if (compat != null)
                          TagCapsule(compat.badgeLabel, color: compatColor),
                        if (isLoaded)
                          const TagCapsule(
                            'Active',
                            color: AppColors.green,
                            icon: Icons.check_circle_rounded,
                          ),
                        if (isLoadingModel)
                          const TagCapsule(
                            'Loading',
                            color: AppColors.orange,
                            icon: Icons.hourglass_top_rounded,
                          ),
                        if (isCurrentlyDownloading)
                          const TagCapsule(
                            'Downloading',
                            color: AppColors.orange,
                            icon: Icons.downloading_rounded,
                          ),
                      ],
                    ),
                  ),
                  if (hasMenu && !isCurrentlyDownloading && !isLoadingModel)
                    Builder(
                      builder: (btnCtx) => PressScale(
                        onTap: () => _openMoreMenu(context, btnCtx),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: context.cellRaised,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.more_horiz_rounded,
                            size: 17,
                            color: context.textM,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 11),

              // ── Model Name ──
              Text(
                model.name,
                style: AppType.headline.copyWith(color: context.text),
              ),
              const SizedBox(height: 6),

              // ── Specs row ──
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _SpecItem(
                    icon: Icons.sd_storage_outlined,
                    text: '${model.sizeGb} GB',
                  ),
                  _SpecItem(
                    icon: Icons.memory_rounded,
                    text:
                        '~${((compat?.estimatedRuntimeBytes ?? model.resolvedRuntimeMemoryBytes) / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB RAM',
                  ),
                  _SpecItem(
                    icon: model.isImage
                        ? Icons.image_outlined
                        : Icons.tune_rounded,
                    text: '${model.quantization} · ${model.format.toUpperCase()}',
                  ),
                  if (isDownloaded && !isCurrentlyDownloading)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isVerifiedChecksum
                              ? Icons.verified_user_rounded
                              : componentsReady
                                  ? Icons.offline_pin_rounded
                                  : Icons.warning_amber_rounded,
                          size: 14,
                          color: !componentsReady
                              ? AppColors.orange
                              : AppColors.green,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          !componentsReady
                              ? 'Component missing'
                              : isVerifiedChecksum
                                  ? 'SHA-256 Verified'
                                  : 'On Device',
                          style: AppType.caption.copyWith(
                            color: !componentsReady
                                ? AppColors.orange
                                : AppColors.green,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              if (model.license.isNotEmpty ||
                  (compat != null &&
                      (compat.status ==
                              ModelCompatibilityStatus.insufficientResources ||
                          compat.status ==
                              ModelCompatibilityStatus.unsupportedArchitecture ||
                          compat.status ==
                              ModelCompatibilityStatus.experimental))) ...[
                const SizedBox(height: 8),
                Text(
                  [
                    if (compat != null && !compat.canLoad) compat.reason,
                    'License: ${model.license}',
                  ].join(' · '),
                  style: AppType.caption.copyWith(
                    color: (compat != null && !compat.canLoad)
                        ? AppColors.red
                        : context.textD,
                  ),
                ),
              ],
              const SizedBox(height: 16),

              if (isLoadingModel)
                _buildLoadingProgress(context)
              else if (isCurrentlyDownloading && downloadState != null)
                _buildDownloadProgress(context, downloadState!)
              else
                _buildActions(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingProgress(BuildContext context) {
    final percent = (loadingProgress * 100).clamp(0, 100).toInt();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CapsuleProgress(
          value: loadingProgress <= 0 ? null : loadingProgress.clamp(0.0, 1.0),
          color: AppColors.orange,
          height: 6,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            TagCapsule('$percent%', color: AppColors.orange),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                loadingStatusMsg.isNotEmpty ? loadingStatusMsg : 'Loading…',
                style: AppType.footnote.copyWith(color: context.textM),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onCancelLoad != null)
              CapsuleButton(
                label: 'Stop',
                icon: Icons.stop_rounded,
                style: CapsuleStyle.destructive,
                compact: true,
                onPressed: onCancelLoad,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildDownloadProgress(BuildContext context, DownloadState ds) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CapsuleProgress(
          value: ds.progress.clamp(0.0, 1.0),
          color: context.primary,
          height: 6,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              '${ds.percent.toStringAsFixed(1)}%',
              style: AppType.subhead.copyWith(
                color: context.text,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 10),
            TagCapsule(
              ds.statusLabel.isNotEmpty ? ds.statusLabel : '⚡ ${ds.speedStr}',
              color: ds.statusLabel.isNotEmpty
                  ? AppColors.orange
                  : context.textM,
            ),
            const Spacer(),
            CapsuleButton(
              label: 'Cancel',
              icon: Icons.close_rounded,
              style: CapsuleStyle.destructive,
              compact: true,
              onPressed: onCancelDownload,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              '${ds.downloadedStr} / ${ds.totalStr}',
              style: AppType.caption.copyWith(color: context.textM),
            ),
            if (ds.statusLabel.isEmpty)
              Text(
                '${ds.remainingStr} left',
                style: AppType.caption.copyWith(color: context.textD),
              ),
            if (ds.speedBytesPerSec > 0 && ds.statusLabel.isEmpty)
              Text(
                'ETA ${ds.etaStr}',
                style: AppType.caption.copyWith(color: context.textD),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildActions(BuildContext context) {
    if (!isDownloaded) {
      return CapsuleButton(
        label: 'Download · ${model.sizeGb} GB',
        icon: Icons.arrow_downward_rounded,
        style: CapsuleStyle.filled,
        expand: true,
        onPressed: () {
          Haptics.select();
          onDownload();
        },
      );
    }

    if (!isLoaded) {
      final cantLoad = compatibility != null && !compatibility!.canLoad;
      final loadLabel = cantLoad
          ? compatibility!.badgeLabel
          : model.isImage
              ? 'Load in Studio'
              : 'Load into Memory';
      return Row(
        children: [
          Expanded(
            child: CapsuleButton(
              label: loadLabel,
              icon: model.isImage ? Icons.auto_awesome_rounded : Icons.bolt_rounded,
              style: cantLoad ? CapsuleStyle.tinted : CapsuleStyle.filled,
              color: cantLoad ? AppColors.red : null,
              expand: true,
              onPressed: () {
                Haptics.confirm();
                onLoad();
              },
            ),
          ),
          const SizedBox(width: 8),
          CapsuleButton(
            label: 'Delete',
            icon: Icons.delete_outline_rounded,
            style: CapsuleStyle.destructive,
            onPressed: model.isCustom && onRemoveCustom != null
                ? onRemoveCustom
                : onDelete,
          ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: AppColors.green.withValues(alpha: 0.14),
              shape: const StadiumBorder(),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: AppColors.green,
                ),
                const SizedBox(width: 6),
                Text(
                  'Loaded & Ready',
                  style: AppType.callout.copyWith(
                    color: AppColors.green,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (onUnload != null) ...[
          const SizedBox(width: 8),
          CapsuleButton(
            label: 'Unload',
            icon: Icons.eject_rounded,
            style: CapsuleStyle.tinted,
            color: AppColors.orange,
            onPressed: () {
              Haptics.select();
              onUnload!();
            },
          ),
        ],
      ],
    );
  }
}

class _SpecItem extends StatelessWidget {
  const _SpecItem({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: context.textD),
        const SizedBox(width: 4),
        Text(text, style: AppType.caption.copyWith(color: context.textM)),
      ],
    );
  }
}
