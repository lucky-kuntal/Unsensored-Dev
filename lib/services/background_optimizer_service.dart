import 'dart:io';

import 'package:disable_battery_optimization/disable_battery_optimization.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import '../design/design.dart';

/// Checks and prompts the user to disable battery optimization on Android.
/// This is critical on Samsung and other aggressive OEMs that kill background apps.
class BackgroundOptimizerService {
  static const _promptedKey = 'battery_opt_prompted';

  static Future<void> checkAndPrompt(BuildContext context) async {
    if (!Platform.isAndroid) return;

    try {
      final box = Hive.box('settings');

      final isDisabled =
          await DisableBatteryOptimization.isBatteryOptimizationDisabled;
      if (isDisabled == true) return;

      final alreadyPrompted =
          box.get(_promptedKey, defaultValue: false) as bool;
      if (alreadyPrompted) return;

      await box.put(_promptedKey, true);
      if (!context.mounted) return;

      final shouldOpen = await showGlassAlert<bool>(
        context: context,
        barrierDismissible: false,
        title: 'Allow Background Activity?',
        message:
            'Disabling battery optimization keeps model downloads, local inference, and the OpenAI server running smoothly.',
        actions: [
          const GlassAlertAction(label: 'Later', value: false),
          const GlassAlertAction(
            label: 'Settings',
            value: true,
            isDefault: true,
          ),
        ],
      );

      if (shouldOpen == true) {
        await DisableBatteryOptimization
            .showDisableBatteryOptimizationSettings();
      }
    } catch (e) {
      debugPrint('BackgroundOptimizerService error: $e');
    }
  }

  static Future<void> openBatterySettings() async {
    if (!Platform.isAndroid) return;
    try {
      await DisableBatteryOptimization
          .showDisableBatteryOptimizationSettings();
    } catch (e) {
      debugPrint('BackgroundOptimizerService.openBatterySettings error: $e');
    }
  }

  static Future<bool> isOptimizationDisabled() async {
    if (!Platform.isAndroid) return true;
    try {
      return await DisableBatteryOptimization
              .isBatteryOptimizationDisabled ??
          false;
    } catch (_) {
      return false;
    }
  }
}
