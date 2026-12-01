import 'package:flutter/material.dart';

/// Brandvaro colours, copied from the web CSS and the Figma variables.
/// `*Text` tones are darkened in light mode so small text stays readable.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color page, card, secondary, border, borderStrong, text, muted;
  final Color gold, goldText, success, successText, warning, warningText, danger, dangerText;

  const AppColors({
    required this.page, required this.card, required this.secondary, required this.border,
    required this.borderStrong, required this.text, required this.muted,
    required this.gold, required this.goldText, required this.success, required this.successText,
    required this.warning, required this.warningText, required this.danger, required this.dangerText,
  });

  static const onGold = Color(0xFF0F0F0F);

  static const dark = AppColors(
    page: Color(0xFF0D0D0D), card: Color(0xFF141414), secondary: Color(0xFF1F1F1F),
    border: Color(0xFF322F29), borderStrong: Color(0xFF4A4538), text: Color(0xFFF8F6F2), muted: Color(0xFFADA89F),
    gold: Color(0xFFE1B137), goldText: Color(0xFFE1B137), success: Color(0xFF28BD5F), successText: Color(0xFF28BD5F),
    warning: Color(0xFFF69E23), warningText: Color(0xFFF69E23), danger: Color(0xFFE23636), dangerText: Color(0xFFF05252),
  );

  static const light = AppColors(
    page: Color(0xFFFBFAF8), card: Color(0xFFFFFFFF), secondary: Color(0xFFF3F1ED),
    border: Color(0xFFE3E1DE), borderStrong: Color(0xFFCFCABF), text: Color(0xFF1A1A1A), muted: Color(0xFF666666),
    gold: Color(0xFFC8981E), goldText: Color(0xFF8A6508), success: Color(0xFF28BD5F), successText: Color(0xFF1B7F40),
    warning: Color(0xFFF69E23), warningText: Color(0xFF945600), danger: Color(0xFFE23636), dangerText: Color(0xFFC51F2F),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => other == null || t < 0.5 ? this : other;
}

extension AppColorsX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

class AppTheme {
  static ThemeData dark() => _build(AppColors.dark, Brightness.dark);
  static ThemeData light() => _build(AppColors.light, Brightness.light);

  static ThemeData _build(AppColors c, Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: c.gold, brightness: b).copyWith(
      primary: c.gold, onPrimary: AppColors.onGold, surface: c.page, onSurface: c.text,
      onSurfaceVariant: c.muted, outline: c.borderStrong, outlineVariant: c.border, error: c.dangerText,
      surfaceContainerLow: c.card, surfaceContainer: c.card, surfaceContainerHigh: c.card,
      surfaceContainerHighest: c.secondary, secondaryContainer: c.gold.withValues(alpha: 0.18), onSecondaryContainer: c.goldText,
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    final base = ThemeData(useMaterial3: true, brightness: b, colorScheme: scheme, fontFamily: 'Inter', scaffoldBackgroundColor: c.page);
    return base.copyWith(
      extensions: [c],
      appBarTheme: AppBarTheme(backgroundColor: c.page, foregroundColor: c.text, surfaceTintColor: Colors.transparent),
      cardTheme: CardThemeData(color: c.card, elevation: 0, shape: shape.copyWith(side: BorderSide(color: c.border))),
      dividerTheme: DividerThemeData(color: c.border),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: shape, minimumSize: const Size(48, 48))),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            shape: shape, minimumSize: const Size(48, 48), foregroundColor: c.text, side: BorderSide(color: c.borderStrong)),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: c.goldText)),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: c.card, surfaceTintColor: Colors.transparent),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
            (s) => IconThemeData(color: s.contains(WidgetState.selected) ? c.goldText : c.muted)),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w500,
            color: s.contains(WidgetState.selected) ? c.goldText : c.muted)),
      ),
    );
  }
}
