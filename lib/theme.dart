import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// A colour for buttons, links and your own bubbles. White text is readable on
/// all of them.
class Accent {
  const Accent(this.name, this.main, this.top, this.bottom);

  final String name;
  final Color main;

  /// Top and bottom colour of your own bubbles.
  final Color top;
  final Color bottom;

  static const all = [
    Accent(
        'Ping blue', Color(0xFF2F6BFF), Color(0xFF4B86FF), Color(0xFF2359F0)),
    Accent('Violet', Color(0xFF7A4DF3), Color(0xFF8A62F7), Color(0xFF6236D9)),
    Accent('Pink', Color(0xFFD6296B), Color(0xFFE0457F), Color(0xFFB91D5A)),
    Accent('Red', Color(0xFFD4303A), Color(0xFFDD4A52), Color(0xFFB5212B)),
    Accent('Orange', Color(0xFFC2500F), Color(0xFFCB5F1F), Color(0xFFA5420A)),
    Accent('Green', Color(0xFF1B8549), Color(0xFF27884F), Color(0xFF156B3A)),
    Accent('Teal', Color(0xFF0B7F8C), Color(0xFF138492), Color(0xFF086672)),
    Accent('Graphite', Color(0xFF667089), Color(0xFF667089), Color(0xFF4A5266)),
  ];
}

class AppColors {
  const AppColors({
    required this.background,
    required this.field,
    required this.soft,
    required this.incoming,
    required this.text,
    required this.secondary,
    required this.divider,
  });

  /// The colour you chose for the app. Set by Appearance.
  static Accent chosen = Accent.all.first;

  /// True for the softer dark mode that isn't fully black.
  static bool dim = false;

  /// The accent for text and icons, lighter on dark pages so it stays easy to
  /// read.
  Color get tint => isDark ? Color.lerp(accent, Colors.white, 0.35)! : accent;

  static Color get accent => chosen.main;
  static const Color danger = Color(0xFFE5383B);

  final Color background;

  /// Cards, inputs and everything else that lies on the page.
  final Color field;

  /// Quiet buttons. They stand out on the page and on a card.
  final Color soft;
  final Color incoming;
  final Color text;
  final Color secondary;
  final Color divider;

  static const AppColors light = AppColors(
    background: Color(0xFFF3F5FA),
    field: Color(0xFFFFFFFF),
    soft: Color(0xFFE4E9F4),
    incoming: Color(0xFFFFFFFF),
    text: Color(0xFF111318),
    secondary: Color(0xFF5F6575),
    divider: Color(0xFFE2E4EA),
  );

  static const AppColors dark = AppColors(
    background: Color(0xFF000000),
    field: Color(0xFF1B1C21),
    soft: Color(0xFF2E3038),
    incoming: Color(0xFF27282E),
    text: Color(0xFFF4F5F8),
    secondary: Color(0xFF9A9EAB),
    divider: Color(0xFF26272D),
  );

  static const AppColors dimmed = AppColors(
    background: Color(0xFF15202B),
    field: Color(0xFF1F2D3A),
    soft: Color(0xFF314253),
    incoming: Color(0xFF2A3947),
    text: Color(0xFFF4F5F8),
    secondary: Color(0xFF9DACBA),
    divider: Color(0xFF2C3B49),
  );

  bool get isDark => this != light;

  static AppColors get _night => dim ? dimmed : dark;

  static AppColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _night : light;
}

const appFont = 'Figtree';

/// The big name at the top of a tab.
TextStyle pageTitle(AppColors colors) => TextStyle(
    fontSize: 35,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.8,
    color: colors.text);

ThemeData buildTheme(Brightness brightness) {
  final colors =
      brightness == Brightness.dark ? AppColors._night : AppColors.light;
  return ThemeData(
    brightness: brightness,
    fontFamily: appFont,
    cupertinoOverrideTheme: CupertinoThemeData(
      brightness: brightness,
      primaryColor: AppColors.accent,
      textTheme: CupertinoTextThemeData(
        textStyle:
            TextStyle(fontFamily: appFont, fontSize: 17, color: colors.text),
        actionTextStyle: TextStyle(
            fontFamily: appFont, fontSize: 17, color: AppColors.accent),
      ),
    ),
    textTheme: const TextTheme(
      bodyLarge: TextStyle(letterSpacing: 0),
      bodyMedium: TextStyle(letterSpacing: 0),
      labelLarge: TextStyle(letterSpacing: 0),
    ),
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
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF2B2E38),
      contentTextStyle: const TextStyle(
          fontFamily: appFont, color: Colors.white, fontSize: 15),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
