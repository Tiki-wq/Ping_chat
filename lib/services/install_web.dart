import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'install_way.dart';

/// Adds the website to the Home Screen. `web/index.html` keeps the browser's
/// install box in `window.pingInstall` until it is needed.
class Install extends ChangeNotifier {
  Install._() {
    web.window.addEventListener(
        'ping-install', ((web.Event _) => notifyListeners()).toJS);
  }

  static final Install instance = Install._();

  JSObject get _window => web.window as JSObject;

  bool _isTrue(JSObject object, String name) {
    final value = object.getProperty(name.toJS);
    return value.isA<JSBoolean>() && (value as JSBoolean).toDart;
  }

  JSObject? get _box {
    final value = _window.getProperty('pingInstall'.toJS);
    return value.isA<JSObject>() ? value as JSObject : null;
  }

  InstallWay get way {
    final navigator = web.window.navigator;
    final opened =
        web.window.matchMedia('(display-mode: standalone)').matches ||
            _isTrue(navigator as JSObject, 'standalone');
    if (opened || _isTrue(_window, 'pingInstalled')) return InstallWay.none;
    if (_box != null) return InstallWay.prompt;

    final agent = navigator.userAgent;
    // iPads call themselves Macs, but Macs have no touch screen.
    final apple = RegExp('iPhone|iPad|iPod').hasMatch(agent) ||
        (agent.contains('Macintosh') && navigator.maxTouchPoints > 1);
    final android = agent.contains('Android');
    if (!apple && !android) return InstallWay.none;
    if (RegExp(r'Instagram|FBAN|FBAV|Snapchat|TikTok|musical_ly|; wv\)')
        .hasMatch(agent)) {
      return InstallWay.otherBrowser;
    }
    return apple ? InstallWay.share : InstallWay.menu;
  }

  /// Opens the browser's install box. True if the person accepted. Must run
  /// straight after a tap.
  Future<bool> prompt() async {
    final box = _box;
    if (box == null) return false;
    // Browsers let each box open only once.
    _window.setProperty('pingInstall'.toJS, null);
    try {
      final result =
          await box.callMethod<JSPromise<JSObject>>('prompt'.toJS).toDart;
      final outcome = result.getProperty('outcome'.toJS);
      return outcome.isA<JSString>() &&
          (outcome as JSString).toDart == 'accepted';
    } catch (_) {
      return false;
    } finally {
      notifyListeners();
    }
  }
}
