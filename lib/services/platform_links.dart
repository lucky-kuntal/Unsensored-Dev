import 'dart:io';

import 'package:flutter/services.dart';

/// Tiny native bridge for opening external URLs without extra pub packages.
class PlatformLinks {
  PlatformLinks._();

  static const _channel = MethodChannel('com.portableai.unsensored_dev/platform');

  /// Opens [url] in the system browser. Falls back to copying to clipboard and
  /// returns false if launching an external viewer is unavailable.
  static Future<bool> openUrl(String url) async {
    try {
      if (Platform.isAndroid) {
        final ok = await _channel.invokeMethod<bool>('openUrl', {'url': url});
        if (ok == true) return true;
      }
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: url));
    return false;
  }
}
