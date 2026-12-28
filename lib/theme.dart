import 'package:flutter/material.dart';

class AppColors {
  const AppColors({
    required this.background,
    required this.field,
    required this.incoming,
    required this.text,
    required this.secondary,
    required this.divider,
  });

  static const Color accent = Color(0xFF2F6BFF);
  static const Color bubbleTop = Color(0xFF4B86FF);
  static const Color bubbleBottom = Color(0xFF2359F0);
  static const Color danger = Color(0xFFE5383B);

  final Color background;
  final Color field;
  final Color incoming;
  final Color text;
  final Color secondary;
  final Color divider;

  static const AppColors light = AppColors(
    background: Color(0xFFFFFFFF),
    field: Color(0xFFF0F1F5),
    incoming: Color(0xFFE8E9EE),
    text: Color(0xFF111318),
    secondary: Color(0xFF6E7280),
    divider: Color(0xFFE2E4EA),
  );

  static const AppColors dark = AppColors(
    background: Color(0xFF000000),
    field: Color(0xFF1B1C21),
    incoming: Color(0xFF27282E),
    text: Color(0xFFF4F5F8),
    secondary: Color(0xFF9A9EAB),
    divider: Color(0xFF26272D),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ThemeData buildTheme(Brightness brightness) {
  final colors =
      brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.accent,
      brightness: brightness,
      primary: AppColors.accent,
      onPrimary: Colors.white,
      surface: colors.background,
      onSurface: colors.text,
    ),
    scaffoldBackgroundColor: colors.background,
    splashFactory: NoSplash.splashFactory,
  );
}
