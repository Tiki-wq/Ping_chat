import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'voice_codec.dart';
import 'voice_output.dart';

/// Plays voice messages, one at a time.
class VoicePlayer extends ChangeNotifier {
  VoicePlayer._();

  static final VoicePlayer instance = VoicePlayer._();
  static const speeds = [1.0, 1.5, 2.0];

  late final _output = VoiceOutput(stop);
  Timer? _clock;

  /// Recently played sounds, so replaying does not download them again.
  final Map<String, Int16List> _sounds = {};

  /// The message being played, or null.
  String? currentId;
  bool isLoading = false;
  bool isPlaying = false;
  Duration position = Duration.zero;
  double speed = 1;

  /// Why the last message could not be played, or null.
  String? error;

  Future<void> toggle(String id, Future<Uint8List> Function() load) async {
    if (currentId == id && isLoading) return;
    if (currentId == id && isPlaying) {
      isPlaying = false;
      _clock?.cancel();
      position = _output.position;
      notifyListeners();
      await _output.stop();
      return;
    }
    // First of all, while this still counts as the tap.
    _output.unlock();
    final resuming = currentId == id && error == null;
    if (!resuming) {
      _clock?.cancel();
      if (isPlaying) _output.stop().ignore();
      currentId = id;
      position = Duration.zero;
      isPlaying = false;
      isLoading = true;
      error = null;
      notifyListeners();
    }
    var step = 'download';
    try {
      final sound = _sounds[id] ?? unpackVoice(await load());
      _sounds[id] = sound;
      if (_sounds.length > 8) _sounds.remove(_sounds.keys.first);
      if (currentId != id) return; // Another message was started meanwhile.
      step = 'play';
      await _play(sound);
    } catch (e) {
      if (currentId != id) return;
      _clock?.cancel();
      isLoading = false;
      isPlaying = false;
      error = 'Could not $step this voice message. ($e)';
      notifyListeners();
    }
  }

  Future<void> _play(Int16List sound) async {
    final id = currentId;
    await _output.start(sound, position, speed);
    if (currentId != id) {
      if (currentId == null) await _output.stop();
      return;
    }
    isLoading = false;
    isPlaying = true;
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
      position = _output.position;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> nextSpeed() async {
    speed = speeds[(speeds.indexOf(speed) + 1) % speeds.length];
    notifyListeners();
    final sound = _sounds[currentId];
    if (!isPlaying || sound == null) return;
    position = _output.position;
    try {
      await _play(sound);
    } catch (_) {}
  }

  Future<void> stop() async {
    if (currentId == null) return;
    _clock?.cancel();
    currentId = null;
    isLoading = false;
    isPlaying = false;
    error = null;
    position = Duration.zero;
    notifyListeners();
    try {
      await _output.stop();
    } catch (_) {}
  }
}
