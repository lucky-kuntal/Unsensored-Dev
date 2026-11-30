import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../design/design.dart';
import '../services/platform_links.dart';

/// Dedicated Liquid Glass developer credit screen honoring Lucky Kuntal.
class DeveloperScreen extends StatefulWidget {
  const DeveloperScreen({super.key});

  @override
  State<DeveloperScreen> createState() => _DeveloperScreenState();
}

class _DeveloperScreenState extends State<DeveloperScreen> {
  static const _devName = 'Lucky Kuntal';
  static const _handle = 'lucky-kuntal';
  static const _githubUrl = 'https://github.com/lucky-kuntal';
  static const _repoUrl = 'https://github.com/lucky-kuntal/Unsensored-Dev';
  static const _releasesUrl =
      'https://github.com/lucky-kuntal/Unsensored-Dev/releases';
  static const _avatarAsset = 'assets/images/lucky_kuntal_avatar.jpg';

  final _scrollCtrl = ScrollController();
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
  }

  void _onScroll() {
    final s = _scrollCtrl.hasClients && _scrollCtrl.offset > 36;
    if (s != _scrolled) setState(() => _scrolled = s);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _openGitHub() async {
    Haptics.confirm();
    final opened = await PlatformLinks.openUrl(_githubUrl);
    if (!opened && mounted) {
      showGlassToast(
        context,
        'Copied GitHub profile URL',
        icon: Icons.copy_rounded,
      );
    }
  }

  void _copy(String value, String label) {
    Haptics.tick();
    Clipboard.setData(ClipboardData(text: value));
    showGlassToast(context, label, icon: Icons.copy_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final topPad = FrostedTopBar.heightOf(context) + 12;
    final bottomPad = MediaQuery.viewPaddingOf(context).bottom + 36;
    const violetAccent = Color(0xFFA855F7);

    return Scaffold(
      backgroundColor: context.bg,
      extendBody: true,
      body: Stack(
        children: [
          // ── Atmospheric Liquid Glass violet/obsidian backdrop ──
          Positioned.fill(
            child: IgnorePointer(
              child: AmbientMesh(
                colors: const [
                  Color(0xFF7C3AED),
                  Color(0xFF9333EA),
                  Color(0xFF2563EB),
                  Color(0xFFC084FC),
                ],
                trigger: _scrolled,
                intensity: dark ? 0.78 : 0.42,
              ),
            ),
          ),

          Positioned.fill(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: ListView(
                controller: _scrollCtrl,
                padding: EdgeInsets.fromLTRB(16, topPad, 16, bottomPad),
                children: [
                  // ── Hero Liquid Glass Developer Card ──
                  GlassSurface(
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                    blur: 24,
                    saturation: 1.75,
                    rim: true,
                    rimIntensity: 0.85,
                    shadowBlur: 36,
                    shadowColor: dark
                        ? const Color(0x667C3AED)
                        : const Color(0x337C3AED),
                    tint: dark
                        ? const Color(0xAA141418)
                        : const Color(0xCCF7F7FA),
                    padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
                    child: Column(
                      children: [
                        // Multi-layer Liquid Glass portrait ring
                        Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            // Outer neon violet ambient halo
                            Container(
                              width: 144,
                              height: 144,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [
                                    violetAccent.withValues(alpha: 0.42),
                                    const Color(0xFF3B82F6).withValues(alpha: 0.16),
                                    Colors.transparent,
                                  ],
                                  stops: const [0.48, 0.78, 1.0],
                                ),
                              ),
                            ),
                            // Inner refractive glass bezel around avatar
                            GlassSurface(
                              shape: const CircleBorder(),
                              blur: 16,
                              saturation: 1.85,
                              rim: true,
                              rimIntensity: 0.95,
                              shadowBlur: 26,
                              shadowColor: const Color(0x889333EA),
                              tint: dark
                                  ? const Color(0x5524143D)
                                  : const Color(0x66FFFFFF),
                              padding: const EdgeInsets.all(6),
                              child: Container(
                                width: 118,
                                height: 118,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: violetAccent.withValues(alpha: 0.65),
                                    width: 1.5,
                                  ),
                                ),
                                child: ClipOval(
                                  child: Image.asset(
                                    _avatarAsset,
                                    fit: BoxFit.cover,
                                    filterQuality: FilterQuality.high,
                                  ),
                                ),
                              ),
                            ),
                            // UnDevMark emblem badge on avatar rim
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: GlassSurface(
                                shape: RoundedSuperellipseBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                blur: 12,
                                rim: true,
                                rimIntensity: 0.85,
                                shadowBlur: 12,
                                padding: const EdgeInsets.all(3),
                                child: const UnDevMark(
                                  size: 28,
                                  cornerRadius: 8,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        Text(
                          _devName,
                          textAlign: TextAlign.center,
                          style: AppType.largeTitle.copyWith(
                            color: context.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Creator & Principal Architect · Unsensored Dev',
                          textAlign: TextAlign.center,
                          style: AppType.subhead.copyWith(
                            color: context.textM,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 14),

                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: const [
                            TagCapsule(
                              '@$_handle',
                              color: violetAccent,
                              icon: Icons.code_rounded,
                            ),
                            TagCapsule(
                              'Unsensored Dev v1.2.0',
                              color: AppColors.green,
                              icon: Icons.verified_rounded,
                            ),
                            TagCapsule(
                              'Offline-First AI',
                              color: IosPalette.cyan,
                              icon: Icons.bolt_rounded,
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Inner glass quote container
                        GlassSurface(
                          shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          blur: 10,
                          rim: true,
                          rimIntensity: 0.45,
                          shadow: false,
                          tint: dark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.03),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Text(
                            'Engineered with a focus on complete local privacy, '
                            'zero-lag adaptive hardware orchestration, and unfiltered '
                            'on-device LLM & diffusion performance.',
                            textAlign: TextAlign.center,
                            style: AppType.footnote.copyWith(
                              color: context.textM,
                              height: 1.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),

                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: CapsuleButton(
                                label: 'Open GitHub',
                                icon: Icons.open_in_new_rounded,
                                style: CapsuleStyle.filled,
                                color: const Color(0xFF7C3AED),
                                expand: true,
                                onPressed: _openGitHub,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: CapsuleButton(
                                label: 'Copy Link',
                                icon: Icons.copy_rounded,
                                style: CapsuleStyle.glass,
                                expand: true,
                                onPressed: () =>
                                    _copy(_githubUrl, 'Copied $_githubUrl'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ── Profile & GitHub Identity ──
                  InsetGroup(
                    header: 'Developer Identity',
                    margin: const EdgeInsets.only(bottom: 22),
                    dividerIndent: 58,
                    children: [
                      IosRow(
                        leading: const IconTile(
                          Icons.person_rounded,
                          color: violetAccent,
                        ),
                        title: 'Developer',
                        value: _devName,
                        chevron: false,
                        onTap: () => _copy(_devName, 'Copied $_devName'),
                      ),
                      IosRow(
                        leading: const IconTile(
                          Icons.alternate_email_rounded,
                          color: IosPalette.blue,
                        ),
                        title: 'GitHub Username',
                        subtitle: 'Active repository namespace',
                        value: '@$_handle',
                        chevron: false,
                        onTap: () => _copy('@$_handle', 'Copied @$_handle'),
                      ),
                      IosRow(
                        leading: const IconTile(
                          Icons.code_rounded,
                          color: IosPalette.darkCellRaised,
                        ),
                        title: 'GitHub Profile',
                        subtitle: 'github.com/$_handle',
                        onTap: _openGitHub,
                      ),
                      IosRow(
                        leading: const IconTile(
                          Icons.hub_rounded,
                          color: IosPalette.cyan,
                        ),
                        title: 'Unsensored Dev Repository',
                        subtitle: 'github.com/$_handle/Unsensored-Dev',
                        onTap: () => PlatformLinks.openUrl(_repoUrl),
                      ),
                      IosRow(
                        leading: const IconTile(
                          Icons.system_update_alt_rounded,
                          color: AppColors.green,
                        ),
                        title: 'Check Releases & Builds',
                        subtitle: 'Android ARM64 & Windows x64 releases',
                        onTap: () => PlatformLinks.openUrl(_releasesUrl),
                      ),
                      IosRow(
                        leading: const IconTile(
                          Icons.verified_user_rounded,
                          color: violetAccent,
                        ),
                        title: 'License & Notice',
                        subtitle: 'PolyForm Noncommercial 1.0.0 · Source-available',
                        chevron: false,
                        onTap: () => _copy(
                          'PolyForm-Noncommercial-1.0.0 ($_repoUrl)',
                          'Copied license reference',
                        ),
                      ),
                    ],
                  ),

                  // ── Architecture & Tech Credits ──
                  InsetGroup(
                    header: 'Built Into Unsensored Dev',
                    footer:
                        'All inference executes 100% locally inside your device storage & memory with zero telemetry.',
                    margin: const EdgeInsets.only(bottom: 12),
                    dividerIndent: 58,
                    children: const [
                      IosRow(
                        leading: IconTile(
                          Icons.memory_rounded,
                          color: AppColors.green,
                        ),
                        title: 'Adaptive Device Intelligence',
                        subtitle:
                            'Native Kotlin & C++17 NDK telemetry, dynamic RAM budgeting, and thermal protection',
                        chevron: false,
                      ),
                      IosRow(
                        leading: IconTile(
                          Icons.chat_bubble_rounded,
                          color: IosPalette.cyan,
                        ),
                        title: 'Universal GGUF LLM Engine',
                        subtitle:
                            'Powered by llamadart & llama.cpp with quantized KV cache and decoupled token streaming',
                        chevron: false,
                      ),
                      IosRow(
                        leading: IconTile(
                          Icons.auto_awesome_rounded,
                          color: violetAccent,
                        ),
                        title: 'Offline Diffusion Studio',
                        subtitle:
                            'Powered by stable-diffusion.cpp for offline text-to-image synthesis and tiled VAE decoding',
                        chevron: false,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // ── Frosted Navigation Top Bar ──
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
              title: 'Developer',
              showTitle: _scrolled,
              actions: [
                GlassIconButton(
                  icon: Icons.open_in_new_rounded,
                  iconSize: 18,
                  tooltip: 'Open GitHub',
                  onPressed: _openGitHub,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
