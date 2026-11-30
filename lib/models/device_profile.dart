import 'dart:math' as math;

enum DeviceTier {
  unsupported,
  entry,
  standard,
  performance,
  flagship,
}

enum PerformanceMode {
  auto,
  eco,
  balanced,
  performance,
}

enum ThermalLevel {
  none,
  light,
  moderate,
  severe,
  critical,
  emergency,
  shutdown,
  unavailable,
}

enum MemoryPressureLevel {
  normal,
  moderate,
  background,
  low,
  critical,
}

enum GpuDriverSafety {
  safe,
  cautionUnified,
  unsafeDriver,
  unavailable,
}

class VulkanProbeSummary {
  final bool available;
  final String deviceName;
  final int instanceApiVersion;
  final int driverApiVersion;
  final int vendorId;
  final int deviceType;
  final int subgroupSize;
  final int deviceCount;
  final String error;

  const VulkanProbeSummary({
    required this.available,
    this.deviceName = '',
    this.instanceApiVersion = 0,
    this.driverApiVersion = 0,
    this.vendorId = 0,
    this.deviceType = 0,
    this.subgroupSize = 0,
    this.deviceCount = 0,
    this.error = '',
  });

  bool get meetsVulkan12 {
    const vk12 = (1 << 22) | (2 << 12);
    return instanceApiVersion >= vk12 && driverApiVersion >= vk12;
  }

  bool get hasSmallMatmulSubgroupRisk =>
      subgroupSize != 8 && subgroupSize < 32;

  static String formatVersion(int version) {
    if (version <= 0) return 'Unknown';
    return '${(version >> 22) & 0x7f}.${(version >> 12) & 0x3ff}';
  }

  Map<String, dynamic> toJson() => {
        'available': available,
        'deviceName': deviceName,
        'instanceApiVersion': formatVersion(instanceApiVersion),
        'driverApiVersion': formatVersion(driverApiVersion),
        'vendorId': vendorId,
        'deviceType': deviceType,
        'subgroupSize': subgroupSize,
        'deviceCount': deviceCount,
        'error': error,
      };
}

class DeviceSnapshot {
  final bool nativeBridgeActive;
  final String manufacturer;
  final String brand;
  final String model;
  final String hardware;
  final String board;
  final String socModel;
  final String socManufacturer;
  final String androidRelease;
  final int sdkInt;
  final List<String> supportedAbis;
  final int pageSizeBytes;
  final int physicalRamBytes;
  final int availableRamBytes;
  final int procMemTotalBytes;
  final int procMemAvailableBytes;
  final int procSwapFreeBytes;
  final int processRssBytes;
  final int processSwapBytes;
  final int lowMemoryThresholdBytes;
  final bool isLowMemory;
  final bool isLowRamDevice;
  final int memoryClassMb;
  final int largeMemoryClassMb;
  final int cpuCoreCount;
  final List<int> cpuCoreMaxFreqKhz;
  final Set<String> cpuFeatures;
  final String gpuVendor;
  final String gpuRenderer;
  final String gpuVersion;
  final bool hasVulkan;
  final int vulkanHardwareVersion;
  final int vulkanHardwareLevel;
  final int vulkanComputeLevel;
  final bool hasOpenClLibrary;
  final ThermalLevel thermalLevel;
  final double? thermalCelsius;
  final int batteryLevel;
  final bool isCharging;
  final double? batteryTempCelsius;
  final bool isPowerSaveMode;
  final int internalFreeBytes;
  final int internalTotalBytes;
  final int dedicatedVramTotalBytes;
  final int dedicatedVramFreeBytes;
  final bool hasCuda;
  final String? cudaDriverVersion;
  final String? cudaComputeCapability;
  final double? gpuTemperatureCelsius;
  final int? gpuUtilizationPercent;
  final VulkanProbeSummary? vulkanProbe;
  final DateTime capturedAt;

  const DeviceSnapshot({
    required this.nativeBridgeActive,
    required this.manufacturer,
    required this.brand,
    required this.model,
    required this.hardware,
    required this.board,
    required this.socModel,
    required this.socManufacturer,
    required this.androidRelease,
    required this.sdkInt,
    required this.supportedAbis,
    required this.pageSizeBytes,
    required this.physicalRamBytes,
    required this.availableRamBytes,
    this.procMemTotalBytes = -1,
    this.procMemAvailableBytes = -1,
    this.procSwapFreeBytes = -1,
    this.processRssBytes = -1,
    this.processSwapBytes = -1,
    required this.lowMemoryThresholdBytes,
    required this.isLowMemory,
    required this.isLowRamDevice,
    required this.memoryClassMb,
    required this.largeMemoryClassMb,
    required this.cpuCoreCount,
    required this.cpuCoreMaxFreqKhz,
    required this.cpuFeatures,
    required this.gpuVendor,
    required this.gpuRenderer,
    required this.gpuVersion,
    required this.hasVulkan,
    this.vulkanHardwareVersion = 0,
    this.vulkanHardwareLevel = 0,
    this.vulkanComputeLevel = 0,
    required this.hasOpenClLibrary,
    required this.thermalLevel,
    this.thermalCelsius,
    required this.batteryLevel,
    required this.isCharging,
    this.batteryTempCelsius,
    required this.isPowerSaveMode,
    required this.internalFreeBytes,
    required this.internalTotalBytes,
    this.dedicatedVramTotalBytes = 0,
    this.dedicatedVramFreeBytes = 0,
    this.hasCuda = false,
    this.cudaDriverVersion,
    this.cudaComputeCapability,
    this.gpuTemperatureCelsius,
    this.gpuUtilizationPercent,
    this.vulkanProbe,
    required this.capturedAt,
  });

  bool get isArm64 => supportedAbis.any((a) => a.contains('arm64'));
  bool get hasNeon =>
      cpuFeatures.contains('asimd') || cpuFeatures.contains('neon');
  bool get hasDotProd => cpuFeatures.contains('asimddp');
  bool get hasFp16 =>
      cpuFeatures.contains('fphp') || cpuFeatures.contains('asimdhp');
  bool get hasI8mm => cpuFeatures.contains('i8mm');
  bool get hasSve => cpuFeatures.contains('sve');
  bool get supportsStableDiffusionArmFeatures =>
      hasDotProd && hasFp16;

  /// Effective available RAM in bytes, preferring the freshest reading.
  int get effectiveAvailableRamBytes {
    if (procMemAvailableBytes > 0 && availableRamBytes > 0) {
      return math.min(procMemAvailableBytes, availableRamBytes);
    }
    if (availableRamBytes > 0) return availableRamBytes;
    if (procMemAvailableBytes > 0) return procMemAvailableBytes;
    return (physicalRamBytes * 0.45).round();
  }

  /// Estimate count of performance/big cores using cpufreq max frequencies.
  int get performanceCoreCount {
    final valid = cpuCoreMaxFreqKhz.where((f) => f > 0).toList();
    if (valid.length >= 2) {
      final minFreq = valid.reduce(math.min);
      final maxFreq = valid.reduce(math.max);
      if (maxFreq > minFreq * 1.12) {
        final threshold = (minFreq + maxFreq) / 2.0;
        final fastCount = valid.where((f) => f >= threshold).length;
        if (fastCount > 0) return fastCount;
      }
    }
    if (cpuCoreCount >= 8) return 4;
    return math.max(1, (cpuCoreCount / 2).ceil());
  }

  double get physicalRamGb => physicalRamBytes / (1024 * 1024 * 1024);
  double get availableRamGb =>
      effectiveAvailableRamBytes / (1024 * 1024 * 1024);
  double get internalFreeGb =>
      internalFreeBytes > 0 ? internalFreeBytes / (1024 * 1024 * 1024) : 0;
  double get dedicatedVramTotalGb =>
      dedicatedVramTotalBytes > 0 ? dedicatedVramTotalBytes / (1024 * 1024 * 1024) : 0;
  double get dedicatedVramFreeGb =>
      dedicatedVramFreeBytes > 0 ? dedicatedVramFreeBytes / (1024 * 1024 * 1024) : 0;

  DeviceSnapshot copyWith({
    int? availableRamBytes,
    int? procMemAvailableBytes,
    int? procSwapFreeBytes,
    int? processRssBytes,
    int? processSwapBytes,
    int? lowMemoryThresholdBytes,
    bool? isLowMemory,
    ThermalLevel? thermalLevel,
    double? thermalCelsius,
    int? batteryLevel,
    bool? isCharging,
    double? batteryTempCelsius,
    bool? isPowerSaveMode,
    int? internalFreeBytes,
    int? internalTotalBytes,
    int? dedicatedVramFreeBytes,
    double? gpuTemperatureCelsius,
    int? gpuUtilizationPercent,
    VulkanProbeSummary? vulkanProbe,
    DateTime? capturedAt,
  }) {
    return DeviceSnapshot(
      nativeBridgeActive: nativeBridgeActive,
      manufacturer: manufacturer,
      brand: brand,
      model: model,
      hardware: hardware,
      board: board,
      socModel: socModel,
      socManufacturer: socManufacturer,
      androidRelease: androidRelease,
      sdkInt: sdkInt,
      supportedAbis: supportedAbis,
      pageSizeBytes: pageSizeBytes,
      physicalRamBytes: physicalRamBytes,
      availableRamBytes: availableRamBytes ?? this.availableRamBytes,
      procMemTotalBytes: procMemTotalBytes,
      procMemAvailableBytes:
          procMemAvailableBytes ?? this.procMemAvailableBytes,
      procSwapFreeBytes: procSwapFreeBytes ?? this.procSwapFreeBytes,
      processRssBytes: processRssBytes ?? this.processRssBytes,
      processSwapBytes: processSwapBytes ?? this.processSwapBytes,
      lowMemoryThresholdBytes:
          lowMemoryThresholdBytes ?? this.lowMemoryThresholdBytes,
      isLowMemory: isLowMemory ?? this.isLowMemory,
      isLowRamDevice: isLowRamDevice,
      memoryClassMb: memoryClassMb,
      largeMemoryClassMb: largeMemoryClassMb,
      cpuCoreCount: cpuCoreCount,
      cpuCoreMaxFreqKhz: cpuCoreMaxFreqKhz,
      cpuFeatures: cpuFeatures,
      gpuVendor: gpuVendor,
      gpuRenderer: gpuRenderer,
      gpuVersion: gpuVersion,
      hasVulkan: hasVulkan,
      vulkanHardwareVersion: vulkanHardwareVersion,
      vulkanHardwareLevel: vulkanHardwareLevel,
      vulkanComputeLevel: vulkanComputeLevel,
      hasOpenClLibrary: hasOpenClLibrary,
      thermalLevel: thermalLevel ?? this.thermalLevel,
      thermalCelsius: thermalCelsius ?? this.thermalCelsius,
      batteryLevel: batteryLevel ?? this.batteryLevel,
      isCharging: isCharging ?? this.isCharging,
      batteryTempCelsius: batteryTempCelsius ?? this.batteryTempCelsius,
      isPowerSaveMode: isPowerSaveMode ?? this.isPowerSaveMode,
      internalFreeBytes: internalFreeBytes ?? this.internalFreeBytes,
      internalTotalBytes: internalTotalBytes ?? this.internalTotalBytes,
      dedicatedVramTotalBytes: dedicatedVramTotalBytes,
      dedicatedVramFreeBytes:
          dedicatedVramFreeBytes ?? this.dedicatedVramFreeBytes,
      hasCuda: hasCuda,
      cudaDriverVersion: cudaDriverVersion,
      cudaComputeCapability: cudaComputeCapability,
      gpuTemperatureCelsius:
          gpuTemperatureCelsius ?? this.gpuTemperatureCelsius,
      gpuUtilizationPercent:
          gpuUtilizationPercent ?? this.gpuUtilizationPercent,
      vulkanProbe: vulkanProbe ?? this.vulkanProbe,
      capturedAt: capturedAt ?? this.capturedAt,
    );
  }
}

class DeviceCapabilityProfile {
  final DeviceTier tier;
  final GpuDriverSafety gpuSafety;
  final String gpuSafetyReason;
  final int safeInferenceMemoryBytes;
  final int safeVramBytes;
  final int osReserveBytes;
  final int recommendedDecodeThreads;
  final int recommendedBatchThreads;
  final int recommendedContextSize;
  final int maxSafeImageDimension;
  final bool allowVulkanByDefault;
  final bool allowCudaByDefault;
  final String recommendedLlmBackend;
  final String recommendedImageBackend;
  final bool imageRuntimeEligible;
  final List<String> availableAccelerators;
  final List<String> warnings;

  const DeviceCapabilityProfile({
    required this.tier,
    required this.gpuSafety,
    required this.gpuSafetyReason,
    required this.safeInferenceMemoryBytes,
    this.safeVramBytes = 0,
    required this.osReserveBytes,
    required this.recommendedDecodeThreads,
    required this.recommendedBatchThreads,
    required this.recommendedContextSize,
    required this.maxSafeImageDimension,
    required this.allowVulkanByDefault,
    this.allowCudaByDefault = false,
    this.recommendedLlmBackend = 'cpu',
    this.recommendedImageBackend = 'cpu',
    required this.imageRuntimeEligible,
    required this.availableAccelerators,
    required this.warnings,
  });

  String get tierLabel => switch (tier) {
        DeviceTier.unsupported => 'Unsupported',
        DeviceTier.entry => 'Entry',
        DeviceTier.standard => 'Standard',
        DeviceTier.performance => 'Performance',
        DeviceTier.flagship => 'Flagship',
      };

  double get safeInferenceMemoryGb =>
      safeInferenceMemoryBytes / (1024 * 1024 * 1024);

  double get safeVramGb => safeVramBytes / (1024 * 1024 * 1024);
}
