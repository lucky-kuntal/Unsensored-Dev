import 'package:get/get.dart';

import '../models/device_profile.dart';
import 'device_capability_service.dart';

enum ThermalAction {
  nominal,
  stepDownThreads,
  cooldownPause,
  rejectWorkload,
}

class ThermalPolicyDecision {
  final ThermalAction action;
  final int maxThreads;
  final int maxImageSteps;
  final int maxImageDimension;
  final int cooldownMsBetweenRuns;
  final String message;

  const ThermalPolicyDecision({
    required this.action,
    required this.maxThreads,
    required this.maxImageSteps,
    required this.maxImageDimension,
    required this.cooldownMsBetweenRuns,
    required this.message,
  });

  bool get shouldBlockNewHeavyWork => action == ThermalAction.rejectWorkload;
}

class ThermalGuard extends GetxService {
  final DeviceCapabilityService _device = Get.find<DeviceCapabilityService>();

  ThermalPolicyDecision evaluate({
    PerformanceMode mode = PerformanceMode.auto,
  }) {
    final s = _device.snapshot.value;
    final p = _device.capabilityProfile.value;
    if (s == null || p == null) {
      return const ThermalPolicyDecision(
        action: ThermalAction.nominal,
        maxThreads: 4,
        maxImageSteps: 8,
        maxImageDimension: 512,
        cooldownMsBetweenRuns: 0,
        message: 'Thermal telemetry initializing.',
      );
    }

    if (s.thermalLevel == ThermalLevel.emergency ||
        s.thermalLevel == ThermalLevel.shutdown) {
      return const ThermalPolicyDecision(
        action: ThermalAction.rejectWorkload,
        maxThreads: 1,
        maxImageSteps: 1,
        maxImageDimension: 256,
        cooldownMsBetweenRuns: 5000,
        message:
            'Device reached emergency thermal limit. Allow the phone to cool before starting heavy AI inference.',
      );
    }

    if (s.thermalLevel == ThermalLevel.critical) {
      return const ThermalPolicyDecision(
        action: ThermalAction.cooldownPause,
        maxThreads: 2,
        maxImageSteps: 4,
        maxImageDimension: 384,
        cooldownMsBetweenRuns: 2500,
        message:
            'Critical thermal state — reducing threads and capping resolution to prevent throttling lockups.',
      );
    }

    if (s.thermalLevel == ThermalLevel.severe || s.isPowerSaveMode) {
      return ThermalPolicyDecision(
        action: ThermalAction.stepDownThreads,
        maxThreads: (p.recommendedDecodeThreads).clamp(2, 3),
        maxImageSteps: 6,
        maxImageDimension: 384,
        cooldownMsBetweenRuns: 800,
        message: s.isPowerSaveMode
            ? 'Battery Saver active — throttling background compute cleanly.'
            : 'Severe thermal state — stepping down thread concurrency.',
      );
    }

    if (mode == PerformanceMode.eco) {
      return const ThermalPolicyDecision(
        action: ThermalAction.stepDownThreads,
        maxThreads: 2,
        maxImageSteps: 6,
        maxImageDimension: 384,
        cooldownMsBetweenRuns: 300,
        message: 'Eco mode active — conserving battery & temperature.',
      );
    }

    return ThermalPolicyDecision(
      action: ThermalAction.nominal,
      maxThreads: p.recommendedDecodeThreads,
      maxImageSteps: 30,
      maxImageDimension: p.maxSafeImageDimension,
      cooldownMsBetweenRuns: 0,
      message: 'Thermal headroom nominal.',
    );
  }
}
