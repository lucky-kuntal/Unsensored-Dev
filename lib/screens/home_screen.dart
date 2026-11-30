import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../controllers/chat_controller.dart';
import '../controllers/model_controller.dart';
import '../controllers/theme_controller.dart';
import '../design/design.dart';
import '../features/gallery/gallery_screen.dart';
import '../features/training/training_screen.dart';
import '../platform/desktop_window_service.dart';
import '../services/device_capability_service.dart';
import '../services/image_generation_service.dart';
import '../services/inference_recovery_service.dart';
import '../services/llm_service.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/chat_sidebar.dart';
import 'api_endpoints_screen.dart';
import 'image_studio_screen.dart';
import 'model_library_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _chatCtrl = Get.find<ChatController>();
  final _modelCtrl = Get.find<ModelController>();
  final _llm = Get.find<LlmService>();
  final _themeCtrl = Get.find<ThemeController>();
  final _msgController = TextEditingController();
  final _scrollController = ScrollController();

  bool _sidebarOpen = true;
  bool _autoScrollToBottom = true;
  String? _lastRenderedChatId;

  // Mobile bottom nav index: 0=Chat, 1=Studio, 2=Models, 3=Settings
  int _mobileTabIndex = 0;
  // Desktop navigation rail index: 0=Chat, 1=Studio, 2=Training, 3=Models, 4=Gallery, 5=API, 6=Settings
  int _desktopSection = 0;
  bool _tabCollapsed = false;
  double _scrollDelta = 0;
  bool _recoveryDismissed = false;

  Worker? _busyWorker;

  final GlobalKey<ScaffoldState> _mobileScaffoldKey =
      GlobalKey<ScaffoldState>();

  static const _suggestions = [
    (Icons.auto_awesome_rounded, 'Explain a complex topic simply'),
    (Icons.code_rounded, 'Write clean, production code'),
    (Icons.lightbulb_outline_rounded, 'Brainstorm creative ideas'),
    (Icons.psychology_outlined, 'Reason step-by-step offline'),
  ];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleChatScroll);
    GlassController.maybe?.busy.value = _llm.isGenerating.value;
    _busyWorker = ever<bool>(_llm.isGenerating, (generating) {
      GlassController.maybe?.busy.value = generating;
    });
  }

  @override
  void dispose() {
    _busyWorker?.dispose();
    _scrollController.removeListener(_handleChatScroll);
    _scrollController.dispose();
    _msgController.dispose();
    super.dispose();
  }

  void _handleChatScroll() {
    if (!_scrollController.hasClients) return;
    _autoScrollToBottom = _isNearBottom();
  }

  bool _isNearBottom() {
    if (!_scrollController.hasClients) return true;
    final position = _scrollController.position;
    return position.maxScrollExtent - position.pixels <= 120;
  }

  void _scrollToBottom({bool force = false, bool jump = false}) {
    if (!force && !_autoScrollToBottom) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      if (!force && !_autoScrollToBottom) return;
      final max = _scrollController.position.maxScrollExtent;
      if (jump) {
        if ((_scrollController.position.pixels - max).abs() > 1) {
          _scrollController.jumpTo(max);
        }
      } else {
        _scrollController.animateTo(
          max,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  bool _onScrollNotification(ScrollUpdateNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    // Only collapse/expand from real user drags, not programmatic auto-scroll.
    if (n.dragDetails == null) return false;
    final dy = n.scrollDelta ?? 0;
    if (dy == 0) return false;

    if ((dy > 0 && _scrollDelta < 0) || (dy < 0 && _scrollDelta > 0)) {
      _scrollDelta = 0;
    }
    _scrollDelta += dy;

    if (_scrollDelta >= 50 && !_tabCollapsed) {
      setState(() => _tabCollapsed = true);
      _scrollDelta = 0;
    } else if (_scrollDelta <= -50 && _tabCollapsed) {
      setState(() => _tabCollapsed = false);
      _scrollDelta = 0;
    }

    if (dy < -4 && _scrollController.hasClients) {
      final distanceFromBottom =
          _scrollController.position.maxScrollExtent - n.metrics.pixels;
      if (distanceFromBottom > 64 && _autoScrollToBottom) {
        _autoScrollToBottom = false;
        _chatCtrl.streamingController.setUserPausedScroll(true);
      }
    } else if (dy > 4 && _scrollController.hasClients) {
      final distanceFromBottom =
          _scrollController.position.maxScrollExtent - n.metrics.pixels;
      if (distanceFromBottom <= 32 && !_autoScrollToBottom) {
        _autoScrollToBottom = true;
        _chatCtrl.streamingController.resumeAutoScroll();
      }
    }
    return false;
  }

  void _send() {
    final text = _msgController.text.trim();
    if (text.isEmpty) return;

    Haptics.confirm();
    if (_chatCtrl.activeChat == null) {
      _chatCtrl.newChat();
    }

    _msgController.clear();
    _autoScrollToBottom = true;
    _chatCtrl.sendMessage(
      text,
      modelFilename: _modelCtrl.selectedModelFilename.value,
    );
    _scrollToBottom(force: true);
  }

  void _onTabReselect(int index) {
    if (index == 0) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 550),
          curve: Curves.fastOutSlowIn,
        );
      }
    } else {
      TabReselect.fire(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 768;

    return Stack(
      children: [
        if (isDesktop) _buildDesktopLayout() else _buildMobileLayout(),
        _buildLoadingOverlay(),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // GLOBAL MODEL IMPORT OVERLAY
  // ═══════════════════════════════════════════════════════════════
  Widget _buildLoadingOverlay() {
    return Obx(() {
      if (!_modelCtrl.isImportingModel.value) return const SizedBox.shrink();

      final progress = _modelCtrl.loadingProgress.value;
      final percent = (progress * 100).clamp(0, 100).toInt();
      final msg = _modelCtrl.loadingStatusMsg.value;
      final filename = _modelCtrl.loadingModelFilename.value ?? 'Model';
      final displayName = filename.endsWith('.gguf')
          ? filename.substring(0, filename.length - 5)
          : filename;

      return Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Positioned.fill(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.45),
                ),
              ),
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 330),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: GlassSurface(
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(Radii.sheet),
                    ),
                    blur: 28,
                    saturation: 1.7,
                    padding: const EdgeInsets.all(26),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 76,
                          height: 76,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox(
                                width: 76,
                                height: 76,
                                child: CircularProgressIndicator(
                                  value: progress <= 0
                                      ? null
                                      : progress.clamp(0.0, 1.0),
                                  strokeWidth: 4.5,
                                  backgroundColor: context.separator,
                                  valueColor: AlwaysStoppedAnimation(
                                    context.primary,
                                  ),
                                ),
                              ),
                              if (percent > 0)
                                Text(
                                  '$percent%',
                                  style: AppType.headline.copyWith(
                                    color: context.text,
                                  ),
                                )
                              else
                                Icon(
                                  Icons.downloading_rounded,
                                  size: 24,
                                  color: context.textM,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          displayName,
                          style: AppType.headline.copyWith(color: context.text),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          msg.isNotEmpty ? msg : 'Importing model file...',
                          style: AppType.footnote.copyWith(color: context.textM),
                          textAlign: TextAlign.center,
                        ),
                        if (progress == 0) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Large models (5 GB+) take 30–50s for Android to stage.',
                            style: AppType.caption.copyWith(
                              color: context.textD,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: 20),
                        CapsuleButton(
                          label: 'Cancel Import',
                          icon: Icons.close_rounded,
                          style: CapsuleStyle.destructive,
                          expand: true,
                          onPressed: _modelCtrl.cancelImport,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  // ═══════════════════════════════════════════════════════════════
  // MOBILE LAYOUT — Floating LiquidTabBar + Frosted Drawer
  // ═══════════════════════════════════════════════════════════════
  Widget _buildMobileLayout() {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final hideTabBar = _mobileTabIndex == 0 && keyboardInset > 48;
    final barBottom = Metrics.tabBarBottom(context);

    return Scaffold(
      key: _mobileScaffoldKey,
      backgroundColor: context.bg,
      resizeToAvoidBottomInset: false,
      drawerScrimColor: Colors.black.withValues(
        alpha: context.isDark ? 0.45 : 0.22,
      ),
      drawer: _buildFrostedDrawer(),
      body: NotificationListener<ScrollUpdateNotification>(
        onNotification: _onScrollNotification,
        child: Stack(
          children: [
            Positioned.fill(
              child: IndexedStack(
                index: _mobileTabIndex,
                children: [
                  _buildMobileChatTab(keyboardInset: keyboardInset),
                  ImageStudioScreen(
                    embedded: true,
                    onOpenModelsTab: () => setState(() => _mobileTabIndex = 2),
                  ),
                  const ModelLibraryScreen(embedded: true),
                  const SettingsScreen(embedded: true),
                ],
              ),
            ),
            if (!hideTabBar)
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: BottomFadeScrim(height: 140),
              ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 240),
              curve: SpringCurves.uiKit,
              left: Metrics.tabBarSideMargin,
              right: Metrics.tabBarSideMargin,
              bottom: hideTabBar ? -110 : barBottom,
              child: LiquidTabBar(
                index: _mobileTabIndex,
                collapsed: _tabCollapsed,
                onExpand: () => setState(() => _tabCollapsed = false),
                onReselect: _onTabReselect,
                onChanged: (i) {
                  FocusScope.of(context).unfocus();
                  setState(() {
                    _mobileTabIndex = i;
                    _tabCollapsed = false;
                    _scrollDelta = 0;
                  });
                },
                items: const [
                  LiquidTabItem(
                    icon: Icons.chat_bubble_outline_rounded,
                    selectedIcon: Icons.chat_bubble_rounded,
                    label: 'Chat',
                  ),
                  LiquidTabItem(
                    icon: Icons.auto_awesome_outlined,
                    selectedIcon: Icons.auto_awesome_rounded,
                    label: 'Studio',
                  ),
                  LiquidTabItem(
                    icon: Icons.layers_outlined,
                    selectedIcon: Icons.layers_rounded,
                    label: 'Models',
                  ),
                  LiquidTabItem(
                    icon: Icons.tune_rounded,
                    selectedIcon: Icons.tune_rounded,
                    label: 'Settings',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFrostedDrawer() {
    final dark = context.isDark;
    return Drawer(
      width: math.min(310, MediaQuery.sizeOf(context).width * 0.84),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: GlassSurface(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
        ),
        blur: 28,
        saturation: 1.7,
        tint: dark ? const Color(0xCC0D0D0F) : const Color(0xE0F7F7F9),
        shadowBlur: 32,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
                child: Row(
                  children: [
                    const UnDevMark(size: 36, cornerRadius: 10),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Unsensored Dev',
                            style: AppType.headline.copyWith(color: context.text),
                          ),
                          Text(
                            'Chat History',
                            style: AppType.caption.copyWith(color: context.textM),
                          ),
                        ],
                      ),
                    ),
                    GlassIconButton(
                      icon: Icons.edit_square,
                      size: 38,
                      iconSize: 18,
                      tooltip: 'New Chat',
                      onPressed: () {
                        Haptics.select();
                        _chatCtrl.newChat();
                        Navigator.pop(context);
                      },
                    ),
                  ],
                ),
              ),
              Container(height: 0.5, color: context.separator),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: CapsuleButton(
                        label: 'Monitor',
                        icon: Icons.monitor_heart_rounded,
                        style: CapsuleStyle.tinted,
                        compact: true,
                        onPressed: () {
                          Navigator.pop(context);
                          Get.toNamed('/monitor');
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: CapsuleButton(
                        label: 'Studio',
                        icon: Icons.auto_awesome_rounded,
                        style: CapsuleStyle.tinted,
                        compact: true,
                        onPressed: () {
                          Navigator.pop(context);
                          setState(() => _mobileTabIndex = 1);
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: CapsuleButton(
                        label: 'Logs',
                        icon: Icons.terminal_rounded,
                        style: CapsuleStyle.tinted,
                        compact: true,
                        onPressed: () {
                          Navigator.pop(context);
                          Get.toNamed('/logs');
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ChatSidebar(
                  onNewChat: () {
                    _chatCtrl.newChat();
                    Navigator.pop(context);
                  },
                  onSelectChat: (id) {
                    _chatCtrl.switchChat(id);
                    Navigator.pop(context);
                  },
                  onDeleteChat: _chatCtrl.deleteChat,
                  showNewChatButton: false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileChatTab({required double keyboardInset}) {
    final topBarH = FrostedTopBar.heightOf(context);
    final tabClearance = Metrics.bottomChromeSpace(context);
    final composerBottom = keyboardInset > 48
        ? keyboardInset + 8
        : tabClearance - 4;

    return Stack(
      children: [
        // Ambient mesh backdrop (drifts once for 8s on model/state change, then rests)
        Positioned.fill(
          child: Obx(() {
            final loaded = _llm.isLoaded.value;
            final hasMsgs = (_chatCtrl.activeChat?.messages.isNotEmpty ?? false);
            return AmbientMesh(
              colors: loaded
                  ? const [
                      Color(0xFF30D158),
                      Color(0xFF0A84FF),
                      Color(0xFF6E44FF),
                      Color(0xFF00C2D1),
                    ]
                  : AmbientMesh.defaultColors,
              trigger: '${loaded}_${_modelCtrl.selectedModelFilename.value}',
              intensity: hasMsgs ? 0.0 : 0.72,
            );
          }),
        ),

        // Messages / Welcome
        Positioned.fill(
          child: _buildChatMessages(
            topPadding: topBarH + 14,
            bottomPadding: composerBottom + 78,
          ),
        ),

        // Model loading progress banner (floating glass card below top bar)
        Positioned(
          top: topBarH + 8,
          left: 16,
          right: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildRecoveryBanner(),
              _buildModelLoadingBanner(),
            ],
          ),
        ),

        // Floating glass composer
        AnimatedPositioned(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          left: 16,
          right: 16,
          bottom: composerBottom,
          child: _buildComposer(),
        ),

        // Frosted top bar
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: FrostedTopBar(
            leading: GlassIconButton(
              icon: Icons.menu_rounded,
              tooltip: 'Chat History',
              onPressed: () {
                Haptics.tick();
                _mobileScaffoldKey.currentState?.openDrawer();
              },
            ),
            center: _buildModelPill(),
            actions: [
              GlassIconButton(
                icon: Icons.edit_square,
                iconSize: 18,
                tooltip: 'New Chat',
                onPressed: () {
                  Haptics.select();
                  _chatCtrl.newChat();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRecoveryBanner() {
    if (_recoveryDismissed) return const SizedBox.shrink();
    InferenceRecoveryService? recovery;
    try {
      recovery = Get.find<InferenceRecoveryService>();
    } catch (_) {
      return const SizedBox.shrink();
    }
    return Obx(() {
      if (!recovery!.recoveredFromUncleanExit.value || _recoveryDismissed) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GlassSurface(
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(Radii.row + 4),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(
                Icons.health_and_safety_rounded,
                size: 18,
                color: AppColors.orange,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  recovery.lastRecoverySummary.value,
                  style: AppType.caption.copyWith(color: context.text),
                ),
              ),
              GlassIconButton(
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 16,
                onPressed: () {
                  recovery!.recoveredFromUncleanExit.value = false;
                  setState(() => _recoveryDismissed = true);
                },
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildModelLoadingBanner() {
    return Obx(() {
      if (!_modelCtrl.isLoadingModel.value) return const SizedBox.shrink();
      final progress = _modelCtrl.loadingProgress.value;
      final percent = (progress * 100).clamp(0, 100).toInt();
      final msg = _modelCtrl.loadingStatusMsg.value;

      return GlassSurface(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(Radii.row + 4),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation(AppColors.orange),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    msg.isNotEmpty ? msg : 'Loading model into memory...',
                    style: AppType.footnote.copyWith(color: context.onGlass),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TagCapsule('$percent%', color: AppColors.orange),
              ],
            ),
            const SizedBox(height: 8),
            CapsuleProgress(
              value: progress <= 0 ? null : progress.clamp(0.0, 1.0),
              color: AppColors.orange,
              height: 5,
            ),
          ],
        ),
      );
    });
  }

  Widget _buildModelPill() {
    return Obx(() {
      final fname = _modelCtrl.selectedModelFilename.value;
      final info = fname != null ? _modelCtrl.getModelInfo(fname) : null;
      final loaded = _llm.isLoaded.value;
      final isLoading = _llm.isLoadingModel.value;
      final label = isLoading
          ? 'Loading…'
          : loaded
              ? (info?.name ?? fname ?? 'Model')
              : 'Select Model';

      final dotColor = isLoading
          ? AppColors.orange
          : loaded
              ? AppColors.green
              : context.textD;

      return PressScale(
        onTap: () {
          Haptics.tick();
          _showModelPicker(context);
        },
        child: GlassSurface(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7.5,
                height: 7.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dotColor,
                  boxShadow: loaded
                      ? [
                          BoxShadow(
                            color: AppColors.green.withValues(alpha: 0.55),
                            blurRadius: 6,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.subhead.copyWith(
                    color: context.onGlass,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: context.onGlass.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      );
    });
  }

  void _showModelPicker(BuildContext context) {
    final downloaded = _modelCtrl.downloadedModels;
    if (downloaded.isEmpty) {
      setState(() => _mobileTabIndex = 2);
      return;
    }

    showGlassSheet(
      context: context,
      builder: (sheetCtx) => SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetHeader(
              title: 'Active Model',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Obx(() {
                    if (!_llm.isLoaded.value) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: CapsuleButton(
                        label: 'Unload',
                        icon: Icons.eject_rounded,
                        style: CapsuleStyle.tinted,
                        color: AppColors.orange,
                        compact: true,
                        onPressed: () {
                          Haptics.select();
                          _modelCtrl.unloadCurrentModel();
                          Navigator.pop(sheetCtx);
                        },
                      ),
                    );
                  }),
                  CapsuleButton(
                    label: 'Library',
                    style: CapsuleStyle.tinted,
                    compact: true,
                    onPressed: () {
                      Navigator.pop(sheetCtx);
                      setState(() => _mobileTabIndex = 2);
                    },
                  ),
                ],
              ),
            ),
            InsetGroup(
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              dividerIndent: 56,
              children: downloaded.map((filename) {
                final info = _modelCtrl.getModelInfo(filename);
                final isActive =
                    _modelCtrl.selectedModelFilename.value == filename &&
                        _llm.isLoaded.value;
                final isLoading =
                    _modelCtrl.loadingModelFilename.value == filename;

                return IosRow(
                  leading: IconTile(
                    isActive
                        ? Icons.check_rounded
                        : Icons.memory_rounded,
                    color: isActive
                        ? AppColors.green
                        : isLoading
                            ? AppColors.orange
                            : IosPalette.darkCellRaised,
                  ),
                  title: info?.name ?? filename,
                  subtitle: info != null
                      ? '${info.sizeGb} GB · Min ${info.minRamGb} GB RAM'
                      : 'Custom GGUF model',
                  chevron: false,
                  trailing: isActive
                      ? const TagCapsule('Loaded', color: AppColors.green)
                      : isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.orange,
                              ),
                            )
                          : Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 14,
                              color: sheetCtx.textD,
                            ),
                  onTap: () {
                    Haptics.select();
                    Navigator.pop(sheetCtx);
                    if (!isActive && !isLoading) {
                      _modelCtrl.loadModel(filename);
                    }
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // DESKTOP LAYOUT — Preserved & harmonized with new tokens
  // ═══════════════════════════════════════════════════════════════
  // DESKTOP SHELL — 7-Section Obsidian Workspace + Shortcuts
  // ═══════════════════════════════════════════════════════════════
  Widget _buildDesktopLayout() {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            setState(() => _desktopSection = 0),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            setState(() => _desktopSection = 1),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            setState(() => _desktopSection = 2),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            setState(() => _desktopSection = 3),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            setState(() => _desktopSection = 4),
        const SingleActivator(LogicalKeyboardKey.digit6, control: true): () =>
            setState(() => _desktopSection = 5),
        const SingleActivator(LogicalKeyboardKey.digit7, control: true): () =>
            setState(() => _desktopSection = 6),
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            setState(() => _sidebarOpen = !_sidebarOpen),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          setState(() => _desktopSection = 0);
          _chatCtrl.newChat();
        },
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
          setState(() => _desktopSection = 0);
          _chatCtrl.newChat();
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          _chatCtrl.stopGeneration();
          try {
            Get.find<ImageGenerationService>().cancelGeneration();
          } catch (_) {}
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: context.bg,
          body: Row(
            children: [
              _buildDesktopNavRail(),
              if (_desktopSection == 0 && _sidebarOpen)
                SizedBox(
                  width: 266,
                  child: Container(
                    decoration: BoxDecoration(
                      color: context.surface,
                      border: Border(
                        right: BorderSide(color: context.separator, width: 0.5),
                      ),
                    ),
                    child: ChatSidebar(
                      onNewChat: _chatCtrl.newChat,
                      onSelectChat: _chatCtrl.switchChat,
                      onDeleteChat: _chatCtrl.deleteChat,
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  children: [
                    _buildDesktopTopBar(),
                    Expanded(
                      child: IndexedStack(
                        index: _desktopSection,
                        children: [
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 880),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: NotificationListener<
                                        ScrollUpdateNotification>(
                                      onNotification: _onScrollNotification,
                                      child: _buildChatMessages(
                                        topPadding: 16,
                                        bottomPadding: 16,
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        20, 4, 20, 18),
                                    child: _buildComposer(),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          ImageStudioScreen(
                            embedded: true,
                            onOpenModelsTab: () =>
                                setState(() => _desktopSection = 3),
                          ),
                          const TrainingScreen(embeddedInDesktopShell: true),
                          const ModelLibraryScreen(embedded: true),
                          GalleryScreen(
                            embeddedInDesktopShell: true,
                            onSendToImg2Img: (_, _) =>
                                setState(() => _desktopSection = 1),
                          ),
                          const ApiEndpointsScreen(embedded: true),
                          const SettingsScreen(embedded: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopNavRail() {
    const sections = [
      (0, 'Chat', Icons.chat_bubble_outline_rounded, 'Ctrl+1'),
      (1, 'Studio', Icons.auto_awesome_rounded, 'Ctrl+2'),
      (2, 'Training', Icons.model_training_rounded, 'Ctrl+3'),
      (3, 'Models', Icons.layers_outlined, 'Ctrl+4'),
      (4, 'Gallery', Icons.photo_library_outlined, 'Ctrl+5'),
      (5, 'API', Icons.hub_outlined, 'Ctrl+6'),
      (6, 'Settings', Icons.tune_rounded, 'Ctrl+7'),
    ];

    return Container(
      width: 84,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(
        color: context.surface,
        border: Border(
          right: BorderSide(color: context.separator, width: 0.5),
        ),
      ),
      child: Column(
        children: [
          UnDevMark(size: 38, cornerRadius: 11),
          const SizedBox(height: 16),
          for (final s in sections) ...[
            Tooltip(
              message: '${s.$2} (${s.$4})',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _desktopSection = s.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: _desktopSection == s.$1
                        ? context.cellRaised
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _desktopSection == s.$1
                          ? context.separator
                          : Colors.transparent,
                      width: 0.6,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        s.$3,
                        size: 20,
                        color: _desktopSection == s.$1
                            ? context.text
                            : context.textM,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.$2,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: _desktopSection == s.$1
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _desktopSection == s.$1
                              ? context.text
                              : context.textM,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
          const Spacer(),
          if (Get.isRegistered<DeviceCapabilityService>())
            Obx(() {
              final snap = Get.find<DeviceCapabilityService>().snapshot.value;
              final vramFree = snap?.dedicatedVramFreeGb ?? 0;
              final label = snap != null && snap.dedicatedVramTotalBytes > 0
                  ? '${vramFree.toStringAsFixed(1)}G\nVRAM'
                  : '${(snap?.availableRamGb ?? 0).toStringAsFixed(1)}G\nRAM';
              return Tooltip(
                message: 'Hardware Monitor & Telemetry',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Get.toNamed('/monitor'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 8, horizontal: 6),
                    decoration: BoxDecoration(
                      color: context.cell,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: AppType.mono.copyWith(
                        fontSize: 10,
                        color: context.textM,
                      ),
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildDesktopTopBar() {
    const titles = [
      'Local Chat',
      'Image Studio',
      'Training Studio',
      'Model Library',
      'Asset Gallery',
      'Local OpenAI API',
      'Settings & Engine',
    ];
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: context.bg,
        border: Border(
          bottom: BorderSide(color: context.separator, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          if (_desktopSection == 0)
            IconButton(
              icon: Icon(
                _sidebarOpen
                    ? Icons.view_sidebar_rounded
                    : Icons.view_sidebar_outlined,
                size: 20,
                color: context.textM,
              ),
              onPressed: () => setState(() => _sidebarOpen = !_sidebarOpen),
              tooltip: 'Toggle chat sidebar (Ctrl+B)',
            ),
          Text(
            titles[_desktopSection],
            style: AppType.headline.copyWith(color: context.text),
          ),
          const SizedBox(width: 12),
          Obx(() {
            final fname = _modelCtrl.selectedModelFilename.value;
            final info = fname != null ? _modelCtrl.getModelInfo(fname) : null;
            return CapsuleButton(
              label: info?.name ?? (fname ?? 'Select Model'),
              icon: Icons.layers_outlined,
              style: CapsuleStyle.tinted,
              compact: true,
              onPressed: () => setState(() => _desktopSection = 3),
            );
          }),
          if (_desktopSection == 0) ...[
            const SizedBox(width: 8),
            Obx(() {
              final jsonOn = _chatCtrl.jsonMode.value;
              return Tooltip(
                message: 'Enforce structured RFC-8259 JSON replies',
                child: ChoiceChip(
                  label: const Text('JSON Mode'),
                  selected: jsonOn,
                  onSelected: _chatCtrl.toggleJsonMode,
                ),
              );
            }),
          ],
          const Spacer(),
          Obx(
            () => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _llm.isLoadingModel.value
                        ? AppColors.orange
                        : _llm.isLoaded.value
                            ? AppColors.green
                            : AppColors.red,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _llm.isLoadingModel.value
                      ? 'Loading… ${(_llm.loadingProgress.value * 100).toInt()}%'
                      : _llm.isLoaded.value
                          ? '${_llm.activeBackendLabel.value} (${_llm.activeGpuLayers.value} GPU)'
                          : 'Idle',
                  style: AppType.caption.copyWith(color: context.textM),
                ),
                if (_llm.isLoaded.value && !_llm.isLoadingModel.value) ...[
                  const SizedBox(width: 10),
                  CapsuleButton(
                    label: 'Unload',
                    icon: Icons.eject_rounded,
                    style: CapsuleStyle.tinted,
                    color: AppColors.orange,
                    compact: true,
                    onPressed: _modelCtrl.unloadCurrentModel,
                  ),
                ],
                if (_llm.isGenerating.value) ...[
                  const SizedBox(width: 10),
                  TagCapsule(
                    '${_llm.tokensPerSecond.value.toStringAsFixed(1)} t/s',
                    color: context.textM,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Obx(
            () => IconButton(
              icon: Icon(
                _themeCtrl.isDarkMode
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                size: 20,
                color: context.textM,
              ),
              onPressed: _themeCtrl.toggleTheme,
              tooltip: 'Toggle theme',
            ),
          ),
          IconButton(
            icon: Icon(Icons.monitor_heart_rounded, size: 20, color: context.textM),
            onPressed: () => Get.toNamed('/monitor'),
            tooltip: 'Performance Monitor',
          ),
          if (Platform.isWindows && Get.isRegistered<DesktopWindowService>()) ...[
            const SizedBox(width: 4),
            IconButton(
              icon: Icon(Icons.minimize_rounded, size: 17, color: context.textM),
              tooltip: 'Minimize window',
              onPressed: () => Get.find<DesktopWindowService>().minimize(),
            ),
            IconButton(
              icon: Icon(Icons.crop_square_rounded,
                  size: 16, color: context.textM),
              tooltip: 'Maximize / Restore',
              onPressed: () =>
                  Get.find<DesktopWindowService>().toggleMaximize(),
            ),
            IconButton(
              icon: Icon(Icons.close_rounded, size: 18, color: context.textM),
              tooltip: 'Close',
              onPressed: () => Get.find<DesktopWindowService>().close(),
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  // SHARED — Messages, Welcome, Glass Composer
  // ═══════════════════════════════════════════════════════════════
  Widget _buildChatMessages({
    required double topPadding,
    required double bottomPadding,
  }) {
    return Obx(() {
      final chat = _chatCtrl.activeChat;
      if (chat == null || chat.messages.isEmpty) {
        return _buildWelcome(
          topPadding: topPadding,
          bottomPadding: bottomPadding,
        );
      }

      if (_lastRenderedChatId != chat.id) {
        _lastRenderedChatId = chat.id;
        _autoScrollToBottom = true;
        _scrollToBottom(force: true);
      } else if (_chatCtrl.isGenerating.value) {
        _scrollToBottom(jump: true);
      }

      return RepaintBoundary(
        child: Stack(
          children: [
            ListView.builder(
              controller: _scrollController,
              padding: EdgeInsets.only(top: topPadding, bottom: bottomPadding),
              itemCount: chat.messages.length,
              itemBuilder: (context, index) {
                final msg = chat.messages[index];
                final isLastAi =
                    msg.isAssistant && index == chat.messages.length - 1;
                final isStreamingThis = _chatCtrl.isGenerating.value &&
                    _chatCtrl.streamingChatId.value == chat.id &&
                    _chatCtrl.streamingMsgIndex.value == index;
                return ChatBubble(
                  message: msg,
                  showSpeed: isLastAi,
                  isStreaming: isStreamingThis,
                );
              },
            ),
            Positioned(
              right: 16,
              bottom: 12,
              child: ListenableBuilder(
                listenable: _chatCtrl.streamingController,
                builder: (context, _) {
                  final paused =
                      _chatCtrl.streamingController.autoScrollPausedByUser;
                  if (!paused) return const SizedBox.shrink();
                  final unread =
                      _chatCtrl.streamingController.unreadTokensWhilePaused;
                  return CapsuleButton(
                    label: unread > 0
                        ? 'Jump to latest ($unread)'
                        : 'Jump to latest',
                    icon: Icons.arrow_downward_rounded,
                    style: CapsuleStyle.filled,
                    compact: true,
                    onPressed: () {
                      _autoScrollToBottom = true;
                      _chatCtrl.streamingController.resumeAutoScroll();
                      _scrollToBottom(force: true);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildWelcome({
    required double topPadding,
    required double bottomPadding,
  }) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, topPadding + 24, 24, bottomPadding),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const UnDevMark(size: 72, cornerRadius: 20),
              const SizedBox(height: 22),
              Text(
                'Unsensored Dev',
                textAlign: TextAlign.center,
                style: AppType.title1.copyWith(color: context.text),
              ),
              const SizedBox(height: 8),
              Obx(
                () => Text(
                  _llm.isLoaded.value
                      ? 'Private, uncensored intelligence running locally on your device.'
                      : 'Load a local GGUF model to start chatting completely offline.',
                  textAlign: TextAlign.center,
                  style: AppType.subhead.copyWith(color: context.textM),
                ),
              ),
              const SizedBox(height: 26),
              Obx(() {
                if (!_llm.isLoaded.value) {
                  return CapsuleButton(
                    label: _modelCtrl.downloadedModels.isEmpty
                        ? 'Browse Model Library'
                        : 'Choose Downloaded Model',
                    icon: Icons.layers_rounded,
                    onPressed: () {
                      Haptics.select();
                      if (_modelCtrl.downloadedModels.isEmpty) {
                        if (MediaQuery.sizeOf(context).width >= 768) {
                          Get.toNamed('/models');
                        } else {
                          setState(() => _mobileTabIndex = 2);
                        }
                      } else {
                        _showModelPicker(context);
                      }
                    },
                  );
                }

                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: _suggestions.map((s) {
                    return PressScale(
                      onTap: () {
                        Haptics.tick();
                        _msgController.text = s.$2;
                        _msgController.selection = TextSelection.fromPosition(
                          TextPosition(offset: _msgController.text.length),
                        );
                      },
                      child: GlassSurface(
                        shadow: false,
                        blur: 10,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 9,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              s.$1,
                              size: 15,
                              color: context.onGlass.withValues(alpha: 0.8),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              s.$2,
                              style: AppType.footnote.copyWith(
                                color: context.onGlass,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer() {
    return RepaintBoundary(
      child: GlassSurface(
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(26),
      ),
      blur: 16,
      saturation: 1.6,
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    _send,
              },
              child: TextField(
                controller: _msgController,
                maxLines: 5,
                minLines: 1,
                textInputAction: TextInputAction.newline,
                style: AppType.callout.copyWith(
                  color: context.onGlass,
                  height: 1.4,
                ),
                cursorColor: context.primary,
                decoration: InputDecoration(
                  hintText: 'Ask anything… (Ctrl+Enter to send)',
                  hintStyle: AppType.callout.copyWith(
                    color: context.onGlass.withValues(alpha: 0.45),
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 2, bottom: 3),
            child: Obx(() {
              final generating = _chatCtrl.isGenerating.value;
              return PressScale(
                pressedScale: 0.90,
                onTap: () {
                  if (generating) {
                    Haptics.select();
                    _chatCtrl.stopGeneration();
                  } else {
                    _send();
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: SpringCurves.pop,
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: generating ? AppColors.red : context.primary,
                    shape: BoxShape.circle,
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    transitionBuilder: (child, anim) =>
                        ScaleTransition(scale: anim, child: child),
                    child: Icon(
                      generating
                          ? Icons.stop_rounded
                          : Icons.arrow_upward_rounded,
                      key: ValueKey(generating),
                      size: 20,
                      color: generating ? Colors.white : context.onPrimary,
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    ),
    );
  }
}
