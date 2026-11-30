import 'dart:async';

import 'package:get/get.dart';

import '../models/ai_job.dart';
import 'log_service.dart';

/// Central single-flight scheduler & job lifecycle coordinator preventing
/// simultaneous heavyweight LLM + diffusion executions from exhausting RAM.
class InferenceScheduler extends GetxService {
  final currentJob = AiJobSnapshot.idle().obs;
  final jobHistory = <AiJobSnapshot>[].obs;

  Future<void>? _activeReleaseCallback;
  String? _activeOwnerId;

  bool get isBusy => currentJob.value.isActive;
  AiJobState get state => currentJob.value.state;

  Future<void> _serialChain = Future<void>.value();

  /// Acquires the execution lock cleanly. Throws [StateError] if a job is
  /// currently active and cannot be preempted automatically.
  String beginJob({
    required AiWorkloadType type,
    required String modelId,
    String statusMessage = 'Preparing...',
  }) {
    if (isBusy) {
      throw StateError(
        'Another AI task (${currentJob.value.type.name}) is currently running. '
        'Wait for it to finish or cancel it first.',
      );
    }

    final id = 'job-${DateTime.now().microsecondsSinceEpoch}';
    _activeOwnerId = id;
    currentJob.value = AiJobSnapshot(
      id: id,
      type: type,
      state: AiJobState.preparing,
      modelId: modelId,
      statusMessage: statusMessage,
      progress: 0.0,
      startedAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    return id;
  }

  void updateJob(
    String id, {
    AiJobState? state,
    String? statusMessage,
    double? progress,
    String? errorMessage,
  }) {
    if (_activeOwnerId != id) return;
    final next = currentJob.value.copyWith(
      state: state,
      statusMessage: statusMessage,
      progress: progress,
      errorMessage: errorMessage,
      updatedAt: DateTime.now(),
    );
    currentJob.value = next;

    if (next.state == AiJobState.completed ||
        next.state == AiJobState.cancelled ||
        next.state == AiJobState.failed) {
      _recordHistory(next);
      _activeOwnerId = null;
    }
  }

  /// Registers a cleanup hook so callers switching between LLM and Image
  /// generation can cleanly unload an idle engine under tight memory constraints.
  Future<T> runSerialized<T>(Future<T> Function() task) {
    final completer = Completer<T>();
    _serialChain = _serialChain.catchError((_) {}).then((_) async {
      try {
        final result = await task();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> ensureExclusiveMemorySlot({
    required Future<void> Function() releaseOtherEngine,
    required String reason,
  }) async {
    if (_activeReleaseCallback != null) {
      await _activeReleaseCallback;
    }
    try {
      Get.find<LogService>().info(reason, source: 'Scheduler');
    } catch (_) {}
    final future = releaseOtherEngine();
    _activeReleaseCallback = future;
    try {
      await future;
    } finally {
      _activeReleaseCallback = null;
    }
  }

  void resetToIdle() {
    _activeOwnerId = null;
    currentJob.value = AiJobSnapshot.idle();
  }

  void _recordHistory(AiJobSnapshot entry) {
    jobHistory.insert(0, entry);
    if (jobHistory.length > 30) {
      jobHistory.removeRange(30, jobHistory.length);
    }
  }
}
