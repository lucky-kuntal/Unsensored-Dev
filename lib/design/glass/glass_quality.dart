import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// How much "glass" the UI draws.
///
/// * [liquid]      – full recipe: backdrop blur + saturation, tint, specular
///                   rim and outer shadow.
/// * [performance] – lighter blur, no saturation pass. Cheaper on the GPU.
/// * [off]         – no backdrop sampling at all: solid fill + hairline.
enum GlassQuality { liquid, performance, off }

extension GlassQualityLabel on GlassQuality {
  String get label => switch (this) {
        GlassQuality.liquid => 'Liquid',
        GlassQuality.performance => 'Performance',
        GlassQuality.off => 'Off',
      };
}

/// Appearance preferences for the glass UI, persisted in the Hive
/// `settings` box.
class GlassController extends GetxController {
  static const _qualityKey = 'glassQuality';
  static const _reduceMotionKey = 'reduceMotion';

  final quality = GlassQuality.liquid.obs;
  final reduceMotion = false.obs;

  /// Set while the LLM is generating. Liquid glass then drops to the
  /// performance recipe so the GPU stays free for inference.
  final busy = false.obs;

  Box? get _box => Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

  @override
  void onInit() {
    super.onInit();
    final box = _box;
    if (box != null) {
      final stored = box.get(_qualityKey) as String?;
      quality.value = GlassQuality.values.firstWhere(
        (q) => q.name == stored,
        orElse: () => GlassQuality.liquid,
      );
      reduceMotion.value = box.get(_reduceMotionKey, defaultValue: false);
    }
  }

  void setQuality(GlassQuality q) {
    quality.value = q;
    _box?.put(_qualityKey, q.name);
  }

  void setReduceMotion(bool v) {
    reduceMotion.value = v;
    _box?.put(_reduceMotionKey, v);
  }

  /// Quality actually used for drawing right now.
  GlassQuality get effective {
    final q = quality.value;
    if (q == GlassQuality.liquid && busy.value) return GlassQuality.performance;
    return q;
  }

  /// Safe accessor usable from any widget (falls back to defaults in tests).
  static GlassController? get maybe =>
      Get.isRegistered<GlassController>() ? Get.find<GlassController>() : null;

  /// Whether animations should be reduced (app setting or OS setting).
  static bool motionReduced(BuildContext context) {
    final os = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return os || (maybe?.reduceMotion.value ?? false);
  }
}
