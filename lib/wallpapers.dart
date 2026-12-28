import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_themes.dart';

/// Your own background for a chat. Without a pattern or photo it is plain.
class Wallpaper {
  const Wallpaper({this.pattern, this.photo});

  final WallPattern? pattern;
  final Uint8List? photo;
}

/// Backgrounds you chose, by chat. Saved on this device and seen only by you.
class Wallpapers extends ChangeNotifier {
  Wallpapers._();

  static final Wallpapers instance = Wallpapers._();
  static const _prefix = 'wall_';

  /// Browsers only give an app a few megabytes to save things in.
  static const maxPhotoBytes = 350 * 1024;

  final Map<String, Wallpaper> _all = {};

  Wallpaper? of(String chatId) => _all[chatId];

  Future<void> load() async {
    try {
      final saved = await SharedPreferences.getInstance();
      for (final key in saved.getKeys().where((k) => k.startsWith(_prefix))) {
        final wall = _read(saved.getString(key) ?? '');
        if (wall != null) _all[key.substring(_prefix.length)] = wall;
      }
      notifyListeners();
    } catch (_) {}
  }

  static Wallpaper? _read(String text) {
    if (text == 'plain') return const Wallpaper();
    if (text.startsWith('photo:')) {
      return Wallpaper(photo: base64Decode(text.substring(6)));
    }
    final pattern =
        WallPattern.values.where((p) => 'pattern:${p.name}' == text);
    return pattern.isEmpty ? null : Wallpaper(pattern: pattern.first);
  }

  /// Null goes back to the background of the chat's theme. Returns false if
  /// it could not be saved, so it is gone after a restart.
  Future<bool> choose(String chatId, Wallpaper? wall) async {
    wall == null ? _all.remove(chatId) : _all[chatId] = wall;
    notifyListeners();
    try {
      final saved = await SharedPreferences.getInstance();
      final key = '$_prefix$chatId';
      if (wall == null) return await saved.remove(key);
      final photo = wall.photo;
      return await saved.setString(
          key,
          photo != null
              ? 'photo:${base64Encode(photo)}'
              : wall.pattern == null
                  ? 'plain'
                  : 'pattern:${wall.pattern!.name}');
    } catch (_) {
      return false;
    }
  }
}
