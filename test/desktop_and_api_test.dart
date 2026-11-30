import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:portable_ai_flutter/controllers/chat_controller.dart';
import 'package:portable_ai_flutter/controllers/model_controller.dart';
import 'package:portable_ai_flutter/controllers/theme_controller.dart';
import 'package:portable_ai_flutter/design/design.dart';
import 'package:portable_ai_flutter/features/gallery/gallery_screen.dart';
import 'package:portable_ai_flutter/features/studio/lora_manager_service.dart';
import 'package:portable_ai_flutter/features/training/training_screen.dart';
import 'package:portable_ai_flutter/features/training/training_service.dart';
import 'package:portable_ai_flutter/models/chat_model.dart';
import 'package:portable_ai_flutter/models/message_model.dart';
import 'package:portable_ai_flutter/platform/desktop_window_service.dart';
import 'package:portable_ai_flutter/screens/api_endpoints_screen.dart';
import 'package:portable_ai_flutter/screens/home_screen.dart';
import 'package:portable_ai_flutter/services/adaptive_performance_controller.dart';
import 'package:portable_ai_flutter/services/benchmark_engine.dart';
import 'package:portable_ai_flutter/services/chat_storage_service.dart';
import 'package:portable_ai_flutter/services/content_safety_service.dart';
import 'package:portable_ai_flutter/services/device_capability_service.dart';
import 'package:portable_ai_flutter/services/image_generation_service.dart';
import 'package:portable_ai_flutter/services/inference_recovery_service.dart';
import 'package:portable_ai_flutter/services/inference_scheduler.dart';
import 'package:portable_ai_flutter/services/llm_service.dart';
import 'package:portable_ai_flutter/services/local_api_server_service.dart';
import 'package:portable_ai_flutter/services/log_service.dart';
import 'package:portable_ai_flutter/services/memory_budget_manager.dart';
import 'package:portable_ai_flutter/services/model_compatibility_service.dart';
import 'package:portable_ai_flutter/services/model_manager.dart';
import 'package:portable_ai_flutter/services/prompt_assistant_service.dart';
import 'package:portable_ai_flutter/services/runtime_backend_registry.dart';
import 'package:portable_ai_flutter/services/thermal_guard.dart';

Future<int> _pickUnusedPort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<Directory> _registerFullStack() async {
  final tempDir = await Directory.systemTemp.createTemp('undev_desktop_test_');
  Hive.init(tempDir.path);
  if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(ChatModelAdapter());
  if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(MessageRoleAdapter());
  if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(MessageModelAdapter());
  await Hive.openBox<ChatModel>('chats');
  await Hive.openBox('settings');
  await Hive.openBox('models_meta');

  Get.put(LogService());
  await Get.put(ChatStorageService()).init();
  Get.put(ContentSafetyService());
  Get.put(InferenceScheduler());
  await Get.put(InferenceRecoveryService())
      .init(overrideDir: p.join(tempDir.path, 'recovery'));
  final dev = Get.put(DeviceCapabilityService());
  await dev.init();
  Get.put(ThermalGuard());
  Get.put(MemoryBudgetManager());
  Get.put(AdaptivePerformanceController());
  Get.put(RuntimeBackendRegistry());
  Get.put(ModelCompatibilityService());
  await Get.put(ModelManager()).init(overrideModelsDir: p.join(tempDir.path, 'models'));
  Get.put(LlmService());
  Get.put(ImageGenerationService());
  await Get.put(LoraManagerService()).init();
  Get.put(PromptAssistantService());
  await Get.put(TrainingService()).init();
  Get.put(DesktopWindowService());
  await Get.put(BenchmarkEngine()).init();
  Get.put(LocalApiServerService());
  Get.put(ThemeController());
  Get.put(GlassController());
  Get.put(ModelController());
  Get.put(ChatController());
  return tempDir;
}

Future<void> _tearDownFullStack(Directory tempDir) async {
  if (Get.isRegistered<LocalApiServerService>()) {
    await Get.find<LocalApiServerService>().stop(persist: false);
  }
  Get.reset();
  await Hive.close();
  if (tempDir.existsSync()) {
    tempDir.deleteSync(recursive: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  HttpOverrides? prevHttpOverrides;

  setUp(() {
    prevHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });

  tearDown(() {
    HttpOverrides.global = prevHttpOverrides;
  });

  test('BenchmarkEngine sanitizes personal paths in diagnostic JSON & file export', () async {
    final tempDir = await _registerFullStack();
    try {
      final logSvc = Get.find<LogService>();
      logSvc.info(r'Loaded from C:\Users\lucky_private_name\Models\qwen.gguf');
      logSvc.warn('Trace at /home/secretuser/weights and /data/user/0/app.secret/files');

      final bench = Get.find<BenchmarkEngine>();
      final jsonStr = bench.exportReportJson();
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;

      expect(decoded['app'], 'Unsensored Dev');
      expect(decoded['license'], 'PolyForm-Noncommercial-1.0.0');
      expect(jsonStr, isNot(contains('lucky_private_name')));
      expect(jsonStr, isNot(contains('secretuser')));
      expect(jsonStr, contains('<redacted>'));

      final outFile = await bench.writeSanitizedReportFile(tempDir);
      expect(outFile.existsSync(), isTrue);
      final fileStr = outFile.readAsStringSync();
      final fileDecoded = jsonDecode(fileStr) as Map<String, dynamic>;
      expect(fileDecoded['app'], 'Unsensored Dev');
      expect(fileDecoded['license'], 'PolyForm-Noncommercial-1.0.0');
      expect(fileStr, isNot(contains('lucky_private_name')));
      expect(fileStr, isNot(contains('secretuser')));
      expect(fileStr, contains('<redacted>'));
    } finally {
      await _tearDownFullStack(tempDir);
    }
  });

  test('LocalApiServerService serves /health, /v1/loras and enforces /v1/images/edits consent', () async {
    final tempDir = await _registerFullStack();
    try {
      final api = Get.find<LocalApiServerService>();
      final port = await _pickUnusedPort();
      await api.start(requestedPort: port);
      expect(api.isRunning.value, isTrue);

      final client = HttpClient();
      try {
        // 1. /health
        final healthReq = await client.get(InternetAddress.loopbackIPv4.address, port, '/health');
        final healthResp = await healthReq.close();
        expect(healthResp.statusCode, HttpStatus.ok);
        final healthBody = jsonDecode(await utf8.decodeStream(healthResp)) as Map<String, dynamic>;
        expect(healthBody['status'], 'ok');

        // 2. /v1/loras
        final loraReq = await client.get(InternetAddress.loopbackIPv4.address, port, '/v1/loras');
        final loraResp = await loraReq.close();
        expect(loraResp.statusCode, HttpStatus.ok);
        final loraBody = jsonDecode(await utf8.decodeStream(loraResp)) as Map<String, dynamic>;
        expect(loraBody['object'], 'list');
        expect(loraBody['data'], isA<List<dynamic>>());

        // 3a. /v1/images/edits rejects missing image_b64 with 400
        final missingImgReq = await client.post(
          InternetAddress.loopbackIPv4.address,
          port,
          '/v1/images/edits',
        );
        missingImgReq.headers.contentType = ContentType.json;
        missingImgReq.write(jsonEncode({'prompt': 'make cyberpunk'}));
        final missingImgResp = await missingImgReq.close();
        expect(missingImgResp.statusCode, HttpStatus.badRequest);
        final missingImgBody = await utf8.decodeStream(missingImgResp);
        expect(missingImgBody, contains('image_b64'));

        // 3b. /v1/images/edits rejects missing consent_attested with 400
        final noConsentReq = await client.post(
          InternetAddress.loopbackIPv4.address,
          port,
          '/v1/images/edits',
        );
        noConsentReq.headers.contentType = ContentType.json;
        noConsentReq.write(
          jsonEncode({
            'prompt': 'make cyberpunk',
            'image_b64': base64Encode(const [1, 2, 3, 4]),
          }),
        );
        final noConsentResp = await noConsentReq.close();
        expect(noConsentResp.statusCode, HttpStatus.badRequest);
        final noConsentBody = await utf8.decodeStream(noConsentResp);
        expect(noConsentBody, contains('consent_attested'));
      } finally {
        client.close(force: true);
      }
    } finally {
      await _tearDownFullStack(tempDir);
    }
  });

  testWidgets('Desktop 7-section workspace renders at 1360x860 and switches sections cleanly', (
    tester,
  ) async {
    final tempDir = (await tester.runAsync(_registerFullStack))!;
    await tester.runAsync(
      () => Get.find<TrainingService>().runPreflightCheck(),
    );
    addTearDown(() async {
      await tester.runAsync(() => _tearDownFullStack(tempDir));
    });

    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(
        home: HomeScreen(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Top bar & composer checks on desktop Chat section
    expect(find.text('Local Chat'), findsOneWidget);
    expect(find.text('JSON Mode'), findsOneWidget);

    // Switch sections via keyboard Ctrl+3 (Training), Ctrl+5 (Gallery), Ctrl+6 (API)
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(TrainingScreen), findsOneWidget);
    expect(find.text('Training Studio'), findsWidgets);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(GalleryScreen), findsOneWidget);
    expect(find.text('Asset Gallery'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(ApiEndpointsScreen), findsOneWidget);
    expect(find.text('/v1/images/edits'), findsOneWidget);
    expect(find.text('/v1/loras'), findsOneWidget);
  });
}
