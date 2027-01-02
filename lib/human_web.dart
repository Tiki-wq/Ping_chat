import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

@JS('turnstile')
external _Turnstile? get _turnstile;

extension type _Turnstile._(JSObject _) implements JSObject {
  external String? render(web.HTMLElement box, JSObject options);
  external void remove(String id);
}

Future<void>? _loading;

Future<void> _load() {
  if (_turnstile != null) return Future.value();
  return _loading ??= () {
    final done = Completer<void>();
    final script = web.HTMLScriptElement()
      ..src = 'https://challenges.cloudflare.com/turnstile/v0/api.js'
          '?render=explicit'
      ..async = true;
    script.onload = ((web.Event _) => done.complete()).toJS;
    script.onerror = ((web.Event _) {
      _loading = null; // So the next try loads it again.
      script.remove();
      done.completeError(StateError('no check'));
    }).toJS;
    web.document.head!.append(script);
    return done.future;
  }();
}

/// Asks Cloudflare whether this is a person. Most people see nothing; the
/// others get a box to tick. Null if it could not tell, and then the server
/// decides. Every answer works once.
Future<String?> proveHuman(String key) async {
  final box = web.HTMLDivElement()
    ..style.cssText = 'position:fixed;left:50%;top:50%;z-index:2147483647;'
        'transform:translate(-50%,-50%);border-radius:12px;overflow:hidden';
  String? id;
  try {
    await _load().timeout(const Duration(seconds: 15));
    web.document.body!.append(box);
    final done = Completer<String?>();
    void finish(String? token) {
      if (!done.isCompleted) done.complete(token);
    }

    final options = JSObject()
      ..['sitekey'] = key.toJS
      ..['appearance'] = 'interaction-only'.toJS
      ..['callback'] = ((JSString token) => finish(token.toDart)).toJS
      ..['error-callback'] = (() {
        finish(null);
        return true.toJS;
      }).toJS
      ..['unsupported-callback'] = (() => finish(null)).toJS
      ..['timeout-callback'] = (() => finish(null)).toJS;
    id = _turnstile!.render(box, options);
    return await done.future.timeout(const Duration(minutes: 2));
  } catch (_) {
    return null;
  } finally {
    try {
      if (id != null) _turnstile?.remove(id);
    } catch (_) {}
    box.remove();
  }
}
