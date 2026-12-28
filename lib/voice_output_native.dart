import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import 'sounds.dart';
import 'voice_codec.dart';

/// Plays recorded sound on phones.
class VoiceOutput {
  final _player = AudioPlayer();
  Duration _position = Duration.zero;

  VoiceOutput(void Function() onDone) {
    _player.onPositionChanged.listen((value) => _position = value);
    _player.onPlayerComplete.listen((_) => onDone());
  }

  /// Where in the recording the player is now.
  Duration get position => _position;

  /// Browsers need this at the moment of the tap. Phones don't.
  void unlock() {}

  Future<void> start(Int16List samples, Duration from, double speed) async {
    _position = from;
    await Sounds.instance.useVoiceAudio();
    await _player.play(BytesSource(wavFile(samples), mimeType: 'audio/wav'),
        position: from);
    if (speed != 1) await _player.setPlaybackRate(speed);
  }

  Future<void> stop() async {
    await _player.stop();
    await Sounds.instance.useMessageAudio();
  }
}
