import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../models/device_profile.dart';
import '../platform/windows_native_bridge.dart';
import 'log_service.dart';

/// Reads hardware & OS telemetry natively on Android and computes a live,
/// resource-aware [DeviceCapabilityProfile].
class DeviceCapabilityService extends GetxService {
  static const _methodChannel =
      MethodChannel('com.portableai.unsensored_dev/device');
  static const _eventChannel =
      EventChannel('com.portableai.unsensored_dev/device_events');

  final snapshot = Rxn<DeviceSnapshot>();
  final capabilityProfile = Rxn<DeviceCapabilityProfile>();
  final memoryPressure = MemoryPressureLevel.normal.obs;

  StreamSubscription? _eventsSub;
  Timer? _pollTimer;

  DeviceSnapshot? Function()? _snapshotOverride;

  void setTestSnapshotProvider(DeviceSnapshot? Function()? provider) {
    _snapshotOverride = provider;
  }

  Future<DeviceCapabilityService> init() async {
    await refreshFull();
    if (Platform.isAndroid) {
      _subscribeDeviceEvents();
      _pollTimer = Timer.periodic(
        const Duration(seconds: 4),
        (_) => unawaited(refreshLive()),
      );
    }
    return this;
  }

  void _subscribeDeviceEvents() {
    _eventsSub?.cancel();
    _eventsSub = _eventChannel.receiveBroadcastStream().listen(
      (dynamic raw) {
        if (raw is! Map) return;
        final type = raw['type'] as String?;
        if (type == 'thermal') {
          final status = (raw['status'] as num?)?.toInt() ?? -1;
          final current = snapshot.value;
          if (current != null) {
            final next = current.copyWith(
              thermalLevel: _parseThermalStatus(status),
              capturedAt: DateTime.now(),
            );
            _updateState(next);
          }
        } else if (type == 'trimMemory') {
          final sev = (raw['severity'] as String? ?? '').toLowerCase();
          memoryPressure.value = switch (sev) {
            'critical' => MemoryPressureLevel.critical,
            'low' => MemoryPressureLevel.low,
            'background' => MemoryPressureLevel.background,
            _ => MemoryPressureLevel.moderate,
          };
          unawaited(refreshLive());
        } else if (type == 'powerSave') {
          final enabled = raw['enabled'] == true;
          final current = snapshot.value;
          if (current != null) {
            _updateState(current.copyWith(
              isPowerSaveMode: enabled,
              capturedAt: DateTime.now(),
            ));
          }
        }
      },
      onError: (_) {},
    );
  }

  Future<DeviceSnapshot> refreshFull() async {
    final override = _snapshotOverride;
    if (override != null) {
      final s = override();
      if (s != null) {
        _updateState(s);
        return s;
      }
    }

    DeviceSnapshot? next;
    if (Platform.isAndroid) {
      try {
        final raw = await _methodChannel
            .invokeMapMethod<String, dynamic>('getDeviceSnapshot');
        if (raw != null) {
          next = _fromNativeMap(raw);
        }
      } catch (e) {
        try {
          Get.find<LogService>().warn(
            'Native device snapshot failed ($e), falling back to host probe.',
            source: 'Device',
          );
        } catch (_) {}
      }
    }

    next ??= await _collectHostFallback();
    _updateState(next);
    return next;
  }

  Future<DeviceSnapshot?> refreshLive() async {
    final override = _snapshotOverride;
    if (override != null) {
      final s = override();
      if (s != null) {
        _updateState(s);
        return s;
      }
    }

    final current = snapshot.value;
    if (current == null) {
      return refreshFull();
    }

    if (Platform.isAndroid) {
      try {
        final raw = await _methodChannel
            .invokeMapMethod<String, dynamic>('getLiveTelemetry');
        if (raw != null) {
          final next = current.copyWith(
            availableRamBytes:
                (raw['availableRamBytes'] as num?)?.toInt() ??
                    current.availableRamBytes,
            procMemAvailableBytes:
                (raw['procMemAvailableBytes'] as num?)?.toInt() ??
                    current.procMemAvailableBytes,
            procSwapFreeBytes:
                (raw['procSwapFreeBytes'] as num?)?.toInt() ??
                    current.procSwapFreeBytes,
            processRssBytes:
                (raw['processRssBytes'] as num?)?.toInt() ??
                    current.processRssBytes,
            processSwapBytes:
                (raw['processSwapBytes'] as num?)?.toInt() ??
                    current.processSwapBytes,
            lowMemoryThresholdBytes:
                (raw['lowMemoryThresholdBytes'] as num?)?.toInt() ??
                    current.lowMemoryThresholdBytes,
            isLowMemory: raw['isLowMemory'] == true,
            thermalLevel: _parseThermalStatus(
                (raw['thermalStatus'] as num?)?.toInt() ?? -1),
            thermalCelsius: (raw['thermalCelsius'] as num?)?.toDouble(),
            batteryLevel:
                (raw['batteryLevel'] as num?)?.toInt() ?? current.batteryLevel,
            isCharging: raw['isCharging'] == true,
            batteryTempCelsius: (raw['batteryTempCelsius'] as num?)?.toDouble(),
            isPowerSaveMode: raw['isPowerSaveMode'] == true,
            internalFreeBytes:
                (raw['internalFreeBytes'] as num?)?.toInt() ??
                    current.internalFreeBytes,
            internalTotalBytes:
                (raw['internalTotalBytes'] as num?)?.toInt() ??
                    current.internalTotalBytes,
            capturedAt: DateTime.now(),
          );
          _updateState(next);
          if (!next.isLowMemory &&
              next.effectiveAvailableRamBytes >
                  next.lowMemoryThresholdBytes * 2) {
            memoryPressure.value = MemoryPressureLevel.normal;
          }
          return next;
        }
      } catch (_) {}
    } else {
      final host = await _collectHostFallback();
      _updateState(host);
      return host;
    }
    return current;
  }

  /// Explicit C++ Vulkan physical device & subgroup probe.
  Future<VulkanProbeSummary> probeVulkanHardware() async {
    if (!Platform.isAndroid) {
      return const VulkanProbeSummary(
        available: false,
        error: 'Host Vulkan probe via Android bridge skipped on non-Android.',
      );
    }
    try {
      final raw = await _methodChannel
          .invokeMapMethod<String, dynamic>('probeVulkanHardware');
      if (raw == null) {
        return const VulkanProbeSummary(
          available: false,
          error: 'No response from Vulkan probe.',
        );
      }
      final summary = VulkanProbeSummary(
        available: raw['available'] == '1',
        deviceName: (raw['deviceName'] as String?) ?? '',
        instanceApiVersion:
            int.tryParse('${raw['instanceVersion'] ?? 0}') ?? 0,
        driverApiVersion: int.tryParse('${raw['apiVersion'] ?? 0}') ?? 0,
        vendorId: int.tryParse('${raw['vendorId'] ?? 0}') ?? 0,
        deviceType: int.tryParse('${raw['deviceType'] ?? 0}') ?? 0,
        subgroupSize: int.tryParse('${raw['subgroupSize'] ?? 0}') ?? 0,
        deviceCount: int.tryParse('${raw['deviceCount'] ?? 0}') ?? 0,
        error: (raw['error'] as String?) ?? '',
      );
      final current = snapshot.value;
      if (current != null) {
        _updateState(current.copyWith(vulkanProbe: summary));
      }
      return summary;
    } catch (e) {
      return VulkanProbeSummary(available: false, error: '$e');
    }
  }

  void _updateState(DeviceSnapshot next) {
    snapshot.value = next;
    capabilityProfile.value = classify(
      next,
      pressure: memoryPressure.value,
    );
  }

  /// Dynamic device classification driven by ACTUAL available RAM, thermal
  /// state, GPU driver safety, and CPU ISA support rather than marketing specs.
  static DeviceCapabilityProfile classify(
    DeviceSnapshot s, {
    MemoryPressureLevel pressure = MemoryPressureLevel.normal,
    PerformanceMode mode = PerformanceMode.auto,
  }) {
    final warnings = <String>[];
    final gpuLower = '${s.gpuVendor} ${s.gpuRenderer}'.toLowerCase();
    final isAndroid = s.sdkInt > 0;

    // ── GPU Safety Heuristic ──────────────────────────────────────
    var gpuSafety = GpuDriverSafety.unavailable;
    var gpuReason = 'No GPU compute backend detected.';
    var allowVulkanDefault = false;
    final allowCudaDefault = !isAndroid && s.hasCuda;

    if (s.hasCuda && !isAndroid) {
      gpuSafety = GpuDriverSafety.safe;
      final cudaVer =
          s.cudaDriverVersion != null ? ' • ${s.cudaDriverVersion}' : '';
      final ccVer = s.cudaComputeCapability != null
          ? ' • CC ${s.cudaComputeCapability}'
          : '';
      gpuReason =
          'NVIDIA CUDA driver detected (${s.gpuRenderer}$cudaVer$ccVer); CUDA + Vulkan hardware acceleration ready.';
      allowVulkanDefault = s.hasVulkan;
    } else if (s.hasVulkan) {
      if (gpuLower.contains('adreno')) {
        gpuSafety = GpuDriverSafety.unsafeDriver;
        gpuReason =
            'Qualcomm proprietary Adreno Vulkan driver detected; llama.cpp blocks Vulkan here in favor of fast ARM64 CPU.';
      } else if (gpuLower.contains('powervr')) {
        gpuSafety = GpuDriverSafety.unsafeDriver;
        gpuReason =
            'Imagination PowerVR Vulkan driver detected; CPU execution is safer and faster.';
      } else if (gpuLower.contains('mali')) {
        gpuSafety = GpuDriverSafety.cautionUnified;
        gpuReason =
            'ARM Mali unified-RAM GPU (${s.gpuRenderer}). Defaulting to ARM64 CPU persistent threadpool prevents OS compositor starvation; Vulkan remains optional after calibration.';
      } else if (isAndroid) {
        gpuSafety = GpuDriverSafety.cautionUnified;
        gpuReason =
            'Mobile unified-memory Vulkan (${s.gpuRenderer}); CPU default preferred until calibrated.';
      } else {
        gpuSafety = GpuDriverSafety.safe;
        gpuReason = 'Desktop GPU driver detected (${s.gpuRenderer}).';
        allowVulkanDefault = true;
      }
    }

    // ── OS Memory Reserve & Safe Inference Budget ─────────────────
    // On unified-RAM Android phones (especially 12 GB phones under LPDDR4X),
    // leaving 2.0-2.4 GiB (or >= 25% of physical RAM) protects SurfaceFlinger
    // and avoids kernel LMKD / hang cascades.
    final minReserve = (s.physicalRamBytes * 0.24).round().clamp(
      1400 * 1024 * 1024,
      2600 * 1024 * 1024,
    );
    final pressurePenalty = switch (pressure) {
      MemoryPressureLevel.critical => 1200 * 1024 * 1024,
      MemoryPressureLevel.low => 700 * 1024 * 1024,
      MemoryPressureLevel.background || MemoryPressureLevel.moderate =>
        300 * 1024 * 1024,
      MemoryPressureLevel.normal => 0,
    };
    final osReserve = math.max(
      minReserve,
      s.lowMemoryThresholdBytes + 900 * 1024 * 1024,
    ) + pressurePenalty;

    final availNow = s.effectiveAvailableRamBytes;
    // Android LMK frees cached apps when we allocate, so usable budget blends
    // MemAvailable and physical headroom conservatively.
    final rawSafe = math.max(
      0,
      math.max(
        availNow - (osReserve ~/ 2),
        (s.physicalRamBytes - osReserve) ~/ 2,
      ),
    );
    // Cap strictly against (physicalRamBytes - osReserve)
    final upperSafe = math.max(0, s.physicalRamBytes - osReserve);
    var safeBudget = math.min(rawSafe + (availNow * 0.35).round(), upperSafe);

    if (s.isLowMemory || pressure == MemoryPressureLevel.critical) {
      safeBudget = math.min(safeBudget, availNow ~/ 2);
      warnings.add('Low memory pressure reported by Android OS.');
    }

    // ── Thermal & Battery Derating ────────────────────────────────
    var thermalCapCtx = 4096;
    var decodeThreads = s.performanceCoreCount.clamp(1, 6);
    var batchThreads = math.min(
      math.max(decodeThreads, s.cpuCoreCount - 2),
      8,
    );
    var maxImgDim = 512;

    if (s.thermalLevel == ThermalLevel.critical ||
        s.thermalLevel == ThermalLevel.emergency ||
        s.thermalLevel == ThermalLevel.shutdown) {
      decodeThreads = math.max(1, decodeThreads ~/ 2);
      batchThreads = decodeThreads;
      thermalCapCtx = 1024;
      maxImgDim = 384;
      warnings.add('Critical thermal throttling active — inference scaled back.');
    } else if (s.thermalLevel == ThermalLevel.severe || s.isPowerSaveMode) {
      decodeThreads = math.max(2, decodeThreads - 1);
      batchThreads = decodeThreads;
      thermalCapCtx = 2048;
      maxImgDim = 384;
      if (s.thermalLevel == ThermalLevel.severe) {
        warnings.add('Severe thermal state detected.');
      }
      if (s.isPowerSaveMode) {
        warnings.add('Battery Saver enabled — limiting thread parallelism.');
      }
    } else if (s.thermalLevel == ThermalLevel.moderate) {
      thermalCapCtx = 2048;
      maxImgDim = 512;
    }

    if (mode == PerformanceMode.eco) {
      decodeThreads = math.max(1, math.min(2, decodeThreads));
      batchThreads = math.max(2, decodeThreads);
      thermalCapCtx = math.min(thermalCapCtx, 1536);
      maxImgDim = 384;
    } else if (mode == PerformanceMode.performance &&
        s.thermalLevel != ThermalLevel.severe &&
        s.thermalLevel != ThermalLevel.critical) {
      thermalCapCtx = math.max(thermalCapCtx, 4096);
    }

    // ── Dynamic Tier Classification ───────────────────────────────
    final safeGb = safeBudget / (1024 * 1024 * 1024);
    final DeviceTier tier;
    if ((isAndroid && !s.isArm64) ||
        s.isLowRamDevice ||
        safeGb < 1.3 ||
        s.thermalLevel == ThermalLevel.emergency ||
        s.thermalLevel == ThermalLevel.shutdown) {
      tier = DeviceTier.unsupported;
    } else if (safeGb < 2.6 || s.thermalLevel == ThermalLevel.critical) {
      tier = DeviceTier.entry;
    } else if (safeGb < 4.8 || s.thermalLevel == ThermalLevel.severe) {
      tier = DeviceTier.standard;
    } else if (safeGb < 8.5 || isAndroid) {
      tier = DeviceTier.performance;
    } else {
      tier = DeviceTier.flagship;
    }

    final ctxByTier = switch (tier) {
      DeviceTier.unsupported => 512,
      DeviceTier.entry => 1024,
      DeviceTier.standard => 2048,
      DeviceTier.performance => 4096,
      DeviceTier.flagship => 8192,
    };

    final accelerators = <String>[
      if (s.hasCuda)
        'NVIDIA CUDA${s.cudaComputeCapability != null ? " (CC ${s.cudaComputeCapability})" : ""}',
      if (s.isArm64) 'ARM64 CPU',
      if (!s.isArm64 && !isAndroid) 'x86_64 Desktop CPU',
      if (s.hasNeon) 'NEON',
      if (s.hasDotProd) 'DotProd',
      if (s.hasFp16) 'FP16',
      if (s.hasI8mm) 'I8MM',
      if (s.hasVulkan)
        isAndroid ? 'Vulkan (experimental on Mali)' : 'Vulkan GPU',
      if (s.hasOpenClLibrary) 'OpenCL (library present)',
    ];

    if (s.pageSizeBytes == 16384) {
      // Informational sanity check on Android 15-17 devices.
    }

    final imageEligible = (!isAndroid ||
            (s.isArm64 && s.supportsStableDiffusionArmFeatures)) &&
        tier != DeviceTier.unsupported;

    if (isAndroid && s.isArm64 && !s.supportsStableDiffusionArmFeatures) {
      warnings.add(
        'CPU lacks Armv8.2 dotprod/fp16; stable-diffusion.cpp will be blocked.',
      );
    }

    var safeVramBytes = 0;
    if (s.dedicatedVramTotalBytes > 0) {
      final vramReserve = (s.dedicatedVramTotalBytes * 0.14)
          .round()
          .clamp(384 * 1024 * 1024, 1024 * 1024 * 1024);
      final freeVram = s.dedicatedVramFreeBytes > 0
          ? s.dedicatedVramFreeBytes
          : (s.dedicatedVramTotalBytes * 0.85).round();
      safeVramBytes = math.max(
        0,
        math.min(
          math.max(0, freeVram - 256 * 1024 * 1024),
          s.dedicatedVramTotalBytes - vramReserve,
        ),
      );
    }

    final recommendedLlmBackend = allowCudaDefault
        ? 'cuda'
        : (allowVulkanDefault ? 'vulkan' : 'cpu');
    final recommendedImageBackend =
        (!isAndroid && s.hasVulkan) ? 'vulkan' : 'cpu';

    final maxSafeDim = safeVramBytes >= 7 * 1024 * 1024 * 1024
        ? 1024
        : (tier == DeviceTier.flagship ? 768 : maxImgDim);

    return DeviceCapabilityProfile(
      tier: tier,
      gpuSafety: gpuSafety,
      gpuSafetyReason: gpuReason,
      safeInferenceMemoryBytes: safeBudget,
      safeVramBytes: safeVramBytes,
      osReserveBytes: osReserve,
      recommendedDecodeThreads: decodeThreads,
      recommendedBatchThreads: batchThreads,
      recommendedContextSize: math.min(ctxByTier, thermalCapCtx),
      maxSafeImageDimension: maxSafeDim,
      allowVulkanByDefault: allowVulkanDefault,
      allowCudaByDefault: allowCudaDefault,
      recommendedLlmBackend: recommendedLlmBackend,
      recommendedImageBackend: recommendedImageBackend,
      imageRuntimeEligible: imageEligible,
      availableAccelerators: accelerators,
      warnings: warnings,
    );
  }

  DeviceSnapshot _fromNativeMap(Map<String, dynamic> m) {
    final features = <String>{
      for (final f in (m['cpuFeatures'] as List<dynamic>? ?? const []))
        f.toString().toLowerCase(),
    };
    final abis = <String>[
      for (final a in (m['supportedAbis'] as List<dynamic>? ?? const []))
        a.toString(),
    ];
    final freqs = <int>[
      for (final f in (m['cpuCoreMaxFreqKhz'] as List<dynamic>? ?? const []))
        (f as num).toInt(),
    ];
    return DeviceSnapshot(
      nativeBridgeActive: m['nativeBridgeActive'] == true,
      manufacturer: (m['manufacturer'] as String?) ?? 'Android',
      brand: (m['brand'] as String?) ?? '',
      model: (m['model'] as String?) ?? 'Device',
      hardware: (m['hardware'] as String?) ?? '',
      board: (m['board'] as String?) ?? '',
      socModel: (m['socModel'] as String?) ?? '',
      socManufacturer: (m['socManufacturer'] as String?) ?? '',
      androidRelease: (m['androidRelease'] as String?) ?? '',
      sdkInt: (m['sdkInt'] as num?)?.toInt() ?? 0,
      supportedAbis: abis,
      pageSizeBytes: (m['pageSizeBytes'] as num?)?.toInt() ?? 4096,
      physicalRamBytes: (m['totalRamBytes'] as num?)?.toInt() ?? 0,
      availableRamBytes: (m['availableRamBytes'] as num?)?.toInt() ?? 0,
      procMemTotalBytes: (m['procMemTotalBytes'] as num?)?.toInt() ?? -1,
      procMemAvailableBytes: (m['procMemAvailableBytes'] as num?)?.toInt() ?? -1,
      procSwapFreeBytes: (m['procSwapFreeBytes'] as num?)?.toInt() ?? -1,
      processRssBytes: (m['processRssBytes'] as num?)?.toInt() ?? -1,
      processSwapBytes: (m['processSwapBytes'] as num?)?.toInt() ?? -1,
      lowMemoryThresholdBytes:
          (m['lowMemoryThresholdBytes'] as num?)?.toInt() ?? 0,
      isLowMemory: m['isLowMemory'] == true,
      isLowRamDevice: m['isLowRamDevice'] == true,
      memoryClassMb: (m['memoryClassMb'] as num?)?.toInt() ?? 256,
      largeMemoryClassMb: (m['largeMemoryClassMb'] as num?)?.toInt() ?? 512,
      cpuCoreCount:
          (m['cpuCoreCount'] as num?)?.toInt() ?? Platform.numberOfProcessors,
      cpuCoreMaxFreqKhz: freqs,
      cpuFeatures: features,
      gpuVendor: (m['gpuVendor'] as String?) ?? 'Unknown',
      gpuRenderer: (m['gpuRenderer'] as String?) ?? 'Unknown',
      gpuVersion: (m['gpuVersion'] as String?) ?? '',
      hasVulkan: m['hasVulkan'] == true,
      vulkanHardwareVersion:
          (m['vulkanHardwareVersion'] as num?)?.toInt() ?? 0,
      vulkanHardwareLevel: (m['vulkanHardwareLevel'] as num?)?.toInt() ?? 0,
      vulkanComputeLevel: (m['vulkanComputeLevel'] as num?)?.toInt() ?? 0,
      hasOpenClLibrary: m['hasOpenClLibrary'] == true,
      thermalLevel:
          _parseThermalStatus((m['thermalStatus'] as num?)?.toInt() ?? -1),
      thermalCelsius: (m['thermalCelsius'] as num?)?.toDouble(),
      batteryLevel: (m['batteryLevel'] as num?)?.toInt() ?? -1,
      isCharging: m['isCharging'] == true,
      batteryTempCelsius: (m['batteryTempCelsius'] as num?)?.toDouble(),
      isPowerSaveMode: m['isPowerSaveMode'] == true,
      internalFreeBytes: (m['internalFreeBytes'] as num?)?.toInt() ?? -1,
      internalTotalBytes: (m['internalTotalBytes'] as num?)?.toInt() ?? -1,
      capturedAt: DateTime.now(),
    );
  }

  DeviceSnapshot _fromWindowsProbe(WindowsHardwareProbeResult probe) {
    final gpuTempC = probe.gpuTemperatureCelsius?.toDouble();
    final thermal = gpuTempC == null
        ? ThermalLevel.none
        : gpuTempC >= 92
            ? ThermalLevel.critical
            : gpuTempC >= 85
                ? ThermalLevel.severe
                : gpuTempC >= 78
                    ? ThermalLevel.moderate
                    : gpuTempC >= 68
                        ? ThermalLevel.light
                        : ThermalLevel.none;

    final (freeDisk, totalDisk) = WindowsNativeBridge.instance.getDiskSpace();

    return DeviceSnapshot(
      nativeBridgeActive: true,
      manufacturer: 'Windows x64 PC',
      brand: probe.primaryGpuVendor,
      model: probe.primaryGpuName,
      hardware: 'x86_64',
      board: probe.cpuModel,
      socModel: probe.cpuModel,
      socManufacturer: probe.cpuModel.toLowerCase().contains('amd')
          ? 'AMD'
          : 'Intel',
      androidRelease: 'Windows ${Platform.operatingSystemVersion}',
      sdkInt: 0,
      supportedAbis: const ['x86_64'],
      pageSizeBytes: 4096,
      physicalRamBytes: probe.totalRamBytes,
      availableRamBytes: probe.availableRamBytes,
      procMemTotalBytes: probe.totalRamBytes,
      procMemAvailableBytes: probe.availableRamBytes,
      lowMemoryThresholdBytes: 512 * 1024 * 1024,
      isLowMemory: probe.memoryLoadPercent >= 90,
      isLowRamDevice: probe.totalRamBytes > 0 &&
          probe.totalRamBytes < 4 * 1024 * 1024 * 1024,
      memoryClassMb: 1024,
      largeMemoryClassMb: 2048,
      cpuCoreCount: probe.cpuCores,
      cpuCoreMaxFreqKhz: const [],
      cpuFeatures: const {'x86_64', 'avx2'},
      gpuVendor: probe.primaryGpuVendor,
      gpuRenderer: probe.primaryGpuName,
      gpuVersion: probe.cudaDriverVersion ?? probe.vulkanApiVersion ?? '',
      hasVulkan: probe.vulkanLoaderAvailable,
      vulkanHardwareVersion: 0,
      vulkanHardwareLevel: probe.vulkanLoaderAvailable ? 1 : 0,
      vulkanComputeLevel: probe.vulkanLoaderAvailable ? 1 : 0,
      hasOpenClLibrary: false,
      thermalLevel: thermal,
      thermalCelsius: gpuTempC,
      batteryLevel: -1,
      isCharging: false,
      isPowerSaveMode: false,
      internalFreeBytes: freeDisk,
      internalTotalBytes: totalDisk,
      dedicatedVramTotalBytes: probe.dedicatedVramTotalBytes,
      dedicatedVramFreeBytes: probe.dedicatedVramFreeBytes,
      hasCuda: probe.cudaDriverAvailable,
      cudaDriverVersion: probe.cudaDriverVersion,
      cudaComputeCapability: probe.cudaComputeCapability,
      gpuTemperatureCelsius: gpuTempC,
      gpuUtilizationPercent: probe.gpuUtilizationPercent,
      vulkanProbe: probe.vulkanLoaderAvailable
          ? VulkanProbeSummary(
              available: true,
              deviceName: probe.primaryGpuName,
              instanceApiVersion: (1 << 22) | (3 << 12),
              driverApiVersion: (1 << 22) | (3 << 12),
              deviceCount: probe.gpuAdapters.length,
            )
          : null,
      capturedAt: DateTime.now(),
    );
  }

  Future<DeviceSnapshot> _collectHostFallback() async {
    if (Platform.isWindows) {
      final probe = WindowsNativeBridge.instance.probeHardware();
      if (probe != null) {
        return _fromWindowsProbe(probe);
      }
    }

    var memTotal = 8 * 1024 * 1024 * 1024;
    var memAvail = 4 * 1024 * 1024 * 1024;
    var vmRss = -1;
    final features = <String>{};

    if (Platform.isLinux || Platform.isAndroid) {
      try {
        final lines = await File('/proc/meminfo').readAsLines();
        for (final line in lines) {
          if (line.startsWith('MemTotal:')) {
            final kb = int.tryParse(line.replaceAll(RegExp(r'\D'), ''));
            if (kb != null) memTotal = kb * 1024;
          } else if (line.startsWith('MemAvailable:')) {
            final kb = int.tryParse(line.replaceAll(RegExp(r'\D'), ''));
            if (kb != null) memAvail = kb * 1024;
          }
        }
      } catch (_) {}
      try {
        final lines = await File('/proc/self/status').readAsLines();
        for (final line in lines) {
          if (line.startsWith('VmRSS:')) {
            final kb = int.tryParse(line.replaceAll(RegExp(r'\D'), ''));
            if (kb != null) vmRss = kb * 1024;
          }
        }
      } catch (_) {}
      try {
        final cpuLines = await File('/proc/cpuinfo').readAsLines();
        final featLine = cpuLines.firstWhere(
          (l) => l.startsWith('Features'),
          orElse: () => '',
        );
        if (featLine.contains(':')) {
          features.addAll(
            featLine.split(':')[1].trim().split(RegExp(r'\s+')),
          );
        }
      } catch (_) {}
    }

    int freeDisk = -1;
    try {
      final dir = await getApplicationDocumentsDirectory();
      if (await dir.exists()) freeDisk = -1;
    } catch (_) {}

    return DeviceSnapshot(
      nativeBridgeActive: false,
      manufacturer: Platform.operatingSystem,
      brand: Platform.operatingSystem,
      model: Platform.localHostname,
      hardware: Platform.version,
      board: '',
      socModel: '',
      socManufacturer: '',
      androidRelease: Platform.operatingSystemVersion,
      sdkInt: 0,
      supportedAbis: const ['arm64-v8a', 'x86_64'],
      pageSizeBytes: 4096,
      physicalRamBytes: memTotal,
      availableRamBytes: memAvail,
      procMemTotalBytes: memTotal,
      procMemAvailableBytes: memAvail,
      processRssBytes: vmRss,
      lowMemoryThresholdBytes: (memTotal * 0.1).round(),
      isLowMemory: false,
      isLowRamDevice: false,
      memoryClassMb: 512,
      largeMemoryClassMb: 1024,
      cpuCoreCount: Platform.numberOfProcessors,
      cpuCoreMaxFreqKhz: const [],
      cpuFeatures: features,
      gpuVendor: 'Host',
      gpuRenderer: Platform.operatingSystem,
      gpuVersion: '',
      hasVulkan: true,
      hasOpenClLibrary: false,
      thermalLevel: ThermalLevel.unavailable,
      batteryLevel: 100,
      isCharging: true,
      isPowerSaveMode: false,
      internalFreeBytes: freeDisk,
      internalTotalBytes: -1,
      capturedAt: DateTime.now(),
    );
  }

  static ThermalLevel _parseThermalStatus(int status) => switch (status) {
        0 => ThermalLevel.none,
        1 => ThermalLevel.light,
        2 => ThermalLevel.moderate,
        3 => ThermalLevel.severe,
        4 => ThermalLevel.critical,
        5 => ThermalLevel.emergency,
        6 => ThermalLevel.shutdown,
        _ => ThermalLevel.unavailable,
      };

  // Native file helpers
  Future<String?> savePngToGallery({
    required Uint8List bytes,
    required String filename,
  }) async {
    if (!Platform.isAndroid) return null;
    return _methodChannel.invokeMethod<String>('saveImageToGallery', {
      'bytes': bytes,
      'filename': filename,
    });
  }

  Future<bool> shareFile({
    required String filePath,
    String mimeType = 'image/png',
    String title = 'Share Generated Image',
  }) async {
    if (!Platform.isAndroid) return false;
    final res = await _methodChannel.invokeMethod<bool>('shareFile', {
      'path': filePath,
      'mimeType': mimeType,
      'title': title,
    });
    return res == true;
  }

  Future<({int fd, int sizeBytes})?> openContentUriFd(String uri) async {
    if (!Platform.isAndroid) return null;
    final res = await _methodChannel.invokeMapMethod<String, dynamic>(
      'openContentUriFd',
      {'uri': uri},
    );
    if (res == null) return null;
    final fd = (res['fd'] as num?)?.toInt();
    final size = (res['sizeBytes'] as num?)?.toInt() ?? -1;
    if (fd == null || fd < 0) return null;
    return (fd: fd, sizeBytes: size);
  }

  @override
  void onClose() {
    _pollTimer?.cancel();
    _eventsSub?.cancel();
    super.onClose();
  }
}
