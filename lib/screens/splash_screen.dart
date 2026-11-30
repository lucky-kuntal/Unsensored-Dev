import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:get/get.dart';

import '../design/design.dart';
import '../features/studio/lora_manager_service.dart';
import '../features/training/training_service.dart';
import '../platform/desktop_window_service.dart';
import '../routes/app_routes.dart';
import '../services/adaptive_performance_controller.dart';
import '../services/background_optimizer_service.dart';
import '../services/benchmark_engine.dart';
import '../services/chat_storage_service.dart';
import '../services/content_safety_service.dart';
import '../services/device_capability_service.dart';
import '../services/image_generation_service.dart';
import '../services/inference_recovery_service.dart';
import '../services/llm_service.dart';
import '../services/local_api_server_service.dart';
import '../services/log_service.dart';
import '../services/model_compatibility_service.dart';
import '../services/model_manager.dart';
import '../services/runtime_backend_registry.dart';
import '../services/wakelock_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _status = 'Initializing…';

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    try {
      final log = Get.find<LogService>()..init();

      setState(() => _status = 'Setting up storage & recovery…');
      log.info('Initializing storage...', source: 'Splash');
      await Get.find<ChatStorageService>().init();
      await Get.find<DesktopWindowService>().init();
      await Get.find<InferenceRecoveryService>().init();
      await Get.find<ContentSafetyService>().init();

      setState(() => _status = 'Probing hardware & thermals…');
      log.info('Detecting device capabilities...', source: 'Splash');
      await Get.find<DeviceCapabilityService>().init();
      await Get.find<AdaptivePerformanceController>().init();
      await Get.find<RuntimeBackendRegistry>().init();

      setState(() => _status = 'Loading model registry…');
      log.info('Loading Smart Model Registry...', source: 'Splash');
      await Get.find<ModelCompatibilityService>().init();
      await Get.find<ModelManager>().init();

      setState(() => _status = 'Preparing LLM & image engines…');
      log.info('Initializing AI engines...', source: 'Splash');
      await Get.find<LlmService>().init();
      await Get.find<ImageGenerationService>().init();
      await Get.find<LoraManagerService>().init();
      await Get.find<TrainingService>().init();
      await Get.find<BenchmarkEngine>().init();

      setState(() => _status = 'Preparing local API gateway…');
      log.info('Preparing local API...', source: 'Splash');
      await Get.find<LocalApiServerService>().init();

      setState(() => _status = 'Setting up background services…');
      log.info('Setting up background services...', source: 'Splash');
      await Get.find<WakelockService>().init();

      setState(() => _status = 'Ready');
      log.info('All services initialized cleanly', source: 'Splash');
      await Future.delayed(const Duration(milliseconds: 340));

      if (mounted) {
        await BackgroundOptimizerService.checkAndPrompt(context);
      }

      Get.offAllNamed(AppRoutes.home);
    } catch (e) {
      setState(() => _status = 'Error: $e');
      try {
        Get.find<LogService>().error('Init failed: $e', source: 'Splash');
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = GlassController.motionReduced(context);

    Widget mark = UnDevMark(size: 92, cornerRadius: 24);
    if (!reduced) {
      mark = mark
          .animate()
          .fadeIn(duration: 420.ms)
          .scale(
            begin: const Offset(0.75, 0.75),
            end: const Offset(1, 1),
            duration: 560.ms,
            curve: SpringCurves.pop,
          );
    }

    return Scaffold(
      backgroundColor: context.bg,
      body: Stack(
        children: [
          const Positioned.fill(
            child: AmbientMesh(intensity: 0.9),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  mark,
                  const SizedBox(height: 26),
                  Text(
                    'Unsensored Dev',
                    textAlign: TextAlign.center,
                    style: AppType.title1.copyWith(color: context.text),
                  ).animate(target: reduced ? 1 : null).fadeIn(
                        delay: 140.ms,
                        duration: 420.ms,
                      ),
                  const SizedBox(height: 8),
                  Text(
                    'Uncensored Local AI · Native On-Device Engine',
                    textAlign: TextAlign.center,
                    style: AppType.subhead.copyWith(color: context.textM),
                  ).animate(target: reduced ? 1 : null).fadeIn(
                        delay: 260.ms,
                        duration: 420.ms,
                      ),
                  const SizedBox(height: 40),
                  GlassSurface(
                    shadow: false,
                    blur: 10,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(context.onGlass),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _status,
                          style: AppType.caption.copyWith(
                            color: context.onGlass,
                          ),
                        ),
                      ],
                    ),
                  ).animate(target: reduced ? 1 : null).fadeIn(delay: 360.ms),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.viewPaddingOf(context).bottom + 24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Built by Lucky Kuntal',
                  style: AppType.footnote.copyWith(
                    color: context.textM,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'github.com/lucky-kuntal',
                  style: AppType.caption2.copyWith(color: context.textD),
                ),
              ],
            ).animate(target: reduced ? 1 : null).fadeIn(delay: 420.ms),
          ),
        ],
      ),
    );
  }
}
