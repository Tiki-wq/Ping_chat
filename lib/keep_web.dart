import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('navigator')
external JSObject get _navigator;

extension type _Storage._(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> persist();
}

/// Asks the browser not to clear what Ping saved here when it needs space, so
/// people stay signed in. Browsers decide by themselves, without a question.
void keepStorage() {
  try {
    if (!_navigator.has('storage')) return;
    final storage = _navigator['storage'] as _Storage;
    if (!storage.has('persist')) return;
    storage.persist().toDart.then((_) {}, onError: (Object _) {});
  } catch (_) {}
}
