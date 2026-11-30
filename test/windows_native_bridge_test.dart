import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:portable_ai_flutter/models/device_profile.dart';
import 'package:portable_ai_flutter/platform/windows_native_bridge.dart';
import 'package:portable_ai_flutter/services/device_capability_service.dart';

void main() {
  test('WindowsNativeBridge probes real host RAM, CPU, DXGI, and GPU APIs', () {
    if (!Platform.isWindows) {
      expect(WindowsNativeBridge.instance.probeHardware(), isNull);
      return;
    }

    final probe = WindowsNativeBridge.instance.probeHardware();
    expect(probe, isNotNull);
    expect(probe!.cpuCores, greaterThan(0));
    expect(probe.cpuModel, isNotEmpty);
    expect(probe.totalRamBytes, greaterThan(0));
    expect(probe.availableRamBytes, greaterThan(0));
    expect(probe.gpuAdapters, isNotEmpty);

    // Emit actual probed values cleanly for verification logs.
    // ignore: avoid_print
    print(
      'WindowsProbe CPU="${probe.cpuModel}" cores=${probe.cpuCores} '
      'RAM=${(probe.availableRamBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}/'
      '${(probe.totalRamBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}GB '
      'GPU="${probe.primaryGpuName}" (${probe.primaryGpuVendor}) '
      'VRAM=${(probe.dedicatedVramFreeBytes / (1024 * 1024)).round()}/'
      '${(probe.dedicatedVramTotalBytes / (1024 * 1024)).round()}MiB '
      'CUDA=${probe.cudaDriverAvailable}(${probe.cudaDriverVersion},CC=${probe.cudaComputeCapability}) '
      'Vulkan=${probe.vulkanLoaderAvailable}(${probe.vulkanApiVersion}) '
      'Temp=${probe.gpuTemperatureCelsius}C',
    );
  });

  test('DeviceCapabilityService classifies discrete Windows NVIDIA GPU snapshot', () {
    final snapshot = DeviceSnapshot(
      nativeBridgeActive: true,
      manufacturer: 'Windows x64 PC',
      brand: 'NVIDIA',
      model: 'NVIDIA GeForce RTX 3050 6GB Laptop GPU',
      hardware: 'x86_64',
      board: '12th Gen Intel',
      socModel: 'Intel Core',
      socManufacturer: 'Intel',
      androidRelease: 'Windows 11',
      sdkInt: 0,
      supportedAbis: const ['x86_64'],
      pageSizeBytes: 4096,
      physicalRamBytes: 16 * 1024 * 1024 * 1024,
      availableRamBytes: 10 * 1024 * 1024 * 1024,
      lowMemoryThresholdBytes: 512 * 1024 * 1024,
      isLowMemory: false,
      isLowRamDevice: false,
      memoryClassMb: 1024,
      largeMemoryClassMb: 2048,
      cpuCoreCount: 12,
      cpuCoreMaxFreqKhz: const [],
      cpuFeatures: const {'x86_64', 'avx2'},
      gpuVendor: 'NVIDIA',
      gpuRenderer: 'NVIDIA GeForce RTX 3050 6GB Laptop GPU',
      gpuVersion: 'CUDA 13.0',
      hasVulkan: true,
      hasOpenClLibrary: false,
      thermalLevel: ThermalLevel.none,
      batteryLevel: -1,
      isCharging: false,
      isPowerSaveMode: false,
      internalFreeBytes: 100 * 1024 * 1024 * 1024,
      internalTotalBytes: 500 * 1024 * 1024 * 1024,
      dedicatedVramTotalBytes: 6 * 1024 * 1024 * 1024,
      dedicatedVramFreeBytes: 5400 * 1024 * 1024,
      hasCuda: true,
      cudaDriverVersion: 'CUDA 13.0',
      cudaComputeCapability: '8.6',
      capturedAt: DateTime.now(),
    );

    final cap = DeviceCapabilityService.classify(snapshot);
    expect(cap.gpuSafety, GpuDriverSafety.safe);
    expect(cap.allowCudaByDefault, isTrue);
    expect(cap.allowVulkanByDefault, isTrue);
    expect(cap.recommendedLlmBackend, 'cuda');
    expect(cap.recommendedImageBackend, 'vulkan');
    expect(cap.safeVramBytes, greaterThan(4 * 1024 * 1024 * 1024));
    expect(cap.maxSafeImageDimension, 768);
  });
}
