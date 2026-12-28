import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

import '../voice_codec.dart';
import 'mic_error.dart';

/// The microphone on phones.
class Mic {
  final _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;

  Future<void> open(void Function(Int16List) onSound) async {
    if (!await _recorder.hasPermission()) {
      throw const MicException(
          'Allow the microphone for Ping in your phone’s Settings.');
    }
    try {
      final stream = await _recorder.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: voiceRate,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ));
      _sub = stream.listen((bytes) {
        final data = ByteData.sublistView(bytes);
        onSound(Int16List.fromList([
          for (var i = 0; i + 1 < bytes.length; i += 2)
            data.getInt16(i, Endian.little),
        ]));
      });
    } catch (e) {
      throw MicException('Could not start the microphone. ($e)');
    }
  }

  Future<void> close() async {
    try {
      await _recorder.stop();
    } catch (_) {}
    // Let the last piece of sound arrive before closing.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await _sub?.cancel();
    _sub = null;
  }

  void dispose() {
    _sub?.cancel();
    _recorder.dispose();
  }
}
