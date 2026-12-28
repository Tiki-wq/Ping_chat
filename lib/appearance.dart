import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// How dark Ping is. Dim is a softer dark mode, black is for OLED screens.
enum Look {
  system('Same as my phone'),
  light('Light'),
  dim('Dim'),
  black('Black');

  const Look(this.label);

  final String label;

  ThemeMode get mode => switch (this) {
        Look.system => ThemeMode.system,
        Look.light => ThemeMode.light,
        _ => ThemeMode.dark,
      };
}

/// The look and colour of the whole app. Saved on this device.
class Appearance extends ChangeNotifier {
  Appearance._();

  static final Appearance instance = Appearance._();
  static const _lookKey = 'look';
  static const _accentKey = 'accent';

  Look look = Look.system;

  Future<void> load() async {
    try {
      final saved = await SharedPreferences.getInstance();
      final name = saved.getString(_lookKey) ??
          // Saved by older versions, which only had "dark".
          switch (saved.getString('appearance')) {
            'dark' => Look.black.name,
            'light' => Look.light.name,
            _ => Look.system.name,
          };
      look = Look.values
          .firstWhere((l) => l.name == name, orElse: () => Look.system);
      final accent = saved.getString(_accentKey);
      AppColors.chosen = Accent.all
          .firstWhere((a) => a.name == accent, orElse: () => Accent.all.first);
    } catch (_) {}
    AppColors.dim = look == Look.dim;
    notifyListeners();
  }

  Future<void> choose(Look value) async {
    look = value;
    AppColors.dim = value == Look.dim;
    notifyListeners();
    await _save(_lookKey, value.name);
  }

  Future<void> chooseAccent(Accent accent) async {
    AppColors.chosen = accent;
    notifyListeners();
    await _save(_accentKey, accent.name);
  }

  Future<void> _save(String key, String value) async {
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setString(key, value);
    } catch (_) {}
  }
}
