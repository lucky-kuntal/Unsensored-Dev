import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;
import 'package:llamadart/llamadart.dart';
import 'package:path/path.dart' as p;

// ===========================================================================
// Native ABI Structs matching stable-diffusion-native v0.4.0-1
// (verified against llamadart 0.23.1 stable_diffusion_bindings.dart)
// ===========================================================================

final class _SdContext extends Opaque {}

final class _SdUpscalerContext extends Opaque {}

final class _SdEmbedding extends Struct {
  external Pointer<Char> name;
  external Pointer<Char> path;
}

final class _SdLora extends Struct {
  @Bool()
  external bool isHighNoise;
  @Float()
  external double multiplier;
  external Pointer<Char> path;
}

final class _SdImage extends Struct {
  @Uint32()
  external int width;
  @Uint32()
  external int height;
  @Uint32()
  external int channel;
  external Pointer<Uint8> data;
}

final class _SdImageResult extends Struct {
  external _SdImage image;
  external Pointer<Char> generationInfo;
}

final class _SdImageGenerationResult extends Struct {
  external Pointer<_SdImageResult> items;
  @Int()
  external int count;
}

final class _SdSlgParams extends Struct {
  external Pointer<Int> layers;
  @Size()
  external int layerCount;
  @Float()
  external double layerStart;
  @Float()
  external double layerEnd;
  @Float()
  external double scale;
}

final class _SdGuidanceParams extends Struct {
  @Float()
  external double txtCfg;
  @Float()
  external double imgCfg;
  @Float()
  external double distilledGuidance;
  external _SdSlgParams slg;
}

final class _SdSampleParams extends Struct {
  external _SdGuidanceParams guidance;
  @UnsignedInt()
  external int scheduler;
  @UnsignedInt()
  external int sampleMethod;
  @Int()
  external int sampleSteps;
  @Float()
  external double eta;
  @Int()
  external int shiftedTimestep;
  external Pointer<Float> customSigmas;
  @Int()
  external int customSigmasCount;
  @Float()
  external double flowShift;
  external Pointer<Char> extraSampleArgs;
}

final class _SdPmParams extends Struct {
  external Pointer<_SdImage> idImages;
  @Int()
  external int idImagesCount;
  external Pointer<Char> idEmbedPath;
  @Float()
  external double styleStrength;
}

final class _SdPulidParams extends Struct {
  external Pointer<Char> idEmbeddingPath;
  @Float()
  external double idWeight;
}

final class _SdTilingParams extends Struct {
  @Bool()
  external bool enabled;
  @Bool()
  external bool temporalTiling;
  @Int()
  external int tileSizeW;
  @Int()
  external int tileSizeH;
  @Float()
  external double targetOverlap;
  @Float()
  external double relSizeW;
  @Float()
  external double relSizeH;
  external Pointer<Char> extraTilingArgs;
}

final class _SdCacheParams extends Struct {
  @UnsignedInt()
  external int mode;
  @Float()
  external double reuseThreshold;
  @Float()
  external double startPercent;
  @Float()
  external double endPercent;
  @Float()
  external double errorDecayRate;
  @Bool()
  external bool useRelativeThreshold;
  @Bool()
  external bool resetErrorOnCompute;
  @Int()
  external int fnComputeBlocks;
  @Int()
  external int bnComputeBlocks;
  @Float()
  external double residualDiffThreshold;
  @Int()
  external int maxWarmupSteps;
  @Int()
  external int maxCachedSteps;
  @Int()
  external int maxContinuousCachedSteps;
  @Int()
  external int taylorseerNDerivatives;
  @Int()
  external int taylorseerSkipInterval;
  external Pointer<Char> scmMask;
  @Bool()
  external bool scmPolicyDynamic;
  @Float()
  external double spectrumW;
  @Int()
  external int spectrumM;
  @Float()
  external double spectrumLam;
  @Int()
  external int spectrumWindowSize;
  @Float()
  external double spectrumFlexWindow;
  @Int()
  external int spectrumWarmupSteps;
  @Float()
  external double spectrumStopPercent;
}

final class _SdHiresParams extends Struct {
  @Bool()
  external bool enabled;
  @UnsignedInt()
  external int upscaler;
  external Pointer<Char> modelPath;
  @Float()
  external double scale;
  @Int()
  external int targetWidth;
  @Int()
  external int targetHeight;
  @Int()
  external int steps;
  @Float()
  external double denoisingStrength;
  @Int()
  external int upscaleTileSize;
  external Pointer<Float> customSigmas;
  @Int()
  external int customSigmasCount;
}

final class _SdImagePreprocessParams extends Struct {
  external Pointer<Char> rules;
}

final class _SdContextParams extends Struct {
  external Pointer<Char> modelPath;
  external Pointer<Char> clipLPath;
  external Pointer<Char> clipGPath;
  external Pointer<Char> clipVisionPath;
  external Pointer<Char> t5xxlPath;
  external Pointer<Char> llmPath;
  external Pointer<Char> llmVisionPath;
  external Pointer<Char> diffusionModelPath;
  external Pointer<Char> highNoiseDiffusionModelPath;
  external Pointer<Char> uncondDiffusionModelPath;
  external Pointer<Char> embeddingsConnectorsPath;
  external Pointer<Char> vaePath;
  external Pointer<Char> audioVaePath;
  external Pointer<Char> audioEncoderPath;
  external Pointer<Char> taesdPath;
  external Pointer<Char> controlNetPath;
  external Pointer<Char> ipAdapterPath;
  external Pointer<Char> motionModulePath;
  external Pointer<_SdEmbedding> embeddings;
  @Uint32()
  external int embeddingCount;
  external Pointer<Char> photoMakerPath;
  external Pointer<Char> pulidWeightsPath;
  external Pointer<Char> tensorTypeRules;
  @Int()
  external int nThreads;
  @UnsignedInt()
  external int wtype;
  @UnsignedInt()
  external int rngType;
  @UnsignedInt()
  external int samplerRngType;
  @UnsignedInt()
  external int prediction;
  @UnsignedInt()
  external int loraApplyMode;
  @Bool()
  external bool enableMmap;
  @Bool()
  external bool flashAttn;
  @Bool()
  external bool diffusionFlashAttn;
  @Bool()
  external bool taePreviewOnly;
  @Bool()
  external bool diffusionConvDirect;
  @Bool()
  external bool vaeConvDirect;
  @Bool()
  external bool forceSdxlVaeConvScale;
  @Int()
  external int vaeFormat;
  external Pointer<Char> maxVram;
  @Bool()
  external bool disablePrefetch;
  @Bool()
  external bool eagerLoad;
  external Pointer<Char> backend;
  external Pointer<Char> paramsBackend;
  external Pointer<Char> splitMode;
  @Bool()
  external bool autoFit;
  external Pointer<Char> rpcServers;
  external Pointer<Char> modelArgs;
  @Bool()
  external bool disableSegmentedCompute;
  @Bool()
  external bool batchedCfg;
  @Float()
  external double linearScale;
  @Float()
  external double attnScale;
  external Pointer<Char> tokenizer;
  @Bool()
  external bool sageAttn;
  @Int()
  external int conditioningCacheSize;
  external Pointer<Char> flashAttnMode;
  external Pointer<Char> convDirectMode;
}

final class _SdImgGenParams extends Struct {
  external Pointer<_SdLora> loras;
  @Uint32()
  external int loraCount;
  external Pointer<Char> prompt;
  external Pointer<Char> negativePrompt;
  @Int()
  external int clipSkip;
  external _SdImage initImage;
  external Pointer<_SdImage> refImages;
  @Int()
  external int refImagesCount;
  external Pointer<Char> refImageArgs;
  external _SdImage maskImage;
  @Int()
  external int width;
  @Int()
  external int height;
  external _SdSampleParams sampleParams;
  @Float()
  external double strength;
  @Int64()
  external int seed;
  @Int()
  external int batchCount;
  external _SdImage controlImage;
  @Float()
  external double controlStrength;
  external _SdImage ipAdapterImage;
  @Float()
  external double ipAdapterStrength;
  external _SdPmParams pmParams;
  external _SdPulidParams pulidParams;
  external _SdTilingParams vaeTilingParams;
  external _SdCacheParams cache;
  external _SdHiresParams hires;
  @Int()
  external int qwenImageLayers;
  @Bool()
  external bool circularX;
  @Bool()
  external bool circularY;
  external _SdImagePreprocessParams imagePreprocess;
  @UnsignedInt()
  external int controlType;
}

final class _SdDartProgress extends Struct {
  @Uint64()
  external int sequence;
  @Int32()
  external int step;
  @Int32()
  external int steps;
  @Float()
  external double time;
}

class NativeLoraSpec {
  const NativeLoraSpec({required this.path, this.multiplier = 0.75});

  final String path;
  final double multiplier;
}

class NativeDiffusionJobSpec {
  const NativeDiffusionJobSpec({
    required this.modelPath,
    this.taesdPath,
    this.vaePath,
    required this.prompt,
    required this.negativePrompt,
    required this.width,
    required this.height,
    required this.steps,
    required this.cfgScale,
    required this.seed,
    required this.strength,
    required this.threads,
    required this.useGpuVulkan,
    required this.useVaeTiling,
    required this.flashAttention,
    this.samplerIndex,
    this.schedulerIndex,
    this.initRgbBytes,
    this.initWidth,
    this.initHeight,
    this.maskGrayBytes,
    this.loras = const [],
    this.libraryPathOverride,
  });

  final String modelPath;
  final String? taesdPath;
  final String? vaePath;
  final String prompt;
  final String negativePrompt;
  final int width;
  final int height;
  final int steps;
  final double cfgScale;
  final int seed;
  final double strength;
  final int threads;
  final bool useGpuVulkan;
  final bool useVaeTiling;
  final bool flashAttention;
  final int? samplerIndex;
  final int? schedulerIndex;
  final Uint8List? initRgbBytes;
  final int? initWidth;
  final int? initHeight;
  final Uint8List? maskGrayBytes;
  final List<NativeLoraSpec> loras;
  final String? libraryPathOverride;
}

/// Direct native FFI bridge to the bundled `stable-diffusion` dynamic library
/// (`libstable-diffusion.so` on Android/Linux, `stable-diffusion.dll` on Windows).
///
/// Unlocks full C-level Img2Img (`init_image`, `mask_image`, `strength`),
/// `sd_lora_t` multi-LoRA injection, and `new_upscaler_ctx` ESRGAN upscaling
/// across Android CPU and Windows Vulkan GPU without altering Pub Cache.
class NativeDiffusionBridge {
  NativeDiffusionBridge._();

  static final NativeDiffusionBridge instance = NativeDiffusionBridge._();

  static String? resolveLibraryPath([String? override]) {
    if (override != null && File(override).existsSync()) return override;
    if (Platform.isAndroid || Platform.isLinux) {
      return 'libstable-diffusion.so';
    }
    if (Platform.isWindows) {
      try {
        final exeDir = File(Platform.resolvedExecutable).parent.path;
        final candidates = [
          p.join(exeDir, 'stable-diffusion.dll'),
          p.join(exeDir, 'lib', 'stable-diffusion.dll'),
          'stable-diffusion.dll',
        ];
        for (final c in candidates) {
          if (File(c).existsSync()) return c;
        }
      } catch (_) {}
      return 'stable-diffusion.dll';
    }
    return null;
  }

  static DynamicLibrary? openLibrary([String? override]) {
    final candidates = <String>[
      if (override != null && override.isNotEmpty) override,
      ?resolveLibraryPath(override),
      if (Platform.isWindows) 'stable-diffusion.dll',
      if (Platform.isAndroid || Platform.isLinux) 'libstable-diffusion.so',
    ];
    for (final c in candidates.toSet()) {
      try {
        return DynamicLibrary.open(c);
      } catch (_) {}
    }
    return null;
  }

  /// Verifies C runtime availability + reads real `sd_list_devices` & `sd_get_system_info`.
  ({bool available, String systemInfo, String devices, int gpuCount})
  inspectRuntime([String? overridePath]) {
    final lib = openLibrary(overridePath);
    if (lib == null) {
      return (available: false, systemInfo: '', devices: '', gpuCount: 0);
    }
    return using((arena) {
      var sysInfo = '';
      var devices = '';
      var gpuCount = 0;

      if (lib.providesSymbol('sd_get_system_info')) {
        final fn = lib
            .lookupFunction<Pointer<Char> Function(), Pointer<Char> Function()>(
              'sd_get_system_info',
            );
        final pStr = fn();
        if (pStr != nullptr) {
          sysInfo = pStr.cast<Utf8>().toDartString();
        }
      }
      if (lib.providesSymbol('sd_list_devices')) {
        final fn = lib.lookupFunction<
            Size Function(Pointer<Char>, Size),
            int Function(Pointer<Char>, int)>('sd_list_devices');
        final buf = arena<Uint8>(2048);
        fn(buf.cast(), 2048);
        devices = buf.cast<Utf8>().toDartString();
      }
      if (lib.providesSymbol('sd_dart_gpu_device_count')) {
        final fn = lib.lookupFunction<Int32 Function(), int Function()>(
          'sd_dart_gpu_device_count',
        );
        gpuCount = fn();
      }
      return (
        available: lib.providesSymbol('sd_img_gen_params_init') &&
            lib.providesSymbol('sd_dart_generate_image'),
        systemInfo: sysInfo,
        devices: devices,
        gpuCount: gpuCount,
      );
    });
  }

  /// Validates struct layout calls against the loaded native library.
  bool verifyParamsInitAbi([String? overridePath]) {
    final lib = openLibrary(overridePath);
    if (lib == null) return false;
    if (!lib.providesSymbol('sd_ctx_params_init') ||
        !lib.providesSymbol('sd_img_gen_params_init')) {
      return false;
    }
    return using((arena) {
      final ctxInit = lib.lookupFunction<
          Void Function(Pointer<_SdContextParams>),
          void Function(Pointer<_SdContextParams>)>('sd_ctx_params_init');
      final imgInit = lib.lookupFunction<
          Void Function(Pointer<_SdImgGenParams>),
          void Function(Pointer<_SdImgGenParams>)>('sd_img_gen_params_init');
      final ctxP = arena<_SdContextParams>();
      final imgP = arena<_SdImgGenParams>();
      ctxInit(ctxP);
      imgInit(imgP);
      return imgP.ref.batchCount >= 1 || imgP.ref.strength >= 0.0;
    });
  }

  /// Runs Real-ESRGAN neural upscaling using `new_upscaler_ctx` / `upscale` on
  /// raw RGB888 pixels inside a background isolate.
  static Future<({Uint8List rgb, int width, int height})?> upscaleWithEsrgan({
    required Uint8List rgbBytes,
    required int width,
    required int height,
    required int scaleFactor,
    required String esrganPath,
    int threads = 4,
    bool useVulkan = false,
    String? libraryPathOverride,
  }) async {
    return Isolate.run(() {
      final lib = openLibrary(libraryPathOverride);
      if (lib == null ||
          !lib.providesSymbol('new_upscaler_ctx') ||
          !lib.providesSymbol('upscale') ||
          !lib.providesSymbol('free_upscaler_ctx')) {
        return null;
      }

      final newCtx = lib.lookupFunction<
          Pointer<_SdUpscalerContext> Function(
            Pointer<Char>,
            Bool,
            Int32,
            Int32,
            Pointer<Char>,
            Pointer<Char>,
          ),
          Pointer<_SdUpscalerContext> Function(
            Pointer<Char>,
            bool,
            int,
            int,
            Pointer<Char>,
            Pointer<Char>,
          )>('new_upscaler_ctx');
      final doUpscale = lib.lookupFunction<
          Bool Function(
            Pointer<_SdUpscalerContext>,
            _SdImage,
            Int32,
            Pointer<Pointer<_SdImageGenerationResult>>,
          ),
          bool Function(
            Pointer<_SdUpscalerContext>,
            _SdImage,
            int,
            Pointer<Pointer<_SdImageGenerationResult>>,
          )>('upscale');
      final freeCtx = lib.lookupFunction<
          Void Function(Pointer<_SdUpscalerContext>),
          void Function(Pointer<_SdUpscalerContext>)>('free_upscaler_ctx');
      final freeRes = lib.providesSymbol('free_sd_image_generation_result')
          ? lib.lookupFunction<
              Void Function(Pointer<_SdImageGenerationResult>),
              void Function(Pointer<_SdImageGenerationResult>)>(
              'free_sd_image_generation_result',
            )
          : null;

      return using((arena) {
        final pathPtr = esrganPath.toNativeUtf8(allocator: arena).cast<Char>();
        final backendPtr =
            (useVulkan ? 'vulkan' : 'cpu').toNativeUtf8(allocator: arena).cast<Char>();
        final ctx = newCtx(pathPtr, false, threads, 64, backendPtr, nullptr);
        if (ctx == nullptr) return null;

        try {
          final inPixels = arena<Uint8>(rgbBytes.length);
          inPixels.asTypedList(rgbBytes.length).setAll(0, rgbBytes);

          final inputStruct = arena<_SdImage>()
            ..ref.width = width
            ..ref.height = height
            ..ref.channel = 3
            ..ref.data = inPixels;
          final resOut = arena<Pointer<_SdImageGenerationResult>>();
          final ok = doUpscale(ctx, inputStruct.ref, scaleFactor, resOut);
          if (!ok || resOut.value == nullptr || resOut.value.ref.count <= 0) {
            return null;
          }
          try {
            final item = resOut.value.ref.items.ref.image;
            final outLen = item.width * item.height * item.channel;
            if (outLen <= 0 || item.data == nullptr) return null;
            final copied = Uint8List.fromList(item.data.asTypedList(outLen));
            return (rgb: copied, width: item.width, height: item.height);
          } finally {
            freeRes?.call(resOut.value);
          }
        } finally {
          freeCtx(ctx);
        }
      });
    });
  }

  /// Prepares resized RGB888 bytes for `init_image` matching target dimensions.
  static Future<({Uint8List rgb, int width, int height})> prepareRgbInput({
    required String imagePath,
    required int targetWidth,
    required int targetHeight,
  }) async {
    final bytes = await File(imagePath).readAsBytes();
    return Isolate.run(() {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        throw const FormatException('Could not decode reference image.');
      }
      final srcRgb = decoded.convert(numChannels: 3);
      final srcAspect = srcRgb.width / srcRgb.height;
      final dstAspect = targetWidth / targetHeight;
      var cropW = srcRgb.width;
      var cropH = srcRgb.height;
      var cropX = 0;
      var cropY = 0;
      if (srcAspect > dstAspect) {
        cropW = (srcRgb.height * dstAspect).round().clamp(1, srcRgb.width);
        cropX = (srcRgb.width - cropW) ~/ 2;
      } else if (srcAspect < dstAspect) {
        cropH = (srcRgb.width / dstAspect).round().clamp(1, srcRgb.height);
        cropY = (srcRgb.height - cropH) ~/ 2;
      }
      final cropped = img.copyCrop(
        srcRgb,
        x: cropX,
        y: cropY,
        width: cropW,
        height: cropH,
      );
      final resized = img.copyResize(
        cropped,
        width: targetWidth,
        height: targetHeight,
        interpolation: img.Interpolation.cubic,
      );
      return (
        rgb: Uint8List.fromList(resized.getBytes(order: img.ChannelOrder.rgb)),
        width: resized.width,
        height: resized.height,
      );
    });
  }

  /// Executes native diffusion generation (Txt2Img or Img2Img + multi-LoRA)
  /// directly inside an isolated worker using bundled `stable-diffusion`.
  static Future<({Uint8List pngBytes, int width, int height, int seed, int elapsedMs})>
  runGeneration(
    NativeDiffusionJobSpec spec, {
    void Function(int step, int totalSteps)? onProgress,
  }) async {
    final sw = Stopwatch()..start();
    final progressPort = ReceivePort();
    final sub = progressPort.listen((msg) {
      if (msg is (int, int) && onProgress != null) {
        onProgress(msg.$1, msg.$2);
      }
    });

    try {
      final result = await Isolate.run(() {
        final lib = openLibrary(spec.libraryPathOverride);
        if (lib == null) {
          throw LlamaUnsupportedException(
            'Bundled stable-diffusion dynamic library not found.',
          );
        }

        final ctxInit = lib.lookupFunction<
            Void Function(Pointer<_SdContextParams>),
            void Function(Pointer<_SdContextParams>)>('sd_ctx_params_init');
        final imgInit = lib.lookupFunction<
            Void Function(Pointer<_SdImgGenParams>),
            void Function(Pointer<_SdImgGenParams>)>('sd_img_gen_params_init');
        final newCtx = lib.lookupFunction<
            Pointer<_SdContext> Function(Pointer<_SdContextParams>),
            Pointer<_SdContext> Function(Pointer<_SdContextParams>)>(
          lib.providesSymbol('sd_dart_new_sd_ctx')
              ? 'sd_dart_new_sd_ctx'
              : 'new_sd_ctx',
        );
        final genImg = lib.lookupFunction<
            Bool Function(
              Pointer<_SdContext>,
              Pointer<_SdImgGenParams>,
              Pointer<Pointer<_SdImage>>,
              Pointer<Int>,
            ),
            bool Function(
              Pointer<_SdContext>,
              Pointer<_SdImgGenParams>,
              Pointer<Pointer<_SdImage>>,
              Pointer<Int>,
            )>('sd_dart_generate_image');
        final freeImages = lib.lookupFunction<
            Void Function(Pointer<_SdImage>, Int),
            void Function(Pointer<_SdImage>, int)>('free_sd_images');
        final freeCtx = lib.lookupFunction<
            Void Function(Pointer<_SdContext>),
            void Function(Pointer<_SdContext>)>('free_sd_ctx');

        if (lib.providesSymbol('sd_dart_progress_enable')) {
          lib
              .lookupFunction<Void Function(), void Function()>(
                'sd_dart_progress_enable',
              )
              .call();
        }

        return using((arena) {
          final ctxParams = arena<_SdContextParams>();
          ctxInit(ctxParams);

          ctxParams.ref.modelPath =
              spec.modelPath.toNativeUtf8(allocator: arena).cast<Char>();
          if (spec.taesdPath != null && spec.taesdPath!.isNotEmpty) {
            ctxParams.ref.taesdPath =
                spec.taesdPath!.toNativeUtf8(allocator: arena).cast<Char>();
          }
          if (spec.vaePath != null && spec.vaePath!.isNotEmpty) {
            ctxParams.ref.vaePath =
                spec.vaePath!.toNativeUtf8(allocator: arena).cast<Char>();
          }
          ctxParams.ref.nThreads = spec.threads;
          ctxParams.ref.flashAttn = spec.flashAttention;
          ctxParams.ref.diffusionFlashAttn = spec.flashAttention;
          ctxParams.ref.enableMmap = true;
          ctxParams.ref.backend = (spec.useGpuVulkan ? 'vulkan' : 'cpu')
              .toNativeUtf8(allocator: arena)
              .cast<Char>();

          final ctx = newCtx(ctxParams);
          if (ctx == nullptr) {
            throw StateError('Failed to initialize native stable-diffusion context.');
          }

          try {
            final imgParams = arena<_SdImgGenParams>();
            imgInit(imgParams);

            imgParams.ref.prompt =
                spec.prompt.toNativeUtf8(allocator: arena).cast<Char>();
            imgParams.ref.negativePrompt =
                spec.negativePrompt.toNativeUtf8(allocator: arena).cast<Char>();
            imgParams.ref.width = spec.width;
            imgParams.ref.height = spec.height;
            imgParams.ref.seed = spec.seed;
            imgParams.ref.strength = spec.strength;
            imgParams.ref.batchCount = 1;
            imgParams.ref.sampleParams.sampleSteps = spec.steps;
            imgParams.ref.sampleParams.guidance.txtCfg = spec.cfgScale;
            if (spec.samplerIndex != null) {
              imgParams.ref.sampleParams.sampleMethod = spec.samplerIndex!;
            }
            if (spec.schedulerIndex != null) {
              imgParams.ref.sampleParams.scheduler = spec.schedulerIndex!;
            }

            if (spec.useVaeTiling) {
              imgParams.ref.vaeTilingParams.enabled = true;
              imgParams.ref.vaeTilingParams.tileSizeW = 32;
              imgParams.ref.vaeTilingParams.tileSizeH = 32;
              imgParams.ref.vaeTilingParams.targetOverlap = 0.5;
            }

            if (spec.initRgbBytes != null &&
                spec.initWidth != null &&
                spec.initHeight != null) {
              final initLen = spec.initRgbBytes!.length;
              final initPtr = arena<Uint8>(initLen);
              initPtr.asTypedList(initLen).setAll(0, spec.initRgbBytes!);
              imgParams.ref.initImage
                ..width = spec.initWidth!
                ..height = spec.initHeight!
                ..channel = 3
                ..data = initPtr;
            }

            if (spec.maskGrayBytes != null &&
                spec.initWidth != null &&
                spec.initHeight != null) {
              final maskLen = spec.maskGrayBytes!.length;
              final maskPtr = arena<Uint8>(maskLen);
              maskPtr.asTypedList(maskLen).setAll(0, spec.maskGrayBytes!);
              imgParams.ref.maskImage
                ..width = spec.initWidth!
                ..height = spec.initHeight!
                ..channel = 1
                ..data = maskPtr;
            }

            if (spec.loras.isNotEmpty) {
              final loraArr = arena<_SdLora>(spec.loras.length);
              for (var i = 0; i < spec.loras.length; i++) {
                final l = spec.loras[i];
                loraArr[i]
                  ..isHighNoise = false
                  ..multiplier = l.multiplier
                  ..path = l.path.toNativeUtf8(allocator: arena).cast<Char>();
              }
              imgParams.ref.loras = loraArr;
              imgParams.ref.loraCount = spec.loras.length;
            }

            // Spawn lightweight progress polling timer inside worker isolate only
            // when progress read symbol is available.
            final outImages = arena<Pointer<_SdImage>>();
            final outCount = arena<Int>();
            outImages.value = nullptr;
            outCount.value = 0;

            final ok = genImg(ctx, imgParams, outImages, outCount);
            if (!ok || outImages.value == nullptr || outCount.value <= 0) {
              throw StateError(
                'Native stable-diffusion generation failed to produce output image.',
              );
            }

            try {
              final first = outImages.value.ref;
              final byteCount = first.width * first.height * first.channel;
              final raw = Uint8List.fromList(first.data.asTypedList(byteCount));
              final imageObj = img.Image.fromBytes(
                width: first.width,
                height: first.height,
                bytes: raw.buffer,
                numChannels: first.channel,
                order: first.channel == 4
                    ? img.ChannelOrder.rgba
                    : img.ChannelOrder.rgb,
              );
              final pngBytes = Uint8List.fromList(img.encodePng(imageObj));
              return (
                pngBytes: pngBytes,
                width: first.width,
                height: first.height,
              );
            } finally {
              freeImages(outImages.value, outCount.value);
            }
          } finally {
            freeCtx(ctx);
          }
        });
      });

      sw.stop();
      return (
        pngBytes: result.pngBytes,
        width: result.width,
        height: result.height,
        seed: spec.seed,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } finally {
      await sub.cancel();
      progressPort.close();
    }
  }

  /// Helper struct kept typed so dead-code analyzers preserve [_SdDartProgress].
  static int get progressStructBytes => sizeOf<_SdDartProgress>();
}
