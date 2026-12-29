import 'dart:js_interop';
import 'dart:js_interop_unsafe';

// Built into some browsers. It works on the device itself, after downloading
// a language once.

@JS('LanguageDetector')
extension type _Detector._(JSObject _) implements JSObject {
  external static JSPromise<_Detector> create();
  external JSPromise<JSArray<_Guess>> detect(String text);
}

extension type _Guess._(JSObject _) implements JSObject {
  external String get detectedLanguage;
  external double get confidence;
}

extension type _Pair._(JSObject _) implements JSObject {
  external factory _Pair({String sourceLanguage, String targetLanguage});
}

@JS('Translator')
extension type _Translator._(JSObject _) implements JSObject {
  external static JSPromise<JSString> availability(_Pair pair);
  external static JSPromise<_Translator> create(_Pair pair);
  external JSPromise<JSString> translate(String text);
}

/// Null if this browser can't, or if the text is in that language already.
Future<String?> translateHere(String text, String to) async {
  if (!globalContext.has('Translator') ||
      !globalContext.has('LanguageDetector')) {
    return null;
  }
  final detector = await _Detector.create().toDart;
  final guesses = (await detector.detect(text).toDart).toDart;
  if (guesses.isEmpty || guesses.first.confidence < 0.5) return null;
  final from = guesses.first.detectedLanguage;
  if (from == to || from == 'und') return null;
  final pair = _Pair(sourceLanguage: from, targetLanguage: to);
  final ready = (await _Translator.availability(pair).toDart).toDart;
  if (ready == 'unavailable') return null;
  final translator = await _Translator.create(pair).toDart;
  return (await translator.translate(text).toDart).toDart;
}
