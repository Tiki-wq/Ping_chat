import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Voice messages are recorded at this many samples a second.
const voiceRate = 16000;

// Phones and browsers record in different formats, and some can't play each
// other's. So Ping packs the sound itself, with a simple old method called IMA
// ADPCM (4 bits a sample, about 8 KB a second), and plays it back as WAV,
// which works everywhere.
const _indexSteps = [-1, -1, -1, -1, 2, 4, 6, 8];
const _steps = [
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, //
  45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209,
  230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876,
  963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
  3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493,
  10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086,
  29794, 32767,
];

/// Follows the sound one step at a time. Packing and unpacking share it, so
/// they always agree.
class _Tracker {
  int value = 0;
  int index = 0;

  int apply(int code) {
    final step = _steps[index];
    var change = step >> 3;
    if (code & 4 != 0) change += step;
    if (code & 2 != 0) change += step >> 1;
    if (code & 1 != 0) change += step >> 2;
    value = (code & 8 != 0 ? value - change : value + change)
        .clamp(-32768, 32767)
        .toInt();
    index = (index + _indexSteps[code & 7]).clamp(0, 88).toInt();
    return value;
  }

  int encode(int sample) {
    var gap = sample - value;
    var step = _steps[index];
    var code = 0;
    if (gap < 0) {
      code = 8;
      gap = -gap;
    }
    for (final bit in const [4, 2, 1]) {
      if (gap >= step) {
        code |= bit;
        gap -= step;
      }
      step >>= 1;
    }
    apply(code);
    return code;
  }
}

Uint8List packVoice(Int16List samples) {
  final out = Uint8List((samples.length + 1) ~/ 2);
  final tracker = _Tracker();
  for (var i = 0; i < samples.length; i++) {
    final code = tracker.encode(samples[i]);
    out[i >> 1] |= i.isEven ? code : code << 4;
  }
  return out;
}

Int16List unpackVoice(Uint8List packed) {
  final out = Int16List(packed.length * 2);
  final tracker = _Tracker();
  for (var i = 0; i < packed.length; i++) {
    out[i * 2] = tracker.apply(packed[i] & 15);
    out[i * 2 + 1] = tracker.apply(packed[i] >> 4);
  }
  return out;
}

/// A complete WAV file.
Uint8List wavFile(Int16List samples, {int rate = voiceRate}) {
  final size = samples.length * 2;
  final data = ByteData(44 + size);
  void text(int at, String value) {
    final bytes = ascii.encode(value);
    for (var i = 0; i < 4; i++) {
      data.setUint8(at + i, bytes[i]);
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + size, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // Plain samples.
  data.setUint16(22, 1, Endian.little); // One channel.
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, size, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(44 + i * 2, samples[i], Endian.little);
  }
  return data.buffer.asUint8List();
}

/// Makes speech faster without making the voice higher. It lays short pieces
/// over each other, each moved a little to where it fits best.
Int16List changeSpeed(Int16List sound, double speed) {
  const hop = 320; // 20 milliseconds.
  const reach = 100;
  if (speed == 1 || sound.length < hop * 4) return sound;
  final out = <int>[];
  var from = 0;
  for (var n = 0;; n++) {
    final target = (n * hop * speed).round();
    var best = target;
    if (n > 0) {
      // `from` continues the last piece. Look near the target for a place
      // that sounds the same, so the join can't be heard.
      if (target + reach + hop * 2 > sound.length) break;
      var bestScore = double.negativeInfinity;
      for (var move = -reach; move <= reach; move += 2) {
        final at = target + move;
        if (at < 0) continue;
        var score = 0.0;
        var power = 1.0;
        for (var i = 0; i < hop; i += 4) {
          final b = sound[at + i].toDouble();
          score += sound[from + i] * b;
          power += b * b;
        }
        score /= sqrt(power);
        if (score > bestScore) {
          bestScore = score;
          best = at;
        }
      }
    }
    for (var i = 0; i < hop; i++) {
      final mix = n == 0 ? 1.0 : i / hop;
      out.add((sound[from + i] * (1 - mix) + sound[best + i] * mix).round());
    }
    from = best + hop;
  }
  return Int16List.fromList(out);
}

/// How loud a piece of sound is, from 0 to 100.
int loudness(Int16List samples, [int from = 0, int? to]) {
  final end = min(to ?? samples.length, samples.length);
  if (end <= from) return 0;
  var sum = 0.0;
  for (var i = from; i < end; i++) {
    sum += samples[i] * samples[i].toDouble();
  }
  final level = sqrt(sum / (end - from)) / 32768;
  // Quiet speech is still speech, so small levels are lifted.
  return (pow(level, 0.45) * 170).clamp(0, 100).round();
}

/// The heights of the bars drawn on a voice message.
List<int> voiceBars(Int16List samples, {int count = 36}) => [
      for (var i = 0; i < count; i++)
        loudness(samples, samples.length * i ~/ count,
            samples.length * (i + 1) ~/ count),
    ];
