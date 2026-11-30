import 'dart:math' as math;

class AspectRatioOption {
  const AspectRatioOption({
    required this.id,
    required this.label,
    required this.ratioW,
    required this.ratioH,
    this.isCustom = false,
  });

  final String id;
  final String label;
  final double ratioW;
  final double ratioH;
  final bool isCustom;

  /// Resolves dimensions clamped inside [maxDimension], snapped to multiples of 64.
  (int width, int height) resolveDimensions({
    int maxDimension = 512,
    int? customWidth,
    int? customHeight,
  }) {
    if (isCustom && customWidth != null && customHeight != null) {
      return (
        snapTo64(customWidth, maxDim: math.max(maxDimension, 256)),
        snapTo64(customHeight, maxDim: math.max(maxDimension, 256)),
      );
    }

    final safeMax = math.max(256, maxDimension);
    final aspect = ratioW / math.max(0.01, ratioH);
    int w;
    int h;
    if (aspect >= 1.0) {
      w = safeMax;
      h = (safeMax / aspect).round();
    } else {
      h = safeMax;
      w = (safeMax * aspect).round();
    }
    return (snapTo64(w, maxDim: safeMax), snapTo64(h, maxDim: safeMax));
  }

  static int snapTo64(int value, {int maxDim = 1536}) {
    final clamped = value.clamp(256, maxDim);
    return ((clamped + 32) ~/ 64 * 64).clamp(256, maxDim);
  }
}

class ImageExportPreset {
  const ImageExportPreset({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.targetWidth,
    required this.targetHeight,
    required this.nativeRatioId,
    this.format = 'png',
    this.jpegQuality = 92,
  });

  final String id;
  final String label;
  final String subtitle;
  final int targetWidth;
  final int targetHeight;
  final String nativeRatioId;
  final String format; // png | jpg | webp
  final int jpegQuality;
}

class ImageAspectPresets {
  ImageAspectPresets._();

  static const List<AspectRatioOption> allRatios = [
    AspectRatioOption(id: '1:1', label: '1:1', ratioW: 1, ratioH: 1),
    AspectRatioOption(id: '4:5', label: '4:5', ratioW: 4, ratioH: 5),
    AspectRatioOption(id: '5:4', label: '5:4', ratioW: 5, ratioH: 4),
    AspectRatioOption(id: '3:4', label: '3:4', ratioW: 3, ratioH: 4),
    AspectRatioOption(id: '4:3', label: '4:3', ratioW: 4, ratioH: 3),
    AspectRatioOption(id: '2:3', label: '2:3', ratioW: 2, ratioH: 3),
    AspectRatioOption(id: '3:2', label: '3:2', ratioW: 3, ratioH: 2),
    AspectRatioOption(id: '9:16', label: '9:16', ratioW: 9, ratioH: 16),
    AspectRatioOption(id: '16:9', label: '16:9', ratioW: 16, ratioH: 9),
    AspectRatioOption(id: '21:9', label: '21:9', ratioW: 21, ratioH: 9),
    AspectRatioOption(
      id: 'custom',
      label: 'Custom',
      ratioW: 1,
      ratioH: 1,
      isCustom: true,
    ),
  ];

  static const List<ImageExportPreset> exportPresets = [
    ImageExportPreset(
      id: 'native',
      label: 'Native Raw',
      subtitle: 'Exact diffusion output',
      targetWidth: 0,
      targetHeight: 0,
      nativeRatioId: '1:1',
    ),
    ImageExportPreset(
      id: 'ig_square',
      label: 'Instagram 1:1',
      subtitle: '1080×1080 PNG',
      targetWidth: 1080,
      targetHeight: 1080,
      nativeRatioId: '1:1',
    ),
    ImageExportPreset(
      id: 'ig_portrait',
      label: 'Instagram 4:5',
      subtitle: '1080×1350 PNG',
      targetWidth: 1080,
      targetHeight: 1350,
      nativeRatioId: '4:5',
    ),
    ImageExportPreset(
      id: 'reels_story',
      label: 'Reels / Story',
      subtitle: '1080×1920 PNG',
      targetWidth: 1080,
      targetHeight: 1920,
      nativeRatioId: '9:16',
    ),
    ImageExportPreset(
      id: 'hd_wallpaper',
      label: 'FHD Desktop',
      subtitle: '1920×1080 PNG',
      targetWidth: 1920,
      targetHeight: 1080,
      nativeRatioId: '16:9',
    ),
    ImageExportPreset(
      id: 'studio_2k',
      label: 'Studio 2048px',
      subtitle: '2048×2048 Upscaled',
      targetWidth: 2048,
      targetHeight: 2048,
      nativeRatioId: '1:1',
    ),
  ];

  static AspectRatioOption byId(String id) {
    return allRatios.firstWhere(
      (r) => r.id == id,
      orElse: () => allRatios.first,
    );
  }

  static ImageExportPreset exportById(String id) {
    return exportPresets.firstWhere(
      (p) => p.id == id,
      orElse: () => exportPresets.first,
    );
  }
}
