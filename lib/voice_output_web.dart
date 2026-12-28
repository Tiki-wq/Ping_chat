import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'voice_codec.dart';

/// Plays recorded sound in browsers. The sound is handed over as plain
/// samples, so there is no file format that a browser could refuse.
class VoiceOutput {
  VoiceOutput(this._onDone);

  final void Function() _onDone;
  web.AudioContext? _context;
  web.AudioBufferSourceNode? _source;
  double _startedAt = 0;
  double _speed = 1;
  Duration _from = Duration.zero;

  Duration get position {
    final context = _context;
    if (context == null || _source == null) return _from;
    final seconds = (context.currentTime - _startedAt) * _speed;
    return _from + Duration(milliseconds: (seconds * 1000).round());
  }

  /// Call this straight from the tap. Browsers only allow sound that starts
  /// with a tap, and by the time the recording is downloaded it is too late.
  void unlock() {
    _setSession('playback');
    var context = _context;
    if (context == null || context.state == 'closed') {
      context = _context = web.AudioContext();
    }
    if (context.state != 'running') context.resume().toDart.ignore();
    // Older iPhones need to hear something, even one silent sample.
    context.createBufferSource()
      ..buffer = context.createBuffer(1, 1, 22050)
      ..connect(context.destination)
      ..start();
  }

  Future<void> start(Int16List samples, Duration from, double speed) async {
    _stopSource();
    final context = _context!;
    if (context.state != 'running') {
      await context.resume().toDart.timeout(const Duration(seconds: 2),
          onTimeout: () => throw StateError('Tap play again'));
    }
    final rest = Int16List.sublistView(
        samples,
        (from.inMilliseconds * voiceRate ~/ 1000)
            .clamp(0, samples.length)
            .toInt());
    final sound = changeSpeed(rest, speed);
    if (sound.isEmpty) {
      scheduleMicrotask(_onDone);
      return;
    }
    final data = Float32List(sound.length);
    for (var i = 0; i < sound.length; i++) {
      data[i] = sound[i] / 32768;
    }
    final buffer = context.createBuffer(1, data.length, voiceRate)
      ..copyToChannel(data.toJS, 0);
    final source = _source = context.createBufferSource()..buffer = buffer;
    source.onended = ((web.Event _) {
      if (_source != source) return; // Stopped on purpose.
      _source = null;
      _onDone();
    }).toJS;
    source.connect(context.destination);
    _from = from;
    _speed = speed;
    _startedAt = context.currentTime;
    source.start();
  }

  Future<void> stop() async {
    _from = position;
    _stopSource();
    _setSession('auto');
  }

  void _stopSource() {
    final source = _source;
    _source = null;
    try {
      source?.stop();
      source?.disconnect();
    } catch (_) {}
  }

  /// Lets voice messages play while an iPhone is on silent (newer iPhones).
  void _setSession(String type) {
    try {
      final session =
          (web.window.navigator as JSObject)['audioSession'] as JSObject?;
      session?['type'] = type.toJS;
    } catch (_) {}
  }
}
