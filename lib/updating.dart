import 'package:flutter/foundation.dart';

import 'services/updates.dart';

/// Whether an admin closed Ping for a while. The server lets only admins in.
class Updating extends ChangeNotifier {
  Updating._();

  static final Updating instance = Updating._();

  /// Asks the server. Set once there is one.
  Future<bool> Function()? ask;

  bool _isOn = false;
  bool get isOn => _isOn;

  set isOn(bool value) {
    if (value == _isOn) return;
    _isOn = value;
    notifyListeners();
  }

  /// Opens Ping if it is no longer closed, in its newest version.
  Future<void> check() async {
    try {
      final closed = await ask?.call() ?? false;
      if (closed || !_isOn) {
        isOn = closed;
        return;
      }
    } catch (_) {
      return; // No connection, or a server that does not know this yet.
    }
    await Updates.instance.check();
    Updates.instance.apply();
    isOn = false;
  }
}
