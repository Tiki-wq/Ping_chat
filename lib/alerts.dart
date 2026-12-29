import 'package:shared_preferences/shared_preferences.dart';

import 'alerts_native.dart' if (dart.library.js_interop) 'alerts_web.dart';

/// Shows a notification when something arrives while Ping is open but not on
/// screen, such as in another tab. Notifications for a closed app need a
/// server that sends them, which this is not.
class Alerts {
  Alerts._();

  static final Alerts instance = Alerts._();
  static const _key = 'alerts_on';

  bool _on = false;

  bool get isAvailable => alertsAvailable;
  bool get isOn => _on && alertsAllowed;

  Future<void> load() async {
    try {
      final saved = await SharedPreferences.getInstance();
      _on = saved.getBool(_key) ?? false;
    } catch (_) {}
  }

  /// False if the browser doesn't allow it.
  Future<bool> setOn(bool value) async {
    if (value && !await askForAlerts()) return false;
    _on = value;
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setBool(_key, value);
    } catch (_) {}
    return true;
  }

  void show(String title, String text,
      {required String tag, void Function()? onOpen}) {
    if (isOn) showAlert(title, text, tag, onOpen);
  }
}
