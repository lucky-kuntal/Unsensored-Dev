import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:portable_ai_flutter/features/studio/image_aspect_presets.dart';
import 'package:portable_ai_flutter/features/studio/image_enhance_service.dart';
import 'package:portable_ai_flutter/platform/native_diffusion_bridge.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

void main() {
  test('NativeDiffusionBridge verifies C ABI struct initialization against bundled stable-diffusion.dll when present', () {
    if (!Platform.isWindows) return;

    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    final cachedDll = p.join(
      localAppData,
      'Pub',
      'Cache',
      'hosted',
      'pub.dev',
      'llamadart-0.23.1',
      '.dart_tool',
      'llamadart',
      'stable_diffusion',
      '0.4.0-1',
      'windows-x64-vulkan',
      'stable-diffusion.dll',
    );
    if (!File(cachedDll).existsSync()) {
      return;
    }

    final runtime = NativeDiffusionBridge.instance.inspectRuntime(cachedDll);
    expect(runtime.available, isTrue);
    expect(
      NativeDiffusionBridge.instance.verifyParamsInitAbi(cachedDll),
      isTrue,
    );
    expect(NativeDiffusionBridge.progressStructBytes, 24);
    // ignore: avoid_print
    print(
      'NativeDiffusionDLL OK gpuCount=${runtime.gpuCount} '
      'devices="${runtime.devices.replaceAll('\n', ' | ')}"',
    );
  });

  test('ImageAspectPresets resolves crisp multiples of 64 and ImageEnhanceService executes real local sharpen + resize', () async {
    final p916 = ImageAspectPresets.byId('9:16').resolveDimensions(maxDimension: 768);
    expect(p916.$1 % 64, 0);
    expect(p916.$2 % 64, 0);
    expect(p916.$2, 768);

    final tmp = await Directory.systemTemp.createTemp('undev_enh_test_');
    try {
      final src = img.Image(width: 128, height: 128);
      for (var y = 0; y < 128; y++) {
        for (var x = 0; x < 128; x++) {
          src.setPixelRgb(x, y, x * 2, y * 2, ((x + y) ~/ 2) * 2);
        }
      }
      final srcPath = p.join(tmp.path, 'sample.png');
      await File(srcPath).writeAsBytes(img.encodePng(src));

      final res = await ImageEnhanceService.enhanceFile(
        inputPath: srcPath,
        outputDir: tmp.path,
        options: const ImageEnhanceOptions(
          scaleFactor: 2,
          sharpenAmount: 0.4,
          denoiseSmoothing: 0.1,
          contrastBoost: 1.05,
        ),
      );
      expect(res.sourceWidth, 128);
      expect(res.outputWidth, 256);
      expect(res.outputHeight, 256);
      expect(res.usedNeuralEsrgan, isFalse);
      expect(File(res.outputPath).existsSync(), isTrue);
    } finally {
      await tmp.delete(recursive: true);
    }
  });
}
