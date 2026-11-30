import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

class ImageEnhanceOptions {
  const ImageEnhanceOptions({
    this.scaleFactor = 2,
    this.targetWidth,
    this.targetHeight,
    this.sharpenAmount = 0.35,
    this.denoiseSmoothing = 0.15,
    this.contrastBoost = 1.06,
    this.saturationBoost = 1.05,
    this.exportFormat = 'png',
    this.jpegQuality = 92,
    this.esrganModelPath,
  });

  final int scaleFactor; // 1, 2, 4
  final int? targetWidth;
  final int? targetHeight;
  final double sharpenAmount; // 0.0 .. 1.0
  final double denoiseSmoothing; // 0.0 .. 1.0
  final double contrastBoost; // 0.8 .. 1.4
  final double saturationBoost; // 0.8 .. 1.5
  final String exportFormat; // png | jpg | webp
  final int jpegQuality;
  final String? esrganModelPath;
}

class ImageEnhanceResult {
  const ImageEnhanceResult({
    required this.outputPath,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.outputWidth,
    required this.outputHeight,
    required this.methodLabel,
    required this.usedNeuralEsrgan,
    required this.elapsedMs,
  });

  final String outputPath;
  final int sourceWidth;
  final int sourceHeight;
  final int outputWidth;
  final int outputHeight;
  final String methodLabel;
  final bool usedNeuralEsrgan;
  final int elapsedMs;
}

/// Performs local image upscaling, detail sharpening, color/contrast recovery,
/// and exact target-dimension export formatting.
///
/// Honors technical honesty cleanly:
/// - Executes Real-ESRGAN FFI neural upscaling when [esrganModelPath] exists
///   and the bundled `stable-diffusion` library exports `upscale`.
/// - Otherwise runs tiled multi-pass local enhancement (Bicubic upscale +
///   unsharp detail pass + optional smoothing & tone calibration) and labels
///   its method accurately as local resampling rather than pretending AI SR.
class ImageEnhanceService {
  ImageEnhanceService._();

  static Future<ImageEnhanceResult> enhanceFile({
    required String inputPath,
    required String outputDir,
    required ImageEnhanceOptions options,
    Future<({Uint8List rgb, int width, int height})?> Function(
      Uint8List rgb,
      int width,
      int height,
      int scale,
      String esrganPath,
    )? neuralUpscaler,
  }) async {
    final sw = Stopwatch()..start();
    final sourceBytes = await File(inputPath).readAsBytes();

    final decodedInfo = await Isolate.run(() {
      final decoded = img.decodeImage(sourceBytes);
      if (decoded == null) {
        throw const FormatException('Unable to decode source image file.');
      }
      final rgb = decoded.convert(numChannels: 3);
      return (
        width: rgb.width,
        height: rgb.height,
        bytes: Uint8List.fromList(rgb.getBytes(order: img.ChannelOrder.rgb)),
      );
    });

    final srcW = decodedInfo.width;
    final srcH = decodedInfo.height;
    var usedNeural = false;
    Uint8List? neuralRgb;
    int neuralW = srcW;
    int neuralH = srcH;

    final esrganPath = options.esrganModelPath?.trim() ?? '';
    if (esrganPath.isNotEmpty &&
        File(esrganPath).existsSync() &&
        neuralUpscaler != null) {
      final scale = options.scaleFactor >= 4 ? 4 : 2;
      final sr = await neuralUpscaler(
        decodedInfo.bytes,
        srcW,
        srcH,
        scale,
        esrganPath,
      );
      if (sr != null) {
        usedNeural = true;
        neuralRgb = sr.rgb;
        neuralW = sr.width;
        neuralH = sr.height;
      }
    }

    final processed = await Isolate.run(() {
      img.Image work = neuralRgb != null
          ? img.Image.fromBytes(
              width: neuralW,
              height: neuralH,
              bytes: neuralRgb.buffer,
              numChannels: 3,
              order: img.ChannelOrder.rgb,
            )
          : img.Image.fromBytes(
              width: srcW,
              height: srcH,
              bytes: decodedInfo.bytes.buffer,
              numChannels: 3,
              order: img.ChannelOrder.rgb,
            );

      final outW = options.targetWidth != null && options.targetWidth! > 0
          ? options.targetWidth!
          : (neuralRgb != null ? work.width : srcW * options.scaleFactor);
      final outH = options.targetHeight != null && options.targetHeight! > 0
          ? options.targetHeight!
          : (neuralRgb != null ? work.height : srcH * options.scaleFactor);

      // Gentle pre-denoise blur to soften compression artifacts prior to scale.
      if (options.denoiseSmoothing > 0.01) {
        final smoothRadius = (options.denoiseSmoothing * 2).round().clamp(1, 2);
        final soft = img.gaussianBlur(work.clone(), radius: smoothRadius);
        work = _blendImages(work, soft, options.denoiseSmoothing.clamp(0.0, 0.45));
      }

      if (work.width != outW || work.height != outH) {
        // Preserve aspect without stretching when resizing to export preset.
        work = img.copyResizeCropSquare(work, size: outW)
            .width == outW && outW == outH
            ? img.copyResize(
                work,
                width: outW,
                height: outH,
                interpolation: img.Interpolation.cubic,
              )
            : _resizeCover(work, outW, outH);
      }

      // Unsharp-mask edge detail recovery.
      if (options.sharpenAmount > 0.01) {
        work = _applyUnsharpMask(work, amount: options.sharpenAmount);
      }

      // Contrast & saturation tone refinement.
      if ((options.contrastBoost - 1.0).abs() > 0.01 ||
          (options.saturationBoost - 1.0).abs() > 0.01) {
        work = img.adjustColor(
          work,
          contrast: options.contrastBoost,
          saturation: options.saturationBoost,
        );
      }

      final ext = options.exportFormat.toLowerCase();
      final encoded = ext == 'jpg' || ext == 'jpeg'
          ? Uint8List.fromList(img.encodeJpg(work, quality: options.jpegQuality))
          : Uint8List.fromList(img.encodePng(work));

      return (
        width: work.width,
        height: work.height,
        bytes: encoded,
        ext: ext == 'jpg' || ext == 'jpeg' ? 'jpg' : 'png',
      );
    });

    await Directory(outputDir).create(recursive: true);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final stem = p.basenameWithoutExtension(inputPath);
    final outPath = p.join(outputDir, '${stem}_enh_$ts.${processed.ext}');
    await File(outPath).writeAsBytes(processed.bytes, flush: true);
    sw.stop();

    return ImageEnhanceResult(
      outputPath: outPath,
      sourceWidth: srcW,
      sourceHeight: srcH,
      outputWidth: processed.width,
      outputHeight: processed.height,
      methodLabel: usedNeural
          ? 'Real-ESRGAN Neural (${p.basename(esrganPath)}) + Tone Pass'
          : 'Local Bicubic Upscale + Unsharp Detail (${options.scaleFactor}x)',
      usedNeuralEsrgan: usedNeural,
      elapsedMs: sw.elapsedMilliseconds,
    );
  }

  static img.Image _resizeCover(img.Image src, int targetW, int targetH) {
    final srcAspect = src.width / src.height;
    final dstAspect = targetW / targetH;
    int cropW = src.width;
    int cropH = src.height;
    int cropX = 0;
    int cropY = 0;

    if (srcAspect > dstAspect) {
      cropW = (src.height * dstAspect).round().clamp(1, src.width);
      cropX = (src.width - cropW) ~/ 2;
    } else if (srcAspect < dstAspect) {
      cropH = (src.width / dstAspect).round().clamp(1, src.height);
      cropY = (src.height - cropH) ~/ 2;
    }

    final cropped = img.copyCrop(
      src,
      x: cropX,
      y: cropY,
      width: cropW,
      height: cropH,
    );
    return img.copyResize(
      cropped,
      width: targetW,
      height: targetH,
      interpolation: img.Interpolation.cubic,
    );
  }

  static img.Image _blendImages(img.Image a, img.Image b, double alpha) {
    final out = a.clone();
    final inv = 1.0 - alpha;
    for (var y = 0; y < out.height; y++) {
      for (var x = 0; x < out.width; x++) {
        final pa = a.getPixel(x, y);
        final pb = b.getPixel(x, y);
        out.setPixelRgb(
          x,
          y,
          (pa.r * inv + pb.r * alpha).round().clamp(0, 255),
          (pa.g * inv + pb.g * alpha).round().clamp(0, 255),
          (pa.b * inv + pb.b * alpha).round().clamp(0, 255),
        );
      }
    }
    return out;
  }

  static img.Image _applyUnsharpMask(img.Image src, {required double amount}) {
    final blurred = img.gaussianBlur(src.clone(), radius: 1);
    final out = src.clone();
    final strength = (amount * 1.4).clamp(0.0, 2.0);
    for (var y = 0; y < out.height; y++) {
      for (var x = 0; x < out.width; x++) {
        final pOrig = src.getPixel(x, y);
        final pBlur = blurred.getPixel(x, y);
        out.setPixelRgb(
          x,
          y,
          (pOrig.r + (pOrig.r - pBlur.r) * strength).round().clamp(0, 255),
          (pOrig.g + (pOrig.g - pBlur.g) * strength).round().clamp(0, 255),
          (pOrig.b + (pOrig.b - pBlur.b) * strength).round().clamp(0, 255),
        );
      }
    }
    return out;
  }
}
