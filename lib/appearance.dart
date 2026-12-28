import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether Ping is light, dark, or the same as the phone. Saved on this
/// device.
class Appearance extends ValueNotifier<ThemeMode> {
  Appearance._() : super(ThemeMode.system);

  static final Appearance instance = Appearance._();
  static const _key = 'appearance';

  Future<void> load() async {
    try {
      final saved = await SharedPreferences.getInstance();
      final name = saved.getString(_key);
      value = ThemeMode.values
          .firstWhere((m) => m.name == name, orElse: () => ThemeMode.system);
    } catch (_) {}
  }

  Future<void> choose(ThemeMode mode) async {
    value = mode;
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setString(_key, mode.name);
    } catch (_) {}
  }
}
