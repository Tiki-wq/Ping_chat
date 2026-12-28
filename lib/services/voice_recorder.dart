import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../models.dart';
import '../sounds.dart';
import '../voice_codec.dart';
import 'mic.dart';

/// Records one voice message at a time.
class VoiceRecorder extends ChangeNotifier {
  static const maxLength = Duration(minutes: 3);
  static final _maxSamples = maxLength.inSeconds * voiceRate;

  final _mic = Mic();
  bool _open = false;
  final List<Int16List> _pieces = [];
  int _samples = 0;

  /// The newest loudness levels, for the moving bars.
  final List<int> levels = [];

  Duration get length => Duration(milliseconds: _samples * 1000 ~/ voiceRate);
  bool get isFull => _samples >= _maxSamples;

  /// Throws a [MicException] if the microphone can't be used.
  Future<void> start() async {
    _clear();
    Sounds.instance.inCall = true; // No message sounds in the recording.
    try {
      await _mic.open(_add);
      _open = true;
    } catch (_) {
      Sounds.instance.inCall = false;
      rethrow;
    }
  }

  void _add(Int16List piece) {
    if (isFull) return;
    _pieces.add(piece);
    _samples += piece.length;
    levels.add(loudness(piece));
    if (levels.length > 60) levels.removeAt(0);
    notifyListeners();
  }

  /// Null if there is nothing worth sending.
  Future<VoiceRecording?> stop() async {
    await _end();
    final all = Int16List(_samples);
    var at = 0;
    for (final piece in _pieces) {
      all.setAll(at, piece);
      at += piece.length;
    }
    final took = length;
    _clear();
    if (took < const Duration(milliseconds: 500)) return null;
    return VoiceRecording(
      note: VoiceNote(length: took, bars: voiceBars(all)),
      sound: packVoice(all),
    );
  }

  Future<void> cancel() async {
    await _end();
    _clear();
  }

  Future<void> _end() async {
    await _mic.close();
    _open = false;
    Sounds.instance.inCall = false;
    await Sounds.instance.useMessageAudio();
  }

  void _clear() {
    _pieces.clear();
    _samples = 0;
    levels.clear();
  }

  @override
  void dispose() {
    if (_open) Sounds.instance.inCall = false;
    _mic.dispose();
    super.dispose();
  }
}
