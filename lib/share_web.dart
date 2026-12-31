import 'dart:js_interop';
import 'dart:js_interop_unsafe';

extension type _What._(JSObject _) implements JSObject {
  external factory _What({String text});
}

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> share(_What what);
}

bool get canShare => _navigator.has('share');

/// Opens the share sheet of the phone. False if it was closed.
Future<bool> shareText(String text) async {
  try {
    await _navigator.share(_What(text: text)).toDart;
    return true;
  } catch (_) {
    return false;
  }
}
