import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../design/design.dart';
import '../services/log_service.dart';

class LogsScreen extends StatefulWidget {
  const LogsScreen({super.key});

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  final _scrollCtrl = ScrollController();
  String _filter = 'ALL';
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
  }

  void _onScroll() {
    final s = _scrollCtrl.hasClients && _scrollCtrl.offset > 44;
    if (s != _scrolled) setState(() => _scrolled = s);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _copyAll(LogService logService) {
    Haptics.confirm();
    final text = logService.exportAll();
    Clipboard.setData(ClipboardData(text: text));
    showGlassToast(
      context,
      'Logs copied to clipboard',
      icon: Icons.copy_rounded,
    );
  }

  Future<void> _clearAll(LogService logService) async {
    if (logService.logs.isEmpty) return;
    Haptics.warn();
    final ok = await showGlassAlert<bool>(
      context: context,
      title: 'Clear Logs?',
      message: 'Remove all recorded diagnostic entries from memory?',
      actions: [
        const GlassAlertAction(label: 'Cancel', value: false),
        const GlassAlertAction(
          label: 'Clear',
          value: true,
          isDestructive: true,
          isDefault: true,
        ),
      ],
    );
    if (ok == true) {
      logService.clear();
      if (mounted) {
        showGlassToast(
          context,
          'Logs cleared',
          icon: Icons.delete_outline_rounded,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final logService = Get.find<LogService>();
    final topPad = FrostedTopBar.heightOf(context) + 6;
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: context.bg,
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(
            child: Obx(() {
              final allLogs = logService.logs.toList().reversed.toList();
              final filtered = _filter == 'ALL'
                  ? allLogs
                  : allLogs.where((e) => e.level == _filter).toList();

              return ListView(
                controller: _scrollCtrl,
                padding: EdgeInsets.only(
                  top: topPad,
                  bottom: bottomSafe + 96,
                ),
                children: [
                  LargeTitle(
                    'Logs',
                    subtitle: '${allLogs.length} runtime events recorded',
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: PillSegmentedControl<String>(
                      value: _filter,
                      onChanged: (v) => setState(() => _filter = v),
                      segments: const [
                        Segment('ALL', 'All'),
                        Segment('INFO', 'Info'),
                        Segment('WARN', 'Warn'),
                        Segment('ERROR', 'Error'),
                      ],
                    ),
                  ),
                  if (filtered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 56,
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.terminal_rounded,
                            size: 40,
                            color: context.textD,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No logs in this view',
                            style: AppType.headline.copyWith(
                              color: context.text,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Engine events, downloads and errors appear here.',
                            textAlign: TextAlign.center,
                            style: AppType.footnote.copyWith(
                              color: context.textM,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: context.cell,
                          shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(Radii.card),
                          ),
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < filtered.length; i++) ...[
                              if (i > 0)
                                Padding(
                                  padding: const EdgeInsets.only(left: 42),
                                  child: Container(
                                    height: 0.5,
                                    color: context.separator,
                                  ),
                                ),
                              _LogRow(entry: filtered[i]),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              );
            }),
          ),

          // Bottom fade + floating share button
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: BottomFadeScrim(height: bottomSafe + 92),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: bottomSafe + 16,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: CapsuleButton(
                  label: 'Copy All Logs to Share',
                  icon: Icons.ios_share_rounded,
                  expand: true,
                  onPressed: () => _copyAll(logService),
                ),
              ),
            ),
          ),

          // Frosted top bar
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
              title: 'Logs',
              showTitle: _scrolled,
              actions: [
                GlassIconButton(
                  icon: Icons.copy_rounded,
                  iconSize: 18,
                  tooltip: 'Copy all logs',
                  onPressed: () => _copyAll(logService),
                ),
                GlassIconButton(
                  icon: Icons.delete_outline_rounded,
                  iconSize: 19,
                  tooltip: 'Clear logs',
                  onPressed: () => _clearAll(logService),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  final LogEntry entry;
  const _LogRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final (levelColor, levelIcon) = switch (entry.level) {
      'ERROR' => (AppColors.red, Icons.error_outline_rounded),
      'WARN' => (AppColors.orange, Icons.warning_amber_rounded),
      _ => (AppColors.green, Icons.check_circle_outline_rounded),
    };

    final time = '${entry.timestamp.hour.toString().padLeft(2, '0')}:'
        '${entry.timestamp.minute.toString().padLeft(2, '0')}:'
        '${entry.timestamp.second.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(levelIcon, size: 16, color: levelColor),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      time,
                      style: AppType.mono.copyWith(
                        fontSize: 11,
                        color: context.textD,
                      ),
                    ),
                    if (entry.source != null) ...[
                      const SizedBox(width: 8),
                      TagCapsule(entry.source!, color: levelColor),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                SelectableText(
                  entry.message,
                  style: AppType.mono.copyWith(
                    fontSize: 12.5,
                    color: context.text,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
