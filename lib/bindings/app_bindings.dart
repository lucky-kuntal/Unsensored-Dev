import 'package:get/get.dart';

import '../controllers/chat_controller.dart';
import '../controllers/model_controller.dart';
import '../controllers/theme_controller.dart';
import '../features/studio/lora_manager_service.dart';
import '../features/training/training_service.dart';
import '../platform/desktop_window_service.dart';
import '../services/adaptive_performance_controller.dart';
import '../services/benchmark_engine.dart';
import '../services/chat_storage_service.dart';
import '../services/content_safety_service.dart';
import '../services/device_capability_service.dart';
import '../services/image_generation_service.dart';
import '../services/inference_recovery_service.dart';
import '../services/inference_scheduler.dart';
import '../services/llm_service.dart';
import '../services/local_api_server_service.dart';
import '../services/log_service.dart';
import '../services/memory_budget_manager.dart';
import '../services/model_compatibility_service.dart';
import '../services/model_manager.dart';
import '../services/prompt_assistant_service.dart';
import '../services/runtime_backend_registry.dart';
import '../services/thermal_guard.dart';
import '../services/wakelock_service.dart';

/// Initial bindings — registers all orchestrator services & controllers.
class AppBindings extends Bindings {
  @override
  void dependencies() {
    // ── Core Telemetry & Storage ─────────────────────────────────
    Get.lazyPut(() => LogService(), fenix: true);
    Get.lazyPut(() => ChatStorageService(), fenix: true);
    Get.lazyPut(() => DeviceCapabilityService(), fenix: true);
    Get.lazyPut(() => MemoryBudgetManager(), fenix: true);
    Get.lazyPut(() => ThermalGuard(), fenix: true);
    Get.lazyPut(() => AdaptivePerformanceController(), fenix: true);
    Get.lazyPut(() => InferenceRecoveryService(), fenix: true);
    Get.lazyPut(() => ContentSafetyService(), fenix: true);
    Get.lazyPut(() => InferenceScheduler(), fenix: true);

    // ── Model Registry, Runtimes & Engines ───────────────────────
    Get.lazyPut(() => RuntimeBackendRegistry(), fenix: true);
    Get.lazyPut(() => ModelCompatibilityService(), fenix: true);
    Get.lazyPut(() => ModelManager(), fenix: true);
    Get.lazyPut(() => LlmService(), fenix: true);
    Get.lazyPut(() => ImageGenerationService(), fenix: true);
    Get.lazyPut(() => LoraManagerService(), fenix: true);
    Get.lazyPut(() => TrainingService(), fenix: true);
    Get.lazyPut(() => PromptAssistantService(), fenix: true);
    Get.lazyPut(() => BenchmarkEngine(), fenix: true);
    Get.lazyPut(() => LocalApiServerService(), fenix: true);
    Get.lazyPut(() => WakelockService(), fenix: true);
    Get.lazyPut(() => DesktopWindowService(), fenix: true);

    // ── Controllers ──────────────────────────────────────────────
    Get.put(ThemeController());
    Get.lazyPut(() => ChatController(), fenix: true);
    Get.lazyPut(() => ModelController(), fenix: true);
  }
}
