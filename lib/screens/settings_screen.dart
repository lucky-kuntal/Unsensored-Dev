import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:llamadart/llamadart.dart';

import '../controllers/chat_controller.dart';
import '../controllers/model_controller.dart';
import '../controllers/theme_controller.dart';
import '../design/design.dart';
import '../models/device_profile.dart';
import '../services/adaptive_performance_controller.dart';
import '../services/background_optimizer_service.dart';
import '../services/chat_storage_service.dart';
import '../services/content_safety_service.dart';
import '../services/device_capability_service.dart';
import '../services/inference_recovery_service.dart';
import '../services/llm_service.dart';
import '../services/local_api_server_service.dart';
import '../services/model_manager.dart';
import '../services/platform_links.dart';
import '../services/runtime_backend_registry.dart';

class SettingsScreen extends StatelessWidget {
  final bool embedded;

  const SettingsScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    if (embedded) {
      return const _SettingsBody(embedded: true);
    }
    return Scaffold(
      backgroundColor: context.bg,
      extendBody: true,
      body: const _SettingsBody(embedded: false),
    );
  }
}

class _SettingsBody extends StatefulWidget {
  final bool embedded;
  const _SettingsBody({required this.embedded});

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  final _scrollCtrl = ScrollController();
  late final TextEditingController _sysPromptCtrl;
  StreamSubscription<int>? _reselectSub;
  Worker? _promptWorker;
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    final chatCtrl = Get.find<ChatController>();
    _sysPromptCtrl = TextEditingController(text: chatCtrl.systemPrompt.value);
    _promptWorker = ever<String>(chatCtrl.systemPrompt, (val) {
      if (_sysPromptCtrl.text != val) {
        _sysPromptCtrl.text = val;
      }
    });
    _scrollCtrl.addListener(_onScroll);
    _reselectSub = TabReselect.stream.listen((tab) {
      if (tab == 3 && _scrollCtrl.hasClients) {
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
    _promptWorker?.dispose();
    _reselectSub?.cancel();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _sysPromptCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chatCtrl = Get.find<ChatController>();
    final modelManager = Get.find<ModelManager>();
    final themeCtrl = Get.find<ThemeController>();
    final glassCtrl = Get.find<GlassController>();
    final apiServer = Get.find<LocalApiServerService>();
    final storage = Get.find<ChatStorageService>();

    final topPad = FrostedTopBar.heightOf(context) + 6;
    final bottomPad = widget.embedded
        ? Metrics.bottomChromeSpace(context)
        : MediaQuery.viewPaddingOf(context).bottom + 28;

    return Stack(
      children: [
        Positioned.fill(
          child: ListView(
            controller: _scrollCtrl,
            padding: EdgeInsets.only(top: topPad, bottom: bottomPad),
            children: [
              const LargeTitle('Settings'),

              // ── Appearance & Liquid Glass ──────────────────
              InsetGroup(
                header: 'Appearance',
                footer:
                    'Performance and Off modes lower backdrop blur to reserve GPU headroom for faster LLM token generation.',
                dividerIndent: 58,
                children: [
                  Obx(
                    () => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const IconTile(
                                Icons.contrast_rounded,
                                color: IosPalette.purple,
                              ),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Text(
                                  'Theme',
                                  style: AppType.body.copyWith(
                                    color: context.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          PillSegmentedControl<bool>(
                            value: themeCtrl.isDarkMode,
                            onChanged: (wantDark) {
                              if (wantDark != themeCtrl.isDarkMode) {
                                themeCtrl.toggleTheme();
                              }
                            },
                            segments: const [
                              Segment(
                                false,
                                'Light',
                                icon: Icons.light_mode_rounded,
                              ),
                              Segment(
                                true,
                                'Dark',
                                icon: Icons.dark_mode_rounded,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Obx(
                    () => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const IconTile(
                                Icons.blur_on_rounded,
                                color: IosPalette.cyan,
                              ),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Text(
                                  'Glass Quality',
                                  style: AppType.body.copyWith(
                                    color: context.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          PillSegmentedControl<GlassQuality>(
                            value: glassCtrl.quality.value,
                            onChanged: glassCtrl.setQuality,
                            segments: GlassQuality.values
                                .map((q) => Segment(q, q.label))
                                .toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Obx(
                    () => IosRow(
                      leading: const IconTile(
                        Icons.motion_photos_paused_rounded,
                        color: IosPalette.blue,
                      ),
                      title: 'Reduce Motion',
                      subtitle: 'Replace springs with quick fades',
                      chevron: false,
                      trailing: IosSwitch(
                        value: glassCtrl.reduceMotion.value,
                        onChanged: glassCtrl.setReduceMotion,
                      ),
                    ),
                  ),
                  if (Platform.isAndroid)
                    FutureBuilder<bool>(
                      future:
                          BackgroundOptimizerService.isOptimizationDisabled(),
                      builder: (context, snapshot) {
                        final disabled = snapshot.data ?? false;
                        return IosRow(
                          leading: const IconTile(
                            Icons.battery_charging_full_rounded,
                            color: AppColors.green,
                          ),
                          title: 'Unrestricted Battery',
                          subtitle: 'Prevent Android from stopping downloads',
                          chevron: !disabled,
                          trailing: disabled
                              ? const TagCapsule(
                                  'Enabled',
                                  color: AppColors.green,
                                  icon: Icons.check_circle_rounded,
                                )
                              : null,
                          onTap: () async {
                            Haptics.select();
                            await BackgroundOptimizerService
                                .openBatterySettings();
                            if (mounted) setState(() {});
                          },
                        );
                      },
                    ),
                ],
              ),

              // ── Generation ─────────────────────────────────
              InsetGroup(
                header: 'Generation',
                footer:
                    'Global system prompt applies to new chats. Existing chats keep their own prompt.',
                dividerIndent: 16,
                children: [
                  Obx(
                    () => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const IconTile(
                                Icons.thermostat_rounded,
                                color: AppColors.orange,
                              ),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Text(
                                  'Temperature',
                                  style: AppType.body.copyWith(
                                    color: context.text,
                                  ),
                                ),
                              ),
                              TagCapsule(
                                chatCtrl.temperature.value.toStringAsFixed(1),
                                color: context.text,
                              ),
                            ],
                          ),
                          Slider(
                            value: chatCtrl.temperature.value,
                            min: 0.0,
                            max: 2.0,
                            divisions: 20,
                            onChanged: chatCtrl.updateTemperature,
                          ),
                        ],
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
                            const IconTile(
                              Icons.psychology_rounded,
                              color: IosPalette.purple,
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Text(
                                'System Prompt',
                                style: AppType.body.copyWith(
                                  color: context.text,
                                ),
                              ),
                            ),
                            CapsuleButton(
                              label: 'Clear',
                              style: CapsuleStyle.destructive,
                              compact: true,
                              onPressed: () {
                                _sysPromptCtrl.clear();
                                chatCtrl.clearGlobalSystemPrompt();
                                showGlassToast(
                                  context,
                                  'System prompt cleared',
                                  icon: Icons.restart_alt_rounded,
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _sysPromptCtrl,
                          maxLines: 4,
                          minLines: 2,
                          style: AppType.subhead.copyWith(
                            color: context.text,
                            height: 1.45,
                          ),
                          decoration: InputDecoration(
                            hintText: 'e.g. You are an uncensored assistant…',
                            fillColor: context.cellRaised.withValues(
                              alpha: 0.55,
                            ),
                          ),
                          onChanged: chatCtrl.setGlobalSystemPrompt,
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // ── Hardware Configuration ─────────────────────
              _HardwareSettingsGroup(storage: storage),

              // ── Local API Server ───────────────────────────
              Obx(() {
                final running = apiServer.isRunning.value;
                final starting = apiServer.isStarting.value;
                final ready = apiServer.hasLoadedModel;
                final busy = apiServer.isBusy;
                final statusText = starting
                    ? 'Starting'
                    : running
                        ? ready
                            ? busy
                                ? 'Busy'
                                : 'Running'
                            : 'No model loaded'
                        : 'Stopped';
                final statusColor = running && ready
                    ? AppColors.green
                    : running
                        ? AppColors.orange
                        : context.textD;

                return InsetGroup(
                  header: 'Local OpenAI Server',
                  footer:
                      'Expose the loaded model to OpenAI-compatible clients. Use API key "local" if required.',
                  dividerIndent: 58,
                  children: [
                    IosRow(
                      leading: IconTile(
                        Icons.hub_rounded,
                        color: running ? AppColors.green : IosPalette.blue,
                      ),
                      title: 'Enable Server',
                      subtitle: apiServer.baseUrl,
                      chevron: false,
                      trailing: IosSwitch(
                        value: running,
                        onChanged: starting
                            ? null
                            : (enabled) async {
                                try {
                                  if (enabled) {
                                    await apiServer.start();
                                  } else {
                                    await apiServer.stop();
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    showGlassToast(
                                      context,
                                      e.toString(),
                                      icon: Icons.error_outline_rounded,
                                      iconColor: AppColors.red,
                                    );
                                  }
                                }
                              },
                      ),
                    ),
                    IosRow(
                      leading: const IconTile(
                        Icons.wifi_tethering_rounded,
                        color: AppColors.orange,
                      ),
                      title: 'LAN Access (0.0.0.0)',
                      subtitle: apiServer.allInterfaces.value
                          ? 'Visible to devices on your Wi-Fi'
                          : 'Restricted to this device only',
                      chevron: false,
                      trailing: IosSwitch(
                        value: apiServer.allInterfaces.value,
                        activeColor: AppColors.orange,
                        onChanged: starting
                            ? null
                            : (enabled) async {
                                try {
                                  await apiServer.setAllInterfaces(enabled);
                                } catch (e) {
                                  if (context.mounted) {
                                    showGlassToast(
                                      context,
                                      e.toString(),
                                      icon: Icons.error_outline_rounded,
                                      iconColor: AppColors.red,
                                    );
                                  }
                                }
                              },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              TagCapsule(statusText, color: statusColor),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FutureBuilder<String?>(
                                  future: apiServer.allInterfaces.value
                                      ? apiServer.getDeviceIp()
                                      : Future.value(null),
                                  builder: (context, snapshot) {
                                    String url = apiServer.baseUrl;
                                    if (apiServer.allInterfaces.value &&
                                        snapshot.hasData) {
                                      url =
                                          'http://${snapshot.data}:${apiServer.port.value}/v1';
                                    }
                                    return SelectableText(
                                      url,
                                      style: AppType.mono.copyWith(
                                        color: context.text,
                                        fontSize: 12.5,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: ValueKey('api-port-${apiServer.port.value}'),
                            initialValue: apiServer.port.value.toString(),
                            keyboardType: TextInputType.number,
                            style: AppType.subhead.copyWith(
                              color: context.text,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Server Port (1024–65535)',
                              fillColor: context.cellRaised.withValues(
                                alpha: 0.55,
                              ),
                            ),
                            onFieldSubmitted: (value) async {
                              final parsed = int.tryParse(value.trim());
                              if (parsed == null ||
                                  parsed < 1024 ||
                                  parsed > 65535) {
                                showGlassToast(
                                  context,
                                  'Enter a port between 1024 and 65535',
                                  icon: Icons.error_outline_rounded,
                                  iconColor: AppColors.orange,
                                );
                                return;
                              }
                              try {
                                await apiServer.setPort(parsed);
                                if (context.mounted) {
                                  showGlassToast(
                                    context,
                                    'Port updated to $parsed',
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  showGlassToast(
                                    context,
                                    e.toString(),
                                    icon: Icons.error_outline_rounded,
                                    iconColor: AppColors.red,
                                  );
                                }
                              }
                            },
                          ),
                          if (apiServer.errorMessage.value.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              apiServer.errorMessage.value,
                              style: AppType.caption.copyWith(
                                color: AppColors.red,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IosRow(
                      leading: const IconTile(
                        Icons.key_rounded,
                        color: IosPalette.cyan,
                      ),
                      title: 'API Bearer Token',
                      subtitle: storage.localApiBearerToken.isEmpty
                          ? 'Optional (no authentication required on localhost)'
                          : 'Bearer auth enforced on /v1/* routes',
                      onTap: () => _editBearerToken(context, storage),
                    ),
                    IosRow(
                      leading: const IconTile(
                        Icons.code_rounded,
                        color: IosPalette.purple,
                      ),
                      title: 'Sample Endpoints & Testing',
                      subtitle: '/health, /v1/models, /chat/completions & /images/generations',
                      onTap: () => Get.toNamed('/api-endpoints'),
                    ),
                  ],
                );
              }),

              // ── Safety & Governance ────────────────────────
              Builder(
                builder: (context) {
                  final safety = Get.find<ContentSafetyService>();
                  final recovery = Get.find<InferenceRecoveryService>();
                  return Obx(() => InsetGroup(
                        header: 'Safety & Recovery',
                        footer:
                            'Mandatory harm prevention stays active across all modes. '
                            'Crash recovery automatically reverts hazardous GPU drivers after unclean exits.',
                        dividerIndent: 58,
                        children: [
                          IosRow(
                            leading: const IconTile(
                              Icons.verified_user_rounded,
                              color: AppColors.green,
                            ),
                            title: '18+ Mature Image Safeguard',
                            subtitle: safety.isAdultConfirmed.value
                                ? 'Adult confirmation enabled for local studio prompts'
                                : 'Restricts adult NSFW diffusion keywords until confirmed',
                            chevron: false,
                            trailing: IosSwitch(
                              value: safety.isAdultConfirmed.value,
                              onChanged: safety.setAdultConfirmed,
                            ),
                          ),
                          IosRow(
                            leading: IconTile(
                              Icons.health_and_safety_rounded,
                              color: recovery.recoveredFromUncleanExit.value
                                  ? AppColors.orange
                                  : IosPalette.blue,
                            ),
                            title: 'Crash & Hang Recovery Guard',
                            subtitle: recovery.recoveredFromUncleanExit.value
                                ? recovery.lastRecoverySummary.value
                                : 'Active — journal protects against GPU hangs & LMKD kills',
                            value: recovery.recoveredFromUncleanExit.value
                                ? 'Recovered'
                                : 'Nominal',
                            chevron: false,
                          ),
                        ],
                      ));
                },
              ),

              // ── Workspace & Creative Tools ─────────────────
              InsetGroup(
                header: 'Workspace & Creative Tools',
                dividerIndent: 58,
                children: [
                  IosRow(
                    leading: const IconTile(
                      Icons.photo_library_rounded,
                      color: IosPalette.cyan,
                    ),
                    title: 'Gallery & Local/ESRGAN Upscaler',
                    subtitle: 'Before/after inspector, batch export & enhancement',
                    onTap: () => Get.toNamed('/gallery'),
                  ),
                  IosRow(
                    leading: const IconTile(
                      Icons.model_training_rounded,
                      color: Color(0xFFA855F7),
                    ),
                    title: 'LoRA Training Studio',
                    subtitle: 'Dataset prep, captions & CUDA/ZIP LoRA workflows',
                    onTap: () => Get.toNamed('/training'),
                  ),
                  StatefulBuilder(
                    builder: (context, setRowState) => IosRow(
                      leading: const IconTile(
                        Icons.data_object_rounded,
                        color: IosPalette.blue,
                      ),
                      title: 'Structured JSON Output Mode',
                      subtitle:
                          'Default new chat turns to strict validated JSON replies',
                      chevron: false,
                      trailing: IosSwitch(
                        value: storage.jsonModeEnabled,
                        onChanged: (v) {
                          storage.jsonModeEnabled = v;
                          setRowState(() {});
                          showGlassToast(
                            context,
                            v ? 'JSON Mode enabled by default' : 'Standard text mode',
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),

              // ── Storage & Diagnostics ──────────────────────
              InsetGroup(
                header: 'Storage & Diagnostics',
                dividerIndent: 58,
                children: [
                  IosRow(
                    leading: const IconTile(
                      Icons.monitor_heart_rounded,
                      color: AppColors.green,
                    ),
                    title: 'Performance Monitor & Calibration',
                    subtitle: 'Live RAM, thermal guard, Vulkan probe & benchmarks',
                    onTap: () => Get.toNamed('/monitor'),
                  ),
                  IosRow(
                    leading: const IconTile(
                      Icons.folder_rounded,
                      color: IosPalette.blue,
                    ),
                    title: 'Models Directory',
                    subtitle: modelManager.modelsDir,
                    chevron: false,
                  ),
                  IosRow(
                    leading: const IconTile(
                      Icons.terminal_rounded,
                      color: AppColors.orange,
                    ),
                    title: 'Engine & App Logs',
                    subtitle: 'Inspect runtime messages & share traces',
                    onTap: () => Get.toNamed('/logs'),
                  ),
                  IosRow(
                    leading: const IconTile(
                      Icons.cleaning_services_rounded,
                      color: IosPalette.cyan,
                    ),
                    title: 'Clear Temporary Cache',
                    subtitle: 'Remove staged import files',
                    onTap: () {
                      Haptics.select();
                      Get.find<ModelController>().clearCache();
                    },
                  ),
                ],
              ),

              // ── Danger Zone ────────────────────────────────
              InsetGroup(
                header: 'Data',
                dividerIndent: 58,
                children: [
                  IosRow(
                    leading: const IconTile(
                      Icons.delete_forever_rounded,
                      color: AppColors.red,
                    ),
                    title: 'Delete All Conversations',
                    destructive: true,
                    chevron: false,
                    onTap: () async {
                      Haptics.warn();
                      final ok = await showGlassAlert<bool>(
                        context: context,
                        title: 'Delete All Chats?',
                        message:
                            'Every conversation stored on this device will be permanently erased.',
                        actions: [
                          const GlassAlertAction(label: 'Cancel', value: false),
                          const GlassAlertAction(
                            label: 'Delete All',
                            value: true,
                            isDestructive: true,
                            isDefault: true,
                          ),
                        ],
                      );
                      if (ok == true) {
                        for (final c in chatCtrl.chats.toList()) {
                          chatCtrl.deleteChat(c.id);
                        }
                        if (context.mounted) {
                          showGlassToast(
                            context,
                            'All conversations deleted',
                            icon: Icons.delete_outline_rounded,
                          );
                        }
                      }
                    },
                  ),
                ],
              ),

              // ── Developer & Branding ───────────────────────
              InsetGroup(
                header: 'Developer',
                footer:
                    'Source-available local AI workspace for Android & Windows · PolyForm Noncommercial 1.0.0.',
                dividerIndent: 58,
                children: [
                  IosRow(
                    leading: Container(
                      width: 34,
                      height: 34,
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFA855F7).withValues(alpha: 0.75),
                          width: 1.5,
                        ),
                      ),
                      child: ClipOval(
                        child: Image.asset(
                          'assets/images/lucky_kuntal_avatar.jpg',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    title: 'Lucky Kuntal',
                    subtitle: 'Dedicated Developer Profile & Credits',
                    value: '@lucky-kuntal',
                    onTap: () {
                      Haptics.select();
                      Get.toNamed('/developer');
                    },
                  ),
                  const IosRow(
                    leading: UnDevMark(size: 30, cornerRadius: 8),
                    title: 'Unsensored Dev',
                    subtitle: 'Built by Lucky Kuntal · PolyForm Noncommercial 1.0.0',
                    value: 'v1.2.0',
                    chevron: false,
                  ),
                  IosRow(
                    leading: const IconTile(
                      Icons.code_rounded,
                      color: IosPalette.darkCellRaised,
                    ),
                    title: 'GitHub Repository',
                    subtitle: 'github.com/lucky-kuntal/Unsensored-Dev',
                    onTap: () async {
                      Haptics.select();
                      final opened = await PlatformLinks.openUrl(
                        'https://github.com/lucky-kuntal/Unsensored-Dev',
                      );
                      if (!opened && context.mounted) {
                        showGlassToast(
                          context,
                          'Copied repository URL to clipboard',
                          icon: Icons.copy_rounded,
                        );
                      }
                    },
                  ),
                  IosRow(
                    leading: const IconTile(
                      Icons.system_update_alt_rounded,
                      color: AppColors.green,
                    ),
                    title: 'Check Releases & Builds',
                    subtitle: 'Android ARM64 APK & Windows x64 CUDA/Vulkan builds',
                    onTap: () async {
                      Haptics.select();
                      final opened = await PlatformLinks.openUrl(
                        'https://github.com/lucky-kuntal/Unsensored-Dev/releases',
                      );
                      if (!opened && context.mounted) {
                        showGlassToast(
                          context,
                          'Copied releases URL to clipboard',
                          icon: Icons.copy_rounded,
                        );
                      }
                    },
                  ),
                ],
              ),

              // ── Footer ─────────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  children: [
                    Text(
                      'Unsensored Dev · v1.2.0',
                      style: AppType.footnote.copyWith(
                        color: context.textM,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Built by Lucky Kuntal (@lucky-kuntal) · PolyForm Noncommercial 1.0.0',
                      style: AppType.caption.copyWith(color: context.textD),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
            title: 'Settings',
            showTitle: _scrolled,
          ),
        ),
      ],
    );
  }

  Future<void> _editBearerToken(
    BuildContext context,
    ChatStorageService storage,
  ) async {
    final tokenCtrl = TextEditingController(text: storage.localApiBearerToken);
    final save = await showGlassAlert<bool>(
      context: context,
      title: 'Local API Bearer Token',
      message: 'Leave empty to allow unauthenticated loopback requests.',
      content: TextField(
        controller: tokenCtrl,
        style: AppType.mono.copyWith(color: context.text),
        decoration: InputDecoration(
          hintText: 'sk-local-secret (optional)',
          fillColor: context.bg.withValues(alpha: 0.55),
        ),
      ),
      actions: const [
        GlassAlertAction(label: 'Cancel', value: false),
        GlassAlertAction(label: 'Save', value: true, isDefault: true),
      ],
    );
    if (save == true) {
      storage.localApiBearerToken = tokenCtrl.text.trim();
      if (mounted) {
        setState(() {});
      }
      if (context.mounted) {
        showGlassToast(
          context,
          storage.localApiBearerToken.isEmpty
              ? 'Bearer auth disabled'
              : 'Bearer token saved',
        );
      }
    }
  }
}

class _HardwareSettingsGroup extends StatefulWidget {
  final ChatStorageService storage;

  const _HardwareSettingsGroup({required this.storage});

  @override
  State<_HardwareSettingsGroup> createState() => _HardwareSettingsGroupState();
}

class _HardwareSettingsGroupState extends State<_HardwareSettingsGroup> {
  late String _backend;
  late double _gpuLayers;
  late int _contextSize;
  late String _kvCacheType;
  bool _showManual = false;

  late final DeviceCapabilityService _device =
      Get.find<DeviceCapabilityService>();
  late final AdaptivePerformanceController _perf =
      Get.find<AdaptivePerformanceController>();
  late final LlmService _llm = Get.find<LlmService>();
  late final RuntimeBackendRegistry _registry =
      Get.find<RuntimeBackendRegistry>();

  @override
  void initState() {
    super.initState();
    _syncFromStorage();
  }

  void _syncFromStorage() {
    final rawBackend = widget.storage.backendType.toLowerCase();
    _backend = const ['auto', 'cpu', 'vulkan', 'cuda', 'opencl']
            .contains(rawBackend)
        ? rawBackend
        : 'auto';
    _gpuLayers = widget.storage.gpuLayers.toDouble().clamp(0, 99);
    _contextSize = widget.storage.contextSize;
    _kvCacheType = const ['f16', 'q8_0', 'q4_0']
            .contains(widget.storage.kvCacheType.toLowerCase())
        ? widget.storage.kvCacheType.toLowerCase()
        : 'q8_0';
  }

  void _applySafeAutoConfig() {
    Haptics.confirm();
    final cap = _device.capabilityProfile.value;
    _perf.setMode(PerformanceMode.auto);
    final resolved = _perf.resolveLlmConfig(
      preferredBackendOverride: 'auto',
      kvOverride: KvCacheType.q8_0,
    );

    setState(() {
      _backend = 'auto';
      _gpuLayers = resolved.gpuLayers.toDouble();
      _contextSize = cap?.recommendedContextSize ?? resolved.contextSize;
      _kvCacheType = resolved.kvCacheType.name;
    });
    widget.storage.backendType = 'auto';
    widget.storage.gpuLayers = resolved.gpuLayers;
    widget.storage.contextSize = _contextSize;
    widget.storage.kvCacheType = _kvCacheType;

    showGlassToast(
      context,
      'Safe Auto profile applied · Reload model to apply',
      icon: Icons.auto_awesome_rounded,
    );
  }

  void _saveBackend(String val) {
    setState(() {
      _backend = val;
      if (val == 'cpu') {
        _gpuLayers = 0;
      } else if (val == 'vulkan' || val == 'cuda' || val == 'opencl') {
        if (_gpuLayers == 0) _gpuLayers = 99;
      }
    });
    widget.storage.backendType = val;
    widget.storage.gpuLayers = _gpuLayers.toInt();
    showGlassToast(context, 'Backend: ${val.toUpperCase()} · Reload model');
  }

  void _saveKvCache(String val) {
    setState(() => _kvCacheType = val);
    widget.storage.kvCacheType = val;
    showGlassToast(context, 'KV cache: ${val.toUpperCase()} · Reload model');
  }

  void _saveGpuLayers(double val) {
    setState(() => _gpuLayers = val);
    widget.storage.gpuLayers = val.toInt();
  }

  void _saveContextSize(int val) {
    setState(() => _contextSize = val);
    widget.storage.contextSize = val;
    showGlassToast(context, 'Context window set to $val tokens · Reload model');
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final snap = _device.snapshot.value;
      final prof = _device.capabilityProfile.value;
      final mode = _perf.performanceMode.value;
      final resolved = _perf.resolveLlmConfig(
        preferredBackendOverride: _backend,
        preferredContextOverride: _contextSize,
        gpuLayersOverride: _gpuLayers.toInt(),
      );
      final activeBackend = _llm.isLoaded.value
          ? '${_llm.activeBackendLabel.value} (${_llm.activeGpuLayers.value} layers)'
          : _registry.activeLlmBackend.value;
      final showMaliCaution =
          (_backend == 'vulkan' || _backend == 'opencl') &&
              prof?.gpuSafety == GpuDriverSafety.cautionUnified;

      return InsetGroup(
        header: 'Adaptive Performance & Compute',
        footer: showMaliCaution
            ? 'Unified mobile GPUs (Mali) share LPDDR bandwidth with SurfaceFlinger and may hang UI or run slower than ARM64 CPU unless calibrated.'
            : 'Performance modes directly alter thread count, KV cache precision, context cap, and batch sizing.',
        dividerIndent: 16,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const IconTile(
                      Icons.speed_rounded,
                      color: AppColors.green,
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Performance Mode',
                            style: AppType.body.copyWith(color: context.text),
                          ),
                          Text(
                            resolved.rationale,
                            style: AppType.footnote.copyWith(
                              color: context.textM,
                            ),
                          ),
                        ],
                      ),
                    ),
                    CapsuleButton(
                      label: 'Safe Auto',
                      icon: Icons.auto_awesome_rounded,
                      style: CapsuleStyle.tinted,
                      compact: true,
                      onPressed: _applySafeAutoConfig,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PillSegmentedControl<PerformanceMode>(
                  value: mode,
                  onChanged: (m) {
                    _perf.setMode(m);
                    setState(_syncFromStorage);
                    showGlassToast(
                      context,
                      'Mode: ${m.name.toUpperCase()}',
                    );
                  },
                  segments: const [
                    Segment(PerformanceMode.auto, 'Auto'),
                    Segment(PerformanceMode.eco, 'Eco'),
                    Segment(PerformanceMode.balanced, 'Balanced'),
                    Segment(PerformanceMode.performance, 'Perf'),
                  ],
                ),
                if (snap != null && prof != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Device: ${prof.tierLabel} · ${snap.availableRamGb.toStringAsFixed(1)}/'
                    '${snap.physicalRamGb.toStringAsFixed(1)} GB free · '
                    'Active runtime: $activeBackend',
                    style: AppType.caption.copyWith(
                      color: showMaliCaution ? AppColors.orange : context.textD,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IosRow(
            title: 'Live Monitor & Backend Calibration',
            subtitle: 'Test real tok/s & verify hardware acceleration',
            onTap: () => Get.toNamed('/monitor'),
          ),
          IosRow(
            title: 'Strict GPU Backend Lock',
            subtitle:
                'Fail loudly if requested GPU backend cannot initialize instead of falling back to CPU.',
            chevron: false,
            trailing: IosSwitch(
              value: widget.storage.strictBackendSelection,
              onChanged: (v) {
                widget.storage.strictBackendSelection = v;
                setState(() {});
                showGlassToast(
                  context,
                  v ? 'Strict GPU Lock enabled' : 'Automatic fallback enabled',
                );
              },
            ),
          ),
          IosRow(
            title: 'Manual Engine Overrides',
            value: _showManual ? 'Hide' : 'Configure',
            chevron: false,
            trailing: Icon(
              _showManual
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              color: context.textM,
            ),
            onTap: () {
              Haptics.tick();
              setState(() => _showManual = !_showManual);
            },
          ),
          if (_showManual)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Compute Backend',
                    style: AppType.subhead.copyWith(color: context.text),
                  ),
                  const SizedBox(height: 8),
                  PillSegmentedControl<String>(
                    value: (Platform.isWindows || Platform.isLinux)
                        ? (_backend == 'opencl' ? 'vulkan' : _backend)
                        : (_backend == 'cuda' ? 'auto' : _backend),
                    onChanged: _saveBackend,
                    segments: [
                      const Segment('auto', 'Auto'),
                      const Segment('cpu', 'CPU'),
                      const Segment('vulkan', 'Vulkan'),
                      if (Platform.isWindows || Platform.isLinux)
                        const Segment('cuda', 'CUDA')
                      else
                        const Segment('opencl', 'OpenCL'),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'KV Cache Precision',
                    style: AppType.subhead.copyWith(color: context.text),
                  ),
                  const SizedBox(height: 8),
                  PillSegmentedControl<String>(
                    value: _kvCacheType,
                    onChanged: _saveKvCache,
                    segments: const [
                      Segment('q8_0', 'Q8_0 (Rec)'),
                      Segment('q4_0', 'Q4_0 (Low RAM)'),
                      Segment('f16', 'F16'),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Context Window (Tokens)',
                    style: AppType.subhead.copyWith(color: context.text),
                  ),
                  const SizedBox(height: 8),
                  PillSegmentedControl<int>(
                    value: const [1024, 2048, 4096].contains(_contextSize)
                        ? _contextSize
                        : 2048,
                    onChanged: _saveContextSize,
                    segments: const [
                      Segment(1024, '1024'),
                      Segment(2048, '2048'),
                      Segment(4096, '4096'),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'GPU Offload Layers',
                        style: AppType.subhead.copyWith(color: context.text),
                      ),
                      TagCapsule(
                        _backend == 'cpu' ? '0 (CPU)' : '${_gpuLayers.toInt()}',
                        color: context.text,
                      ),
                    ],
                  ),
                  Slider(
                    value: _gpuLayers,
                    min: 0,
                    max: 99,
                    divisions: 99,
                    onChanged: _backend == 'cpu' ? null : _saveGpuLayers,
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }
}
