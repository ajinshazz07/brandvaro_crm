import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A language the web app offers (same list, same codes).
class LanguageOption {
  final String code, label, nativeLabel;
  final bool beta;
  const LanguageOption(this.code, this.label, this.nativeLabel, {this.beta = false});

  String get display => label == nativeLabel ? label : '$label / $nativeLabel';
}

/// The app language, like the web's LanguageContext: English text is the key,
/// translations come from the web's own locale files (assets/i18n), and any
/// text without a translation stays English. The choice is kept on this phone
/// for each person, as the web keeps it in the browser.
class AppLanguage {
  static const options = [
    LanguageOption('en', 'English', 'English'),
    LanguageOption('ml', 'Malayalam', 'മലയാളം'),
    LanguageOption('ar', 'Arabic', 'العربية'),
    LanguageOption('sw', 'Swahili', 'Kiswahili', beta: true),
    LanguageOption('hi', 'Hindi', 'हिन्दी', beta: true),
    LanguageOption('ta', 'Tamil', 'தமிழ்', beta: true),
  ];
  static const _rtl = {'ar'};
  static const _key = 'bv_app_language';

  /// The current language code. The app rebuilds when it changes.
  static final code = ValueNotifier<String>('en');
  static Map<String, String> _strings = const {};

  static String normalize(String? c) => options.any((o) => o.code == c) ? c! : 'en';
  static bool get isRtl => _rtl.contains(code.value);
  static LanguageOption get current => options.firstWhere((o) => o.code == code.value);

  /// The translation of [english], or [english] itself.
  static String tr(String english) => _strings[english] ?? english;

  /// At start-up: the language last chosen on this phone.
  static Future<void> loadDevice() async {
    final prefs = await SharedPreferences.getInstance();
    await _apply(prefs.getString(_key));
  }

  /// After sign-in: this person's own choice, if they made one on this phone.
  static Future<void> loadFor(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final mine = prefs.getString('$_key:$userId');
    if (mine != null) await _apply(mine);
  }

  static Future<void> set(String c, {String? userId}) async {
    final next = normalize(c);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, next);
    if (userId != null) await prefs.setString('$_key:$userId', next);
    await _apply(next);
  }

  static Future<void> _apply(String? c) async {
    final next = normalize(c);
    _strings = await _load(next);
    code.value = next;
  }

  static Future<Map<String, String>> _load(String c) async {
    try {
      final raw = await rootBundle.loadString('assets/i18n/$c.json');
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return const {}; // missing file: English
    }
  }
}

/// Short form used in widgets: `Text(tr('Settings'))`.
String tr(String english) => AppLanguage.tr(english);
