import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Immutable snapshot of Windows OS, CPU, RAM, GPU, CUDA, NVML, and Vulkan
/// capabilities gathered directly via pure `dart:ffi` native system calls.
class WindowsHardwareProbeResult {
  const WindowsHardwareProbeResult({
    required this.cpuModel,
    required this.cpuCores,
    required this.totalRamBytes,
    required this.availableRamBytes,
    required this.memoryLoadPercent,
    required this.gpuAdapters,
    required this.primaryGpuName,
    required this.primaryGpuVendor,
    required this.dedicatedVramTotalBytes,
    required this.dedicatedVramFreeBytes,
    required this.gpuTemperatureCelsius,
    required this.gpuUtilizationPercent,
    required this.cudaDriverAvailable,
    required this.cudaDriverVersion,
    required this.cudaDeviceName,
    required this.cudaComputeCapability,
    required this.cudaMultiprocessorCount,
    required this.vulkanLoaderAvailable,
    required this.vulkanApiVersion,
  });

  final String cpuModel;
  final int cpuCores;
  final int totalRamBytes;
  final int availableRamBytes;
  final int memoryLoadPercent;
  final List<WindowsGpuAdapterInfo> gpuAdapters;
  final String primaryGpuName;
  final String primaryGpuVendor;
  final int dedicatedVramTotalBytes;
  final int dedicatedVramFreeBytes;
  final int? gpuTemperatureCelsius;
  final int? gpuUtilizationPercent;
  final bool cudaDriverAvailable;
  final String? cudaDriverVersion;
  final String? cudaDeviceName;
  final String? cudaComputeCapability;
  final int? cudaMultiprocessorCount;
  final bool vulkanLoaderAvailable;
  final String? vulkanApiVersion;
}

class WindowsGpuAdapterInfo {
  const WindowsGpuAdapterInfo({
    required this.name,
    required this.vendor,
    required this.vendorId,
    required this.deviceId,
    required this.dedicatedVramBytes,
    required this.sharedSystemMemoryBytes,
    required this.isSoftware,
  });

  final String name;
  final String vendor;
  final int vendorId;
  final int deviceId;
  final int dedicatedVramBytes;
  final int sharedSystemMemoryBytes;
  final bool isSoftware;
}

class WindowsWindowRect {
  const WindowsWindowRect({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.isMaximized,
  });

  final int left;
  final int top;
  final int width;
  final int height;
  final bool isMaximized;
}

// ---------------------------------------------------------------------------
// Native Struct Layouts (x64 Windows ABI)
// ---------------------------------------------------------------------------

final class _MemoryStatusEx extends Struct {
  @Uint32()
  external int dwLength;
  @Uint32()
  external int dwMemoryLoad;
  @Uint64()
  external int ullTotalPhys;
  @Uint64()
  external int ullAvailPhys;
  @Uint64()
  external int ullTotalPageFile;
  @Uint64()
  external int ullAvailPageFile;
  @Uint64()
  external int ullTotalVirtual;
  @Uint64()
  external int ullAvailVirtual;
  @Uint64()
  external int ullAvailExtendedVirtual;
}

final class _Guid extends Struct {
  @Uint32()
  external int data1;
  @Uint16()
  external int data2;
  @Uint16()
  external int data3;
  @Array(8)
  external Array<Uint8> data4;
}

final class _DxgiAdapterDesc1 extends Struct {
  @Array(128)
  external Array<Uint16> description;
  @Uint32()
  external int vendorId;
  @Uint32()
  external int deviceId;
  @Uint32()
  external int subSysId;
  @Uint32()
  external int revision;
  @IntPtr()
  external int dedicatedVideoMemory;
  @IntPtr()
  external int dedicatedSystemMemory;
  @IntPtr()
  external int sharedSystemMemory;
  @Uint32()
  external int adapterLuidLow;
  @Int32()
  external int adapterLuidHigh;
  @Uint32()
  external int flags;
}

final class _NvmlMemory extends Struct {
  @Uint64()
  external int total;
  @Uint64()
  external int free;
  @Uint64()
  external int used;
}

final class _NvmlUtilization extends Struct {
  @Uint32()
  external int gpu;
  @Uint32()
  external int memory;
}

final class _WinRect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final class _FlashWInfo extends Struct {
  @Uint32()
  external int cbSize;
  @IntPtr()
  external int hwnd;
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int uCount;
  @Uint32()
  external int dwTimeout;
}

// COM vtable call signatures for IDXGIFactory1 & IDXGIAdapter1.
typedef _ComReleaseNative = Uint32 Function(Pointer<Void> self);
typedef _ComReleaseDart = int Function(Pointer<Void> self);

typedef _DxgiEnumAdapters1Native =
    Int32 Function(Pointer<Void> self, Uint32 index, Pointer<Pointer<Void>> out);
typedef _DxgiEnumAdapters1Dart =
    int Function(Pointer<Void> self, int index, Pointer<Pointer<Void>> out);

typedef _DxgiGetDesc1Native =
    Int32 Function(Pointer<Void> self, Pointer<_DxgiAdapterDesc1> out);
typedef _DxgiGetDesc1Dart =
    int Function(Pointer<Void> self, Pointer<_DxgiAdapterDesc1> out);

/// Pure `dart:ffi` Windows system intelligence & window management bridge.
///
/// Requires zero third-party native compilation to probe host RAM, CPU model,
/// DXGI GPUs, NVIDIA NVML live free VRAM / temperature, CUDA Driver compute
/// capabilities, Vulkan instance loader availability, and Win32 window state.
class WindowsNativeBridge {
  WindowsNativeBridge._();

  static final WindowsNativeBridge instance = WindowsNativeBridge._();

  static const int _dxgiFlagSoftware = 0x2;
  static const int _dxgiErrorNotFound = 0x887A0002;
  static const int _cudaComputeCapMajor = 75;
  static const int _cudaComputeCapMinor = 76;
  static const int _cudaMultiProcessorCount = 16;

  bool _nvmlInitialized = false;

  WindowsHardwareProbeResult? probeHardware() {
    if (!Platform.isWindows) return null;

    final mem = _probeSystemMemory();
    final cpuModel = _readCpuBrandName();
    final adapters = _enumerateDxgiAdapters();
    final vulkan = _probeVulkan();
    final cuda = _probeCuda();
    final nvml = _probeNvml();

    final hwAdapters = adapters.where((a) => !a.isSoftware).toList();
    final sortedAdapters = (hwAdapters.isNotEmpty ? hwAdapters : adapters)
      ..sort((a, b) => b.dedicatedVramBytes.compareTo(a.dedicatedVramBytes));

    final bestAdapter = sortedAdapters.isNotEmpty ? sortedAdapters.first : null;

    final primaryName = cuda?.deviceName ??
        nvml?.name ??
        bestAdapter?.name ??
        'Windows Display Adapter';

    final primaryVendor = cuda != null || nvml != null
        ? 'NVIDIA'
        : (bestAdapter?.vendor ?? 'Unknown');

    final totalVram = nvml?.totalBytes ??
        cuda?.totalMemBytes ??
        bestAdapter?.dedicatedVramBytes ??
        0;

    final freeVram = nvml?.freeBytes ??
        (totalVram > 0 ? (totalVram * 0.85).round() : 0);

    return WindowsHardwareProbeResult(
      cpuModel: cpuModel,
      cpuCores: Platform.numberOfProcessors,
      totalRamBytes: mem.$1,
      availableRamBytes: mem.$2,
      memoryLoadPercent: mem.$3,
      gpuAdapters: adapters,
      primaryGpuName: primaryName,
      primaryGpuVendor: primaryVendor,
      dedicatedVramTotalBytes: totalVram,
      dedicatedVramFreeBytes: freeVram,
      gpuTemperatureCelsius: nvml?.tempCelsius,
      gpuUtilizationPercent: nvml?.gpuUtilPercent,
      cudaDriverAvailable: cuda != null,
      cudaDriverVersion: cuda?.driverVersion,
      cudaDeviceName: cuda?.deviceName,
      cudaComputeCapability: cuda?.computeCapability,
      cudaMultiprocessorCount: cuda?.smCount,
      vulkanLoaderAvailable: vulkan.$1,
      vulkanApiVersion: vulkan.$2,
    );
  }

  /// Checks whether `nvcuda.dll` or `llama_ggml-cuda` sidecar/driver prerequisites
  /// exist on Windows. Note that `llamadart` only activates CUDA at runtime
  /// when both a compatible NVIDIA CUDA driver AND CUDA backend DLLs are bundled.
  bool hasNvidiaDriver() {
    if (!Platform.isWindows) return false;
    return _openFirstAvailable(const ['nvcuda.dll']) != null;
  }

  /// Checks whether the compiled `ggml-cuda.dll` backend library is actually
  /// present alongside the Windows executable or in the user's CUDA sidecar dir.
  String? findBundledCudaBackendPath() {
    if (!Platform.isWindows) return null;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
      final candidates = <String>[
        '$exeDir\\ggml-cuda.dll',
        '$exeDir\\lib\\ggml-cuda.dll',
        '$exeDir\\cuda12\\ggml-cuda.dll',
        if (localAppData.isNotEmpty)
          '$localAppData\\UnsensoredDev\\cuda12\\ggml-cuda.dll',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) {
          return path;
        }
      }
    } catch (_) {}
    return null;
  }

  bool get hasCudaBackendDll => findBundledCudaBackendPath() != null;

  bool hasVulkanLoader() {
    if (!Platform.isWindows) return false;
    return _openFirstAvailable(const ['vulkan-1.dll']) != null;
  }

  /// Queries real `(freeBytes, totalBytes)` for the drive containing [path].
  (int freeBytes, int totalBytes) getDiskSpace([String? path]) {
    if (!Platform.isWindows) return (-1, -1);
    final kernel32 = _openFirstAvailable(const ['kernel32.dll']);
    if (kernel32 == null) return (-1, -1);

    try {
      final getDiskFree = kernel32.lookupFunction<
          Int32 Function(
            Pointer<Utf16> lpDirectoryName,
            Pointer<Uint64> lpFreeBytesAvailableToCaller,
            Pointer<Uint64> lpTotalNumberOfBytes,
            Pointer<Uint64> lpTotalNumberOfFreeBytes,
          ),
          int Function(
            Pointer<Utf16> lpDirectoryName,
            Pointer<Uint64> lpFreeBytesAvailableToCaller,
            Pointer<Uint64> lpTotalNumberOfBytes,
            Pointer<Uint64> lpTotalNumberOfFreeBytes,
          )>('GetDiskFreeSpaceExW');

      final targetDir = (path ?? Directory.current.path);
      final rootPtr = targetDir.toNativeUtf16();
      final availPtr = calloc<Uint64>();
      final totalPtr = calloc<Uint64>();
      final freePtr = calloc<Uint64>();
      try {
        if (getDiskFree(rootPtr, availPtr, totalPtr, freePtr) != 0) {
          return (availPtr.value, totalPtr.value);
        }
      } finally {
        calloc.free(rootPtr);
        calloc.free(availPtr);
        calloc.free(totalPtr);
        calloc.free(freePtr);
      }
    } catch (_) {}
    return (-1, -1);
  }

  // -------------------------------------------------------------------------
  // Win32 Window Geometry & Attention Controls
  // -------------------------------------------------------------------------

  int _findCurrentProcessWindowHandle() {
    if (!Platform.isWindows) return 0;
    final user32 = _openFirstAvailable(const ['user32.dll']);
    final kernel32 = _openFirstAvailable(const ['kernel32.dll']);
    if (user32 == null || kernel32 == null) return 0;

    final getCurrentPid = kernel32
        .lookupFunction<Uint32 Function(), int Function()>('GetCurrentProcessId');
    final myPid = getCurrentPid();

    final findWindowEx = user32.lookupFunction<
        IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
        int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)>('FindWindowExW');
    final getWindowPid = user32.lookupFunction<
        Uint32 Function(IntPtr, Pointer<Uint32>),
        int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');

    final classPtr = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    final pidOut = calloc<Uint32>();
    try {
      int childAfter = 0;
      while (true) {
        final hwnd = findWindowEx(0, childAfter, classPtr, nullptr);
        if (hwnd == 0) return 0;
        pidOut.value = 0;
        getWindowPid(hwnd, pidOut);
        if (pidOut.value == myPid) {
          return hwnd;
        }
        childAfter = hwnd;
      }
    } finally {
      calloc.free(classPtr);
      calloc.free(pidOut);
    }
  }

  WindowsWindowRect? getWindowBounds() {
    final hwnd = _findCurrentProcessWindowHandle();
    if (hwnd == 0) return null;
    final user32 = _openFirstAvailable(const ['user32.dll']);
    if (user32 == null) return null;

    final getRect = user32.lookupFunction<
        Int32 Function(IntPtr, Pointer<_WinRect>),
        int Function(int, Pointer<_WinRect>)>('GetWindowRect');
    final isZoomed = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsZoomed');

    final rect = calloc<_WinRect>();
    try {
      if (getRect(hwnd, rect) == 0) return null;
      return WindowsWindowRect(
        left: rect.ref.left,
        top: rect.ref.top,
        width: rect.ref.right - rect.ref.left,
        height: rect.ref.bottom - rect.ref.top,
        isMaximized: isZoomed(hwnd) != 0,
      );
    } finally {
      calloc.free(rect);
    }
  }

  bool applyWindowBounds(WindowsWindowRect rect) {
    final hwnd = _findCurrentProcessWindowHandle();
    if (hwnd == 0) return false;
    final user32 = _openFirstAvailable(const ['user32.dll']);
    if (user32 == null) return false;

    final showWindow = user32.lookupFunction<
        Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow');
    final setWindowPos = user32.lookupFunction<
        Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
        int Function(int, int, int, int, int, int, int)>('SetWindowPos');

    if (rect.width >= 960 && rect.height >= 640) {
      setWindowPos(
        hwnd,
        0,
        rect.left,
        rect.top,
        rect.width,
        rect.height,
        0x0004 /* SWP_NOZORDER */ | 0x0010 /* SWP_NOACTIVATE */,
      );
    }
    if (rect.isMaximized) {
      showWindow(hwnd, 3 /* SW_MAXIMIZE */);
    }
    return true;
  }

  void minimizeWindow() {
    final hwnd = _findCurrentProcessWindowHandle();
    if (hwnd == 0) return;
    final user32 = _openFirstAvailable(const ['user32.dll']);
    if (user32 == null) return;
    final showWindow = user32.lookupFunction<
        Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow');
    showWindow(hwnd, 6 /* SW_MINIMIZE */);
  }

  void toggleMaximizeWindow() {
    final hwnd = _findCurrentProcessWindowHandle();
    if (hwnd == 0) return;
    final user32 = _openFirstAvailable(const ['user32.dll']);
    if (user32 == null) return;
    final isZoomed = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsZoomed');
    final showWindow = user32.lookupFunction<
        Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow');
    final zoomed = isZoomed(hwnd) != 0;
    showWindow(hwnd, zoomed ? 9 /* SW_RESTORE */ : 3 /* SW_MAXIMIZE */);
  }

  void closeWindow() {
    final hwnd = _findCurrentProcessWindowHandle();
    if (hwnd == 0) return;
    final user32 = _openFirstAvailable(const ['user32.dll']);
    if (user32 == null) return;
    final postMsg = user32.lookupFunction<
        Int32 Function(IntPtr, Uint32, IntPtr, IntPtr),
        int Function(int, int, int, int)>('PostMessageW');
    postMsg(hwnd, 0x0010 /* WM_CLOSE */, 0, 0);
  }

  void flashTaskbarAttention({int count = 3}) {
    final hwnd = _findCurrentProcessWindowHandle();
    if (hwnd == 0) return;
    final user32 = _openFirstAvailable(const ['user32.dll']);
    if (user32 == null) return;
    final flash = user32.lookupFunction<
        Int32 Function(Pointer<_FlashWInfo>),
        int Function(Pointer<_FlashWInfo>)>('FlashWindowEx');
    final info = calloc<_FlashWInfo>();
    try {
      info.ref.cbSize = sizeOf<_FlashWInfo>();
      info.ref.hwnd = hwnd;
      info.ref.dwFlags = 0x00000003 /* FLASHW_ALL */ | 0x0000000C /* TIMERNOFG */;
      info.ref.uCount = count;
      info.ref.dwTimeout = 0;
      flash(info);
    } finally {
      calloc.free(info);
    }
  }

  // -------------------------------------------------------------------------
  // Private Native Probing Helpers
  // -------------------------------------------------------------------------

  (int total, int avail, int load) _probeSystemMemory() {
    final kernel32 = _openFirstAvailable(const ['kernel32.dll']);
    if (kernel32 == null) return (0, 0, 0);

    try {
      final globalMemoryStatusEx = kernel32.lookupFunction<
          Int32 Function(Pointer<_MemoryStatusEx>),
          int Function(Pointer<_MemoryStatusEx>)>('GlobalMemoryStatusEx');

      final status = calloc<_MemoryStatusEx>();
      try {
        status.ref.dwLength = sizeOf<_MemoryStatusEx>();
        final ok = globalMemoryStatusEx(status);
        if (ok == 0) return (0, 0, 0);
        return (
          status.ref.ullTotalPhys,
          status.ref.ullAvailPhys,
          status.ref.dwMemoryLoad,
        );
      } finally {
        calloc.free(status);
      }
    } catch (_) {
      return (0, 0, 0);
    }
  }

  String _readCpuBrandName() {
    final advapi32 = _openFirstAvailable(const ['advapi32.dll']);
    if (advapi32 != null) {
      try {
        final regGetValue = advapi32.lookupFunction<
            Int32 Function(
              IntPtr hkey,
              Pointer<Utf16> lpSubKey,
              Pointer<Utf16> lpValue,
              Uint32 dwFlags,
              Pointer<Uint32> pdwType,
              Pointer<Void> pvData,
              Pointer<Uint32> pcbData,
            ),
            int Function(
              int hkey,
              Pointer<Utf16> lpSubKey,
              Pointer<Utf16> lpValue,
              int dwFlags,
              Pointer<Uint32> pdwType,
              Pointer<Void> pvData,
              Pointer<Uint32> pcbData,
            )>('RegGetValueW');

        const hkeyLocalMachine = 0x80000002;
        const rrfRtRegSz = 0x00000002;
        final subKey = r'HARDWARE\DESCRIPTION\System\CentralProcessor\0'
            .toNativeUtf16();
        final valueName = 'ProcessorNameString'.toNativeUtf16();
        final bufBytes = 512;
        final dataPtr = calloc<Uint8>(bufBytes);
        final sizePtr = calloc<Uint32>()..value = bufBytes;
        try {
          final status = regGetValue(
            hkeyLocalMachine,
            subKey,
            valueName,
            rrfRtRegSz,
            nullptr,
            dataPtr.cast(),
            sizePtr,
          );
          if (status == 0) {
            final name = dataPtr.cast<Utf16>().toDartString().trim();
            if (name.isNotEmpty) return name;
          }
        } finally {
          calloc.free(subKey);
          calloc.free(valueName);
          calloc.free(dataPtr);
          calloc.free(sizePtr);
        }
      } catch (_) {}
    }

    return Platform.environment['PROCESSOR_IDENTIFIER'] ?? 'Windows x64 CPU';
  }

  List<WindowsGpuAdapterInfo> _enumerateDxgiAdapters() {
    final dxgi = _openFirstAvailable(const ['dxgi.dll']);
    if (dxgi == null) return const [];

    try {
      final createFactory = dxgi.lookupFunction<
          Int32 Function(Pointer<_Guid>, Pointer<Pointer<Void>>),
          int Function(Pointer<_Guid>, Pointer<Pointer<Void>>)>(
        'CreateDXGIFactory1',
      );

      final iid = calloc<_Guid>();
      final factoryOut = calloc<Pointer<Void>>();
      final adapterOut = calloc<Pointer<Void>>();
      final desc = calloc<_DxgiAdapterDesc1>();
      try {
        // IID_IDXGIFactory1: {770aae78-f26f-4dba-a829-253c83d1b387}
        iid.ref.data1 = 0x770aae78;
        iid.ref.data2 = 0xf26f;
        iid.ref.data3 = 0x4dba;
        const d4 = [0xa8, 0x29, 0x25, 0x3c, 0x83, 0xd1, 0xb3, 0x87];
        for (var i = 0; i < 8; i++) {
          iid.ref.data4[i] = d4[i];
        }

        final hr = createFactory(iid, factoryOut);
        if (hr < 0 || factoryOut.value == nullptr) return const [];

        final factory = factoryOut.value;
        final factoryVtbl = factory.cast<Pointer<Pointer<Void>>>().value;
        final releaseFactory = (factoryVtbl + 2)
            .value
            .cast<NativeFunction<_ComReleaseNative>>()
            .asFunction<_ComReleaseDart>();
        final enumAdapters1 = (factoryVtbl + 12)
            .value
            .cast<NativeFunction<_DxgiEnumAdapters1Native>>()
            .asFunction<_DxgiEnumAdapters1Dart>();

        final result = <WindowsGpuAdapterInfo>[];
        try {
          for (var i = 0; i < 12; i++) {
            adapterOut.value = nullptr;
            final ehr = enumAdapters1(factory, i, adapterOut);
            if (ehr == _dxgiErrorNotFound || ehr < 0) break;
            final adapter = adapterOut.value;
            if (adapter == nullptr) continue;

            final adapterVtbl = adapter.cast<Pointer<Pointer<Void>>>().value;
            final releaseAdapter = (adapterVtbl + 2)
                .value
                .cast<NativeFunction<_ComReleaseNative>>()
                .asFunction<_ComReleaseDart>();
            final getDesc1 = (adapterVtbl + 10)
                .value
                .cast<NativeFunction<_DxgiGetDesc1Native>>()
                .asFunction<_DxgiGetDesc1Dart>();

            try {
              if (getDesc1(adapter, desc) >= 0) {
                final name = _utf16FixedArrayToString(desc.ref.description, 128);
                final vendorId = desc.ref.vendorId;
                result.add(
                  WindowsGpuAdapterInfo(
                    name: name.isNotEmpty ? name : 'DXGI GPU $i',
                    vendor: _vendorNameFromPciId(vendorId),
                    vendorId: vendorId,
                    deviceId: desc.ref.deviceId,
                    dedicatedVramBytes: desc.ref.dedicatedVideoMemory,
                    sharedSystemMemoryBytes: desc.ref.sharedSystemMemory,
                    isSoftware: (desc.ref.flags & _dxgiFlagSoftware) != 0,
                  ),
                );
              }
            } finally {
              releaseAdapter(adapter);
            }
          }
        } finally {
          releaseFactory(factory);
        }
        return result;
      } finally {
        calloc.free(iid);
        calloc.free(factoryOut);
        calloc.free(adapterOut);
        calloc.free(desc);
      }
    } catch (_) {
      return const [];
    }
  }

  _CudaProbeInfo? _probeCuda() {
    final nvcuda = _openFirstAvailable(const ['nvcuda.dll']);
    if (nvcuda == null) return null;

    try {
      final cuInit = nvcuda.lookupFunction<
          Int32 Function(Uint32), int Function(int)>('cuInit');
      if (cuInit(0) != 0) return null;

      final cuDriverGetVersion = nvcuda.lookupFunction<
          Int32 Function(Pointer<Int32>),
          int Function(Pointer<Int32>)>('cuDriverGetVersion');
      final cuDeviceGetCount = nvcuda.lookupFunction<
          Int32 Function(Pointer<Int32>),
          int Function(Pointer<Int32>)>('cuDeviceGetCount');
      final cuDeviceGet = nvcuda.lookupFunction<
          Int32 Function(Pointer<Int32>, Int32),
          int Function(Pointer<Int32>, int)>('cuDeviceGet');
      final cuDeviceGetName = nvcuda.lookupFunction<
          Int32 Function(Pointer<Uint8>, Int32, Int32),
          int Function(Pointer<Uint8>, int, int)>('cuDeviceGetName');
      final cuDeviceTotalMem = nvcuda.lookupFunction<
          Int32 Function(Pointer<Uint64>, Int32),
          int Function(Pointer<Uint64>, int)>('cuDeviceTotalMem_v2');
      final cuDeviceGetAttribute = nvcuda.lookupFunction<
          Int32 Function(Pointer<Int32>, Int32, Int32),
          int Function(Pointer<Int32>, int, int)>('cuDeviceGetAttribute');

      final countPtr = calloc<Int32>();
      final devPtr = calloc<Int32>();
      final verPtr = calloc<Int32>();
      final memPtr = calloc<Uint64>();
      final attrPtr = calloc<Int32>();
      final nameBuf = calloc<Uint8>(256);

      try {
        if (cuDeviceGetCount(countPtr) != 0 || countPtr.value <= 0) {
          return null;
        }
        final count = countPtr.value;

        var bestDev = 0;
        var bestMem = 0;
        for (var i = 0; i < count; i++) {
          if (cuDeviceGet(devPtr, i) == 0 &&
              cuDeviceTotalMem(memPtr, devPtr.value) == 0) {
            if (memPtr.value > bestMem) {
              bestMem = memPtr.value;
              bestDev = devPtr.value;
            }
          }
        }

        String? drvVersion;
        if (cuDriverGetVersion(verPtr) == 0 && verPtr.value > 0) {
          final major = verPtr.value ~/ 1000;
          final minor = (verPtr.value % 1000) ~/ 10;
          drvVersion = 'CUDA $major.$minor';
        }

        String devName = 'NVIDIA CUDA GPU';
        if (cuDeviceGetName(nameBuf, 256, bestDev) == 0) {
          final parsed = nameBuf.cast<Utf8>().toDartString().trim();
          if (parsed.isNotEmpty) devName = parsed;
        }

        int? major;
        int? minor;
        int? smCount;
        if (cuDeviceGetAttribute(attrPtr, _cudaComputeCapMajor, bestDev) == 0) {
          major = attrPtr.value;
        }
        if (cuDeviceGetAttribute(attrPtr, _cudaComputeCapMinor, bestDev) == 0) {
          minor = attrPtr.value;
        }
        if (cuDeviceGetAttribute(attrPtr, _cudaMultiProcessorCount, bestDev) ==
            0) {
          smCount = attrPtr.value;
        }

        return _CudaProbeInfo(
          driverVersion: drvVersion,
          deviceName: devName,
          totalMemBytes: bestMem,
          computeCapability:
              (major != null && minor != null) ? '$major.$minor' : null,
          smCount: smCount,
        );
      } finally {
        calloc.free(countPtr);
        calloc.free(devPtr);
        calloc.free(verPtr);
        calloc.free(memPtr);
        calloc.free(attrPtr);
        calloc.free(nameBuf);
      }
    } catch (_) {
      return null;
    }
  }

  _NvmlProbeInfo? _probeNvml() {
    final programFiles = Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
    final nvml = _openFirstAvailable([
      'nvml.dll',
      '$programFiles\\NVIDIA Corporation\\NVSMI\\nvml.dll',
    ]);
    if (nvml == null) return null;

    try {
      if (!_nvmlInitialized) {
        final nvmlInit =
            nvml.lookupFunction<Int32 Function(), int Function()>('nvmlInit_v2');
        if (nvmlInit() != 0) return null;
        _nvmlInitialized = true;
      }

      final getCount = nvml.lookupFunction<
          Int32 Function(Pointer<Uint32>),
          int Function(Pointer<Uint32>)>('nvmlDeviceGetCount_v2');
      final getHandle = nvml.lookupFunction<
          Int32 Function(Uint32, Pointer<Pointer<Void>>),
          int Function(int, Pointer<Pointer<Void>>)>('nvmlDeviceGetHandleByIndex_v2');
      final getMemInfo = nvml.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<_NvmlMemory>),
          int Function(Pointer<Void>, Pointer<_NvmlMemory>)>('nvmlDeviceGetMemoryInfo');
      final getTemp = nvml.lookupFunction<
          Int32 Function(Pointer<Void>, Uint32, Pointer<Uint32>),
          int Function(Pointer<Void>, int, Pointer<Uint32>)>('nvmlDeviceGetTemperature');
      final getUtil = nvml.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<_NvmlUtilization>),
          int Function(Pointer<Void>, Pointer<_NvmlUtilization>)>('nvmlDeviceGetUtilizationRates');
      final getName = nvml.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Uint8>, Uint32),
          int Function(Pointer<Void>, Pointer<Uint8>, int)>('nvmlDeviceGetName');

      final countPtr = calloc<Uint32>();
      final handlePtr = calloc<Pointer<Void>>();
      final memPtr = calloc<_NvmlMemory>();
      final tempPtr = calloc<Uint32>();
      final utilPtr = calloc<_NvmlUtilization>();
      final nameBuf = calloc<Uint8>(128);

      try {
        if (getCount(countPtr) != 0 || countPtr.value == 0) return null;
        Pointer<Void> bestHandle = nullptr;
        var bestTotal = 0;
        var bestFree = 0;

        for (var i = 0; i < countPtr.value; i++) {
          handlePtr.value = nullptr;
          if (getHandle(i, handlePtr) == 0 && handlePtr.value != nullptr) {
            if (getMemInfo(handlePtr.value, memPtr) == 0 &&
                memPtr.ref.total >= bestTotal) {
              bestHandle = handlePtr.value;
              bestTotal = memPtr.ref.total;
              bestFree = memPtr.ref.free;
            }
          }
        }
        if (bestHandle == nullptr) return null;

        String? name;
        if (getName(bestHandle, nameBuf, 128) == 0) {
          final parsed = nameBuf.cast<Utf8>().toDartString().trim();
          if (parsed.isNotEmpty) name = parsed;
        }
        int? tempC;
        if (getTemp(bestHandle, 0, tempPtr) == 0) {
          tempC = tempPtr.value;
        }
        int? gpuUtil;
        if (getUtil(bestHandle, utilPtr) == 0) {
          gpuUtil = utilPtr.ref.gpu;
        }

        return _NvmlProbeInfo(
          name: name,
          totalBytes: bestTotal,
          freeBytes: bestFree,
          tempCelsius: tempC,
          gpuUtilPercent: gpuUtil,
        );
      } finally {
        calloc.free(countPtr);
        calloc.free(handlePtr);
        calloc.free(memPtr);
        calloc.free(tempPtr);
        calloc.free(utilPtr);
        calloc.free(nameBuf);
      }
    } catch (_) {
      return null;
    }
  }

  (bool available, String? version) _probeVulkan() {
    final vulkan = _openFirstAvailable(const ['vulkan-1.dll']);
    if (vulkan == null) return (false, null);

    try {
      final enumVer = vulkan.lookupFunction<
          Int32 Function(Pointer<Uint32>),
          int Function(Pointer<Uint32>)>('vkEnumerateInstanceVersion');
      final verPtr = calloc<Uint32>();
      try {
        if (enumVer(verPtr) == 0 && verPtr.value > 0) {
          final raw = verPtr.value;
          final major = (raw >> 22) & 0x7F;
          final minor = (raw >> 12) & 0x3FF;
          final patch = raw & 0xFFF;
          return (true, '$major.$minor.$patch');
        }
      } finally {
        calloc.free(verPtr);
      }
      return (true, '1.0');
    } catch (_) {
      return (true, '1.0');
    }
  }

  DynamicLibrary? _openFirstAvailable(List<String> candidates) {
    for (final path in candidates) {
      try {
        return DynamicLibrary.open(path);
      } catch (_) {}
    }
    return null;
  }

  String _utf16FixedArrayToString(Array<Uint16> chars, int maxLen) {
    final units = Uint16List(maxLen);
    var len = 0;
    for (var i = 0; i < maxLen; i++) {
      final c = chars[i];
      if (c == 0) break;
      units[i] = c;
      len++;
    }
    return String.fromCharCodes(units.sublist(0, len));
  }

  String _vendorNameFromPciId(int vendorId) {
    switch (vendorId) {
      case 0x10DE:
        return 'NVIDIA';
      case 0x1002:
      case 0x1022:
        return 'AMD';
      case 0x8086:
        return 'Intel';
      case 0x5143:
        return 'Qualcomm';
      case 0x1414:
        return 'Microsoft';
      default:
        return '0x${vendorId.toRadixString(16).toUpperCase()}';
    }
  }
}

class _CudaProbeInfo {
  const _CudaProbeInfo({
    required this.driverVersion,
    required this.deviceName,
    required this.totalMemBytes,
    required this.computeCapability,
    required this.smCount,
  });

  final String? driverVersion;
  final String deviceName;
  final int totalMemBytes;
  final String? computeCapability;
  final int? smCount;
}

class _NvmlProbeInfo {
  const _NvmlProbeInfo({
    required this.name,
    required this.totalBytes,
    required this.freeBytes,
    required this.tempCelsius,
    required this.gpuUtilPercent,
  });

  final String? name;
  final int totalBytes;
  final int freeBytes;
  final int? tempCelsius;
  final int? gpuUtilPercent;
}
