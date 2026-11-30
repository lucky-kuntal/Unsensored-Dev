import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:portable_ai_flutter/controllers/model_controller.dart';
import 'package:portable_ai_flutter/controllers/theme_controller.dart';
import 'package:portable_ai_flutter/design/design.dart';
import 'package:portable_ai_flutter/models/ai_model_info.dart';
import 'package:portable_ai_flutter/models/chat_model.dart';
import 'package:portable_ai_flutter/models/device_profile.dart';
import 'package:portable_ai_flutter/models/message_model.dart';
import 'package:portable_ai_flutter/screens/developer_screen.dart';
import 'package:portable_ai_flutter/screens/image_studio_screen.dart';
import 'package:portable_ai_flutter/screens/model_library_screen.dart';
import 'package:portable_ai_flutter/screens/performance_monitor_screen.dart';
import 'package:portable_ai_flutter/services/adaptive_performance_controller.dart';
import 'package:portable_ai_flutter/services/benchmark_engine.dart';
import 'package:portable_ai_flutter/services/chat_storage_service.dart';
import 'package:portable_ai_flutter/services/content_safety_service.dart';
import 'package:portable_ai_flutter/services/device_capability_service.dart';
import 'package:portable_ai_flutter/services/image_generation_service.dart';
import 'package:portable_ai_flutter/services/inference_recovery_service.dart';
import 'package:portable_ai_flutter/services/inference_scheduler.dart';
import 'package:portable_ai_flutter/services/llm_service.dart';
import 'package:portable_ai_flutter/services/log_service.dart';
import 'package:portable_ai_flutter/services/memory_budget_manager.dart';
import 'package:portable_ai_flutter/services/model_compatibility_service.dart';
import 'package:portable_ai_flutter/services/model_manager.dart';
import 'package:portable_ai_flutter/services/runtime_backend_registry.dart';
import 'package:portable_ai_flutter/services/thermal_guard.dart';

DeviceSnapshot _edgeSnapshot() => DeviceSnapshot(
      nativeBridgeActive: true,
      manufacturer: 'motorola',
      brand: 'motorola',
      model: 'Motorola Edge 60 Fusion',
      hardware: 'mt6878',
      board: 'cygnus',
      socModel: 'Dimensity 7400',
      socManufacturer: 'Mediatek',
      androidRelease: '17',
      sdkInt: 36,
      supportedAbis: const ['arm64-v8a'],
      pageSizeBytes: 16384,
      physicalRamBytes: 12 * 1024 * 1024 * 1024,
      availableRamBytes: 7 * 1024 * 1024 * 1024,
      lowMemoryThresholdBytes: 450 * 1024 * 1024,
      isLowMemory: false,
      isLowRamDevice: false,
      memoryClassMb: 384,
      largeMemoryClassMb: 768,
      cpuCoreCount: 8,
      cpuCoreMaxFreqKhz: const [2000000, 2600000],
      cpuFeatures: const {'asimd', 'asimddp', 'fphp', 'i8mm'},
      gpuVendor: 'ARM',
      gpuRenderer: 'Mali-G615 MC2',
      gpuVersion: 'OpenGL ES 3.2',
      hasVulkan: true,
      hasOpenClLibrary: false,
      thermalLevel: ThermalLevel.none,
      batteryLevel: 90,
      isCharging: false,
      isPowerSaveMode: false,
      internalFreeBytes: 120 * 1024 * 1024 * 1024,
      internalTotalBytes: 256 * 1024 * 1024 * 1024,
      capturedAt: DateTime(2026, 11, 30),
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('undev-ui-test-');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(ChatModelAdapter());
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(MessageRoleAdapter());
    }
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(MessageModelAdapter());
    }
    await Hive.openBox<ChatModel>('chats');
    await Hive.openBox('settings');
    await Hive.openBox('models_meta');

    Get.put(LogService());
    final storage = await Get.put(ChatStorageService()).init();
    final device = Get.put(DeviceCapabilityService());
    device.setTestSnapshotProvider(_edgeSnapshot);
    await device.refreshFull();
    Get.put(MemoryBudgetManager());
    Get.put(ThermalGuard());
    Get.put(AdaptivePerformanceController());
    await Get.put(InferenceRecoveryService()).init(overrideDir: tempDir.path);
    await Get.put(ContentSafetyService()).init();
    Get.put(InferenceScheduler());
    Get.put(RuntimeBackendRegistry()).refreshLlmBackends();
    await Get.put(ModelCompatibilityService()).init();

    final mm = Get.put(ModelManager());
    await mm.init(overrideModelsDir: tempDir.path);
    if (mm.catalog.isEmpty) {
      final raw = File('assets/models_catalog.json').readAsStringSync();
      mm.catalog.assignAll(
        (jsonDecode(raw) as List)
            .map((e) => AiModelInfo.fromJson(e as Map<String, dynamic>)),
      );
    }

    Get.put(LlmService());
    Get.put(ImageGenerationService());
    Get.put(BenchmarkEngine());
    Get.put(ThemeController());
    Get.put(GlassController());
    Get.put(ModelController());
    // Ensure clean storage variable doesn't trigger unused analyzer noise
    expect(storage, isNotNull);
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget wrap(Widget child) => GetMaterialApp(
        theme: ThemeData.dark(),
        home: child,
      );

  testWidgets('PerformanceMonitorScreen renders live device telemetry without errors', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const PerformanceMonitorScreen()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Motorola Edge 60 Fusion'), findsOneWidget);
    expect(find.textContaining('Mali-G615 MC2'), findsWidgets);
    expect(find.text('Run Native C++ Vulkan Probe'), findsOneWidget);
  });

  testWidgets('ImageStudioScreen renders controls, aspect presets, and empty gallery cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const ImageStudioScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Studio'), findsWidgets);
    expect(find.text('Txt2Img Ready'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('1:1'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('1:1'), findsOneWidget);
    expect(find.text('16:9'), findsOneWidget);
  });

  testWidgets('ModelLibraryScreen filters between LLM and Image models and shows compat badges', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const ModelLibraryScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Models'), findsWidgets);
    expect(find.text('LLM'), findsOneWidget);
    expect(find.text('Image'), findsOneWidget);

    await tester.tap(find.text('Image'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SDXS'), findsWidgets);
  });

  testWidgets('DeveloperScreen renders Lucky Kuntal avatar, Liquid Glass card, and updated GitHub profile', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const DeveloperScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Lucky Kuntal'), findsWidgets);
    expect(find.text('@lucky-kuntal'), findsWidgets);
    expect(find.text('github.com/lucky-kuntal'), findsOneWidget);
    expect(find.text('Open GitHub'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });
}
