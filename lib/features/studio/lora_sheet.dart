import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../design/design.dart';
import '../../models/ai_model_info.dart';
import 'lora_manager_service.dart';

/// Displays imported LoRA adapters, checks compatibility against [activeModel],
/// and lets users toggle active LoRAs and adjust weights.
Future<void> showLoraManagerSheet(
  BuildContext context, {
  AiModelInfo? activeModel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => _LoraManagerSheet(activeModel: activeModel),
  );
}

class _LoraManagerSheet extends StatelessWidget {
  const _LoraManagerSheet({this.activeModel});

  final AiModelInfo? activeModel;

  @override
  Widget build(BuildContext context) {
    final loraMgr = Get.find<LoraManagerService>();

    return GlassSurface(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
      ),
      blur: 28,
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Obx(() {
          final items = loraMgr.adapters;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              Row(
                children: [
                  Text(
                    'LoRA Adapters',
                    style: AppType.title2.copyWith(color: context.text),
                  ),
                  const Spacer(),
                  CapsuleButton(
                    label: 'Import LoRA',
                    icon: Icons.add_rounded,
                    style: CapsuleStyle.tinted,
                    compact: true,
                    onPressed: () async {
                      final picked = await FilePicker.platform.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: const ['safetensors', 'gguf', 'pt'],
                      );
                      final path = picked?.files.single.path;
                      if (path == null || path.isEmpty) return;
                      try {
                        await loraMgr.importLoraFile(path);
                        if (context.mounted) {
                          showGlassToast(context, 'LoRA imported cleanly');
                        }
                      } catch (e) {
                        if (context.mounted) {
                          showGlassToast(context, 'Import failed: $e');
                        }
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Attach Safetensors diffusion LoRAs or GGUF LLM adapters from local storage.',
                style: AppType.caption.copyWith(color: context.textM),
              ),
              const SizedBox(height: 14),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'No LoRA adapters imported yet.\nTap Import LoRA or train one in Training Studio.',
                      textAlign: TextAlign.center,
                      style: AppType.subhead.copyWith(color: context.textM),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, idx) {
                      final item = items[idx];
                      final compat = activeModel != null
                          ? loraMgr.checkCompatibility(item, activeModel!)
                          : null;
                      final mb = (item.fileSizeBytes / (1024 * 1024))
                          .toStringAsFixed(1);

                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: context.cell,
                          borderRadius: BorderRadius.circular(Radii.row),
                          border: Border.all(
                            color: compat != null && !compat.compatible
                                ? AppColors.red.withValues(alpha: 0.45)
                                : context.separator,
                            width: 0.6,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: AppType.headline.copyWith(
                                          color: context.text,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${item.targetLabel} · $mb MB · ${item.sha256.substring(0, 8)}',
                                        style: AppType.caption.copyWith(
                                          color: context.textM,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IosSwitch(
                                  value: item.enabled,
                                  onChanged: (v) =>
                                      loraMgr.toggleAdapter(item.id, v),
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: context.textD,
                                  ),
                                  onPressed: () =>
                                      loraMgr.removeAdapter(item.id),
                                ),
                              ],
                            ),
                            if (compat != null &&
                                !compat.compatible &&
                                compat.warning != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  compat.warning!,
                                  style: AppType.caption.copyWith(
                                    color: AppColors.red,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Text(
                                  'Strength',
                                  style: AppType.caption.copyWith(
                                    color: context.textM,
                                  ),
                                ),
                                Expanded(
                                  child: Slider(
                                    value: item.weight,
                                    min: -1.5,
                                    max: 1.5,
                                    divisions: 30,
                                    onChanged: (v) =>
                                        loraMgr.updateWeight(item.id, v),
                                  ),
                                ),
                                SizedBox(
                                  width: 42,
                                  child: Text(
                                    item.weight.toStringAsFixed(2),
                                    textAlign: TextAlign.right,
                                    style: AppType.mono.copyWith(
                                      color: context.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        }),
      ),
    );
  }
}
