import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uses less mobile data. Saved on this device.
class DataSaver extends ChangeNotifier {
  DataSaver._();

  static final DataSaver instance = DataSaver._();
  static const _key = 'data_saver';

  bool isOn = false;

  /// For photos in chats and stories.
  double get photoWidth => isOn ? 640 : 1080;
  int get photoQuality => isOn ? 42 : 60;

  /// How many messages a chat loads at a time.
  int get page => isOn ? 20 : 40;

  /// What the camera sends in a call with one person.
  Map<String, Object> get camera => isOn
      ? {
          'facingMode': 'user',
          'width': {'ideal': 320},
          'height': {'ideal': 240},
          'frameRate': {'ideal': 15},
        }
      : {'facingMode': 'user'};

  /// And in a group call, where everyone sends theirs to everyone.
  Map<String, Object> get groupCamera => {
        'facingMode': 'user',
        'width': isOn ? 320 : 480,
        'height': isOn ? 240 : 360,
      };

  Future<void> load() async {
    try {
      isOn = (await SharedPreferences.getInstance()).getBool(_key) ?? false;
    } catch (_) {}
  }

  Future<void> setOn(bool value) async {
    isOn = value;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, value);
    } catch (_) {}
  }
}
