import 'package:flutter/material.dart';
import 'package:pilitube/core/constants.dart';

/// 应用主题：浅色 / 深色两套，以 B 站粉为种子色的 Material 3 风格
class AppTheme {
  AppTheme._();

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final background = isDark ? kDarkBackground : kLightBackground;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: kBrandPink,
      brightness: brightness,
    ).copyWith(surface: background);
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      splashFactory: InkRipple.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
      ),
    );
  }
}
