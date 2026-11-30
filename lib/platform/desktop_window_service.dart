import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';

import '../services/chat_storage_service.dart';
import 'windows_native_bridge.dart';

/// Persists desktop window position, dimensions, and maximized state across
/// launches and provides clean window actions for the custom desktop bar.
class DesktopWindowService extends GetxService {
  Timer? _syncTimer;

  Future<DesktopWindowService> init() async {
    if (!Platform.isWindows) return this;
    restoreWindowBounds();
    _syncTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => saveWindowBounds(),
    );
    return this;
  }

  void restoreWindowBounds() {
    if (!Platform.isWindows) return;
    try {
      final storage = Get.find<ChatStorageService>();
      final raw = storage.windowBoundsJson;
      if (raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final w = (map['width'] as num?)?.toInt() ?? 0;
      final h = (map['height'] as num?)?.toInt() ?? 0;
      final left = (map['left'] as num?)?.toInt() ?? 0;
      final top = (map['top'] as num?)?.toInt() ?? 0;
      final max = map['maximized'] == true;
      if (w >= 960 && h >= 640 && left > -3200 && top > -3200) {
        WindowsNativeBridge.instance.applyWindowBounds(
          WindowsWindowRect(
            left: left,
            top: top,
            width: w,
            height: h,
            isMaximized: max,
          ),
        );
      }
    } catch (_) {}
  }

  void saveWindowBounds() {
    if (!Platform.isWindows) return;
    try {
      final rect = WindowsNativeBridge.instance.getWindowBounds();
      if (rect == null || rect.width < 400 || rect.height < 300) return;
      final storage = Get.find<ChatStorageService>();
      storage.windowBoundsJson = jsonEncode({
        'left': rect.left,
        'top': rect.top,
        'width': rect.width,
        'height': rect.height,
        'maximized': rect.isMaximized,
      });
    } catch (_) {}
  }

  void minimize() => WindowsNativeBridge.instance.minimizeWindow();
  void toggleMaximize() => WindowsNativeBridge.instance.toggleMaximizeWindow();
  void close() {
    saveWindowBounds();
    WindowsNativeBridge.instance.closeWindow();
  }

  void flashAttentionIfBackground() {
    if (Platform.isWindows) {
      WindowsNativeBridge.instance.flashTaskbarAttention(count: 2);
    }
  }

  @override
  void onClose() {
    _syncTimer?.cancel();
    saveWindowBounds();
    super.onClose();
  }
}
