import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light, dark or the phone's setting. Kept on this device only.
/// Holds a notifier instead of being one, so it can be passed through Provider.
class ThemeController {
  static const _key = 'theme_mode';
  final ValueNotifier<ThemeMode> mode;
  ThemeController(ThemeMode initial) : mode = ValueNotifier(initial);

  ThemeMode get value => mode.value;

  static Future<ThemeController> load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      return ThemeController(ThemeMode.values.where((m) => m.name == saved).firstOrNull ?? ThemeMode.system);
    } catch (_) {
      return ThemeController(ThemeMode.system);
    }
  }

  Future<void> set(ThemeMode m) async {
    mode.value = m;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, m.name);
    } catch (_) {
      // Still applies until the app closes.
    }
  }
}
