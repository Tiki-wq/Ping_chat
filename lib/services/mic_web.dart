import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../voice_codec.dart';
import 'mic_error.dart';

/// The microphone in browsers. It asks for the microphone once, with no
/// special settings, because browsers disagree about the special ones.
class Mic {
  web.AudioContext? _context;
  web.MediaStream? _stream;
  web.ScriptProcessorNode? _tap;
  web.MediaStreamAudioSourceNode? _source;

  Future<void> open(void Function(Int16List) onSound) async {
    final navigator = web.window.navigator as JSObject;
    if (!navigator.has('mediaDevices')) {
      throw const MicException(
          'This browser can’t record. Open Ping in Safari or Chrome.');
    }
    // Made before waiting for permission, while the tap still counts.
    final context = _context = web.AudioContext();
    try {
      final stream = _stream = await web.window.navigator.mediaDevices
          .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
          .toDart;
      if (context.state != 'running') {
        // Not waited for: some browsers only finish this once sound flows.
        context.resume().toDart.ignore();
      }
      final shrink = _Resampler(context.sampleRate.toDouble());
      final tap = _tap = context.createScriptProcessor(4096, 1, 1);
      tap.onaudioprocess = ((web.AudioProcessingEvent event) {
        onSound(shrink.next(event.inputBuffer.getChannelData(0).toDart));
      }).toJS;
      final source = _source = context.createMediaStreamSource(stream);
      source.connect(tap);
      // Browsers only run this while it is connected. It stays silent.
      tap.connect(context.destination);
    } catch (e) {
      await close();
      throw MicException(_reason(e));
    }
  }

  String _reason(Object error) {
    var name = '';
    var text = '';
    try {
      final js = error as JSObject;
      name = (js['name'] as JSString?)?.toDart ?? '';
      text = (js['message'] as JSString?)?.toDart ?? '';
    } catch (_) {
      text = '$error';
    }
    switch (name) {
      case 'NotAllowedError':
      case 'SecurityError':
        return text.toLowerCase().contains('system')
            ? 'Your computer is blocking the microphone. Allow your browser '
                'in System Settings, Privacy & Security, Microphone.'
            : 'The microphone is blocked. Allow it for this site in your '
                'browser, then refresh.';
      case 'NotFoundError':
      case 'OverconstrainedError':
        return 'No microphone found on this device.';
      case 'NotReadableError':
      case 'AbortError':
        return 'The microphone is busy or blocked. Close other apps that use '
            'it, then try again.';
      default:
        return 'Could not start the microphone. ($name $text)';
    }
  }

  Future<void> close() async {
    _source?.disconnect();
    _tap?.onaudioprocess = null;
    _tap?.disconnect();
    for (final track in _stream?.getTracks().toDart ?? const []) {
      (track as web.MediaStreamTrack).stop();
    }
    final context = _context;
    _source = null;
    _tap = null;
    _stream = null;
    _context = null;
    try {
      if (context != null && context.state != 'closed') {
        await context.close().toDart;
      }
    } catch (_) {}
  }

  void dispose() => close();
}

/// Turns the browser's sound, often 48,000 samples a second, into 16,000.
/// Each new sample is the average of the ones it replaces.
class _Resampler {
  _Resampler(double from) : _ratio = from / voiceRate;

  final double _ratio;
  double _filled = 0;
  double _sum = 0;

  Int16List next(Float32List input) {
    final out = <int>[];
    for (final sample in input) {
      var left = 1.0;
      while (left > 0) {
        final take = left < _ratio - _filled ? left : _ratio - _filled;
        _sum += sample * take;
        _filled += take;
        left -= take;
        if (_filled < _ratio - 1e-9) break;
        out.add((_sum / _ratio * 32767).clamp(-32768, 32767).round());
        _sum = 0;
        _filled = 0;
      }
    }
    return Int16List.fromList(out);
  }
}
