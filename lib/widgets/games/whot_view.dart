import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/whot.dart';
import '../../theme.dart';
import '../menu.dart';
import '../motion.dart';
import 'play_parts.dart';

const _maroon = Color(0xFF7C1D32);

class WhotView extends StatelessWidget {
  const WhotView(this.table, {super.key});

  final GameTable table;

  Future<void> _play(BuildContext context, String card) async {
    var ask = '';
    if (card == 'w20') {
      final shape = await showPingSheet<String>(
        context,
        title: 'Which shape do you need?',
        builder: (sheet) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final entry in Whot.shapes.entries)
                Pressable(
                  label: entry.value,
                  onTap: () => Navigator.pop(sheet, entry.key),
                  child: Container(
                    width: 84,
                    height: 84,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _maroon, width: 1.5)),
                    child: CustomPaint(painter: ShapePainter(entry.key)),
                  ),
                ),
            ],
          ),
        ),
      );
      if (shape == null) return;
      ask = shape;
    }
    await table.move((m) => Whot.play(m, table.myId, card, ask: ask));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final m = table.match;
    final mine = Whot.hand(m, table.myId);
    final asked = Whot.asked(m);
    final owed = Whot.owed(m);
    return Column(
      children: [
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          runSpacing: 8,
          children: [
            for (final id in m.players)
              Seat(
                  table: table,
                  userId: id,
                  detail: Whot.hand(m, id).length == 1
                      ? 'Last card!'
                      : '${Whot.hand(m, id).length} cards'),
          ],
        ),
        News(table.tell(Whot.news(m))),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
                child: Column(
              children: [
                Pressable(
                  label: 'Go to market, ${Whot.cardsLeft(m)} cards left',
                  onTap: table.isMyTurn
                      ? () => table.move((m) => Whot.pick(m, table.myId))
                      : null,
                  child: const WhotCard(null, width: 88),
                ),
                const SizedBox(height: 6),
                Text(
                    owed > 0 && table.isMyTurn
                        ? 'Pick $owed'
                        : 'Market ${Whot.cardsLeft(m)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: owed > 0 && table.isMyTurn
                            ? AppColors.danger
                            : colors.secondary)),
              ],
            )),
            const SizedBox(width: 26),
            Flexible(
                child: Column(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (child, a) => ScaleTransition(
                      scale: Tween(begin: 1.25, end: 1.0).animate(a),
                      child: FadeTransition(opacity: a, child: child)),
                  child: WhotCard(Whot.top(m),
                      key: ValueKey('${Whot.top(m)}${Whot.cardsLeft(m)}'),
                      width: 88),
                ),
                const SizedBox(height: 6),
                Text(
                    asked.isEmpty
                        ? 'On the table'
                        : 'Needs ${Whot.shapes[asked]!.toLowerCase()}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: asked.isEmpty ? colors.secondary : colors.tint)),
              ],
            )),
          ],
        ),
        const SizedBox(height: 18),
        if (table.isPlaying) ...[
          Text(
              m.isDone
                  ? 'Your cards'
                  : table.isMyTurn
                      ? 'Your turn. Play a card or go to market.'
                      : 'Wait for ${table.name(m.turn)}…',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: table.isMyTurn ? colors.tint : colors.text)),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final card in mine)
                  Pressable(
                    label: Whot.nameOf(card),
                    onTap: table.isMyTurn && Whot.canPlay(m, card)
                        ? () => _play(context, card)
                        : null,
                    child: Opacity(
                      opacity:
                          !table.isMyTurn || Whot.canPlay(m, card) ? 1 : 0.4,
                      child: WhotCard(card, width: 62),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}

/// A Whot card, or its back if [card] is null.
class WhotCard extends StatelessWidget {
  const WhotCard(this.card, {super.key, required this.width});

  final String? card;
  final double width;

  @override
  Widget build(BuildContext context) {
    final card = this.card;
    final isBack = card == null || card.isEmpty;
    final number = isBack ? '' : '${Whot.numberOf(card)}';
    return MediaQuery.withNoTextScaling(
      child: Container(
        width: width,
        height: width * 1.42,
        decoration: BoxDecoration(
          color: isBack ? _maroon : Colors.white,
          borderRadius: BorderRadius.circular(width * 0.13),
          border: Border.all(
              color: isBack ? Colors.white : _maroon.withAlpha(120),
              width: isBack ? 2.5 : 1),
          boxShadow: const [
            BoxShadow(
                color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: isBack
            ? Center(
                child: Transform.rotate(
                  angle: -pi / 7,
                  child: Text('WHOT',
                      style: TextStyle(
                          fontSize: width * 0.24,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          color: Colors.white)),
                ),
              )
            : Stack(
                children: [
                  Positioned(
                      left: width * 0.09,
                      top: width * 0.05,
                      child: _number(number)),
                  Positioned(
                    right: width * 0.09,
                    bottom: width * 0.05,
                    child: RotatedBox(quarterTurns: 2, child: _number(number)),
                  ),
                  Center(
                    child: card == 'w20'
                        ? Text('WHOT',
                            style: TextStyle(
                                fontSize: width * 0.25,
                                fontWeight: FontWeight.w900,
                                fontStyle: FontStyle.italic,
                                color: _maroon))
                        : SizedBox.square(
                            dimension: width * 0.52,
                            child: CustomPaint(
                                painter: ShapePainter(Whot.shapeOf(card))),
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _number(String text) => Text(text,
      style: TextStyle(
          fontSize: width * 0.25,
          height: 1.15,
          fontWeight: FontWeight.w800,
          color: _maroon));
}

class ShapePainter extends CustomPainter {
  const ShapePainter(this.shape);

  final String shape;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = _maroon;
    final (w, h) = (size.width, size.height);
    switch (shape) {
      case 'c':
        canvas.drawOval(Offset.zero & size, paint);
      case 's':
        canvas.drawRect(Offset.zero & size, paint);
      case 't':
        canvas.drawPath(
            Path()
              ..moveTo(w / 2, 0)
              ..lineTo(w, h)
              ..lineTo(0, h)
              ..close(),
            paint);
      case 'x':
        canvas
          ..drawRect(Rect.fromLTWH(w * 0.32, 0, w * 0.36, h), paint)
          ..drawRect(Rect.fromLTWH(0, h * 0.32, w, h * 0.36), paint);
      case 'r':
        final star = Path();
        for (var i = 0; i < 10; i++) {
          final r = (i.isEven ? 0.54 : 0.23) * w;
          final a = -pi / 2 + i * pi / 5;
          final p = Offset(w / 2 + r * cos(a), h * 0.53 + r * sin(a));
          i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(star..close(), paint);
    }
  }

  @override
  bool shouldRepaint(ShapePainter old) => old.shape != shape;
}
