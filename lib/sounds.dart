import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ongoing_call.dart';

/// The short send and receive sounds. A sound that can't play is never worth
/// interrupting a chat for, so every failure here is ignored on purpose.
class Sounds {
  Sounds._();

  static final Sounds instance = Sounds._();
  static const _key = 'sounds_on';

  final Map<String, AudioPlayer> _players = {};
  bool _on = true;
  AudioPlayer? _ring;

  /// Message sounds stay quiet during a call, so they can't disturb the audio.
  bool inCall = false;

  bool get isOn => _on;

  Future<void> load() async {
    try {
      final saved = await SharedPreferences.getInstance();
      _on = saved.getBool(_key) ?? true;
      if (kIsWeb) return;
      await useMessageAudio();
    } catch (_) {}
  }

  /// Follows the iPhone silent switch, and doesn't pause the user's music.
  Future<void> useMessageAudio() => _setAudio(AudioContext(
        iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
        android: const AudioContextAndroid(
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.assistanceSonification,
          audioFocus: AndroidAudioFocus.none,
        ),
      ));

  /// Voice messages are something you chose to hear, so they play even when
  /// the iPhone is on silent.
  Future<void> useVoiceAudio() => _setAudio(AudioContext(
        iOS: AudioContextIOS(category: AVAudioSessionCategory.playback),
        android: const AudioContextAndroid(
          contentType: AndroidContentType.speech,
          usageType: AndroidUsageType.media,
          audioFocus: AndroidAudioFocus.gainTransient,
        ),
      ));

  Future<void> _setAudio(AudioContext context) async {
    // During a call this would cut off the microphone.
    if (kIsWeb || OngoingCall.instance.isSmall) return;
    try {
      await AudioPlayer.global.setAudioContext(context);
    } catch (_) {}
  }

  Future<void> setOn(bool value) async {
    _on = value;
    if (value) receive();
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setBool(_key, value);
    } catch (_) {}
  }

  /// Someone is calling: the phone rings until it is answered.
  Future<void> startRinging() => _loop('sounds/ringtone.wav', 1);

  /// You are calling: the tone you hear while the other phone rings.
  /// Browsers only, because on phones it could cut off the microphone.
  Future<void> startRingback() async {
    if (kIsWeb) await _loop('sounds/ringback.wav', 0.35);
  }

  Future<void> _loop(String file, double volume) async {
    if (!_on || _ring != null) return;
    final player = _ring = AudioPlayer();
    try {
      await player.setReleaseMode(ReleaseMode.loop);
      if (_ring != player) return; // Answered before the sound was ready.
      await player.play(AssetSource(file), volume: volume);
      if (_ring != player) await player.stop();
    } catch (_) {}
  }

  Future<void> stopRinging() async {
    final player = _ring;
    if (player == null) return;
    _ring = null;
    try {
      await player.stop();
      await player.dispose();
    } catch (_) {}
  }

  void send() => _play('sounds/send.wav');

  void receive() => _play('sounds/receive.wav');

  Future<void> _play(String file) async {
    if (!_on || inCall) return;
    try {
      final player = _players[file] ??= AudioPlayer();
      await player.stop();
      await player.play(AssetSource(file), volume: 0.6);
    } catch (_) {}
  }
}
