import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'chat_storage_service.dart';
import 'log_service.dart';

/// Persists an atomic active-inference journal before native loads/generates
/// execute so an unexpected crash, LMKD kill, or ANR resets hazardous GPU/context
/// settings safely on the next launch.
class InferenceRecoveryService extends GetxService {
  static const _journalName = 'active_inference_journal.json';

  final recoveredFromUncleanExit = false.obs;
  final lastRecoverySummary = ''.obs;

  String? _journalPath;

  Future<InferenceRecoveryService> init({String? overrideDir}) async {
    try {
      final base = overrideDir ?? (await getApplicationDocumentsDirectory()).path;
      _journalPath = p.join(base, _journalName);
      await _inspectPriorJournal();
    } catch (_) {}
    return this;
  }

  Future<void> _inspectPriorJournal() async {
    final path = _journalPath;
    if (path == null) return;
    final file = File(path);
    if (!await file.exists()) return;

    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final active = decoded['active'] == true;
      if (!active) return;

      final modelId = decoded['modelId'] as String? ?? 'unknown';
      final phase = decoded['phase'] as String? ?? 'inference';
      final backend = decoded['backend'] as String? ?? 'unknown';

      // Revert aggressive GPU / oversized context back to safe CPU defaults.
      try {
        final storage = Get.find<ChatStorageService>();
        if (backend == 'vulkan' || backend == 'opencl') {
          storage.backendType = 'cpu';
          storage.gpuLayers = 0;
        }
        if (storage.contextSize > 2048) {
          storage.contextSize = 2048;
        }
      } catch (_) {}

      recoveredFromUncleanExit.value = true;
      lastRecoverySummary.value =
          'Recovered from interrupted $phase on "$modelId" ($backend). '
          'Switched runtime back to safe CPU mode to prevent repeated hangs.';

      try {
        Get.find<LogService>().warn(
          lastRecoverySummary.value,
          source: 'Recovery',
        );
      } catch (_) {}

      await clearActive();
    } catch (_) {
      await clearActive();
    }
  }

  Future<void> markActive({
    required String phase,
    required String modelId,
    required String backend,
  }) async {
    final path = _journalPath;
    if (path == null) return;
    try {
      await File(path).writeAsString(
        jsonEncode({
          'active': true,
          'phase': phase,
          'modelId': modelId,
          'backend': backend,
          'startedAt': DateTime.now().toIso8601String(),
        }),
        flush: true,
      );
    } catch (_) {}
  }

  Future<void> clearActive() async {
    final path = _journalPath;
    if (path == null) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }
}
