import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../voice_player.dart';

/// The inside of a voice message: play button, bars, time and speed.
class VoiceBubble extends StatelessWidget {
  const VoiceBubble({
    super.key,
    required this.id,
    required this.note,
    required this.color,
    required this.load,
  });

  final String id;
  final VoiceNote note;
  final Color color;
  final Future<Uint8List> Function() load;

  Future<void> _toggle(BuildContext context, VoicePlayer player) async {
    final messenger = ScaffoldMessenger.of(context);
    await player.toggle(id, load);
    final error = player.error;
    if (error == null || player.currentId != id) return;
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) {
    final player = VoicePlayer.instance;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final isMe = player.currentId == id;
        final playing = isMe && player.isPlaying;
        final total = note.length.inMilliseconds;
        final done = !isMe || total == 0
            ? 0.0
            : (player.position.inMilliseconds / total)
                .clamp(0.0, 1.0)
                .toDouble();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              label: playing ? 'Pause' : 'Play voice message',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _toggle(context, player),
                child: SizedBox.square(
                  dimension: 40,
                  child: isMe && player.isLoading
                      ? CupertinoActivityIndicator(color: color)
                      : Icon(
                          playing
                              ? CupertinoIcons.pause_fill
                              : CupertinoIcons.play_fill,
                          color: color,
                          size: 27),
                ),
              ),
            ),
            const SizedBox(width: 4),
            CustomPaint(
              size: const Size(118, 30),
              painter: BarsPainter(note.bars, done, color),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 40,
              child: isMe && player.error != null
                  ? Icon(CupertinoIcons.exclamationmark_circle,
                      color: color, size: 20, semanticLabel: 'Could not play')
                  : playing
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: player.nextSpeed,
                          child: Container(
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              color: color.withAlpha(46),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${player.speed == 1.5 ? '1.5' : player.speed.round()}×',
                              style: TextStyle(
                                  color: color,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                        )
                      : Text(shortLength(isMe ? player.position : note.length),
                          style: TextStyle(
                              color: color,
                              fontSize: 13,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
            ),
          ],
        );
      },
    );
  }
}

/// "0:07"
String shortLength(Duration d) {
  final seconds = (d.inMilliseconds / 1000).round();
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class BarsPainter extends CustomPainter {
  const BarsPainter(this.bars, this.done, this.color);

  final List<int> bars;

  /// How much has been played, from 0 to 1.
  final double done;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final step = size.width / bars.length;
    final width = (step * 0.6).clamp(1.5, 3.0).toDouble();
    for (var i = 0; i < bars.length; i++) {
      final height = 3 + (size.height - 3) * bars[i].clamp(0, 100) / 100;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(step * (i + 0.5), size.height / 2),
              width: width,
              height: height),
          Radius.circular(width / 2),
        ),
        Paint()
          ..color =
              color.withAlpha((i + 0.5) / bars.length <= done ? 255 : 120),
      );
    }
  }

  @override
  bool shouldRepaint(BarsPainter old) => true;
}
