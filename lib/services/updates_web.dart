import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

/// Set by `deploy.sh`, which also puts it in `build.txt` on the website.
const _build = String.fromEnvironment('PING_BUILD');

/// Notices that a newer Ping is online. On a Home Screen, Ping can stay open
/// for days, so without this people keep the version they once opened.
class Updates extends ChangeNotifier {
  Updates._();

  static final Updates instance = Updates._();

  static const _triedKey = 'ping_update_tried';

  String? _newer;
  bool get isReady => _newer != null;

  Future<void> check() async {
    if (_build.isEmpty || isReady) return;
    try {
      final answer = await http
          .get(Uri.base.resolve(
              '/build.txt?at=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 8));
      final online = answer.body.trim();
      // Without the file, the website answers with its first page.
      if (answer.statusCode != 200 || !RegExp(r'^\d+$').hasMatch(online))
        return;
      if (int.parse(online) <= int.parse(_build)) return;
      // Loading again did not help, so don't keep doing it.
      if (web.window.sessionStorage.getItem(_triedKey) == online) return;
      _newer = online;
      notifyListeners();
    } catch (_) {}
  }

  void apply() {
    final newer = _newer;
    if (newer == null) return;
    try {
      web.window.sessionStorage.setItem(_triedKey, newer);
    } catch (_) {
      // It could go on forever.
      return;
    }
    web.window.location.reload();
  }
}
