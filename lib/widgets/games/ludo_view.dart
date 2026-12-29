import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/ludo.dart';
import '../../theme.dart';
import '../motion.dart';
import 'play_parts.dart';

/// Green, yellow, blue and red.
const ludoColors = [
  Color(0xFF1E9E54),
  Color(0xFFE0A100),
  Color(0xFF2F6BFF),
  Color(0xFFD4303A),
];

/// Column and row of each square of the shared path, on a board of 15 by 15.
const _path = [
  (1, 6), (2, 6), (3, 6), (4, 6), (5, 6), //
  (6, 5), (6, 4), (6, 3), (6, 2), (6, 1), (6, 0), //
  (7, 0), //
  (8, 0), (8, 1), (8, 2), (8, 3), (8, 4), (8, 5), //
  (9, 6), (10, 6), (11, 6), (12, 6), (13, 6), (14, 6), //
  (14, 7), //
  (14, 8), (13, 8), (12, 8), (11, 8), (10, 8), (9, 8), //
  (8, 9), (8, 10), (8, 11), (8, 12), (8, 13), (8, 14), //
  (7, 14), //
  (6, 14), (6, 13), (6, 12), (6, 11), (6, 10), (6, 9), //
  (5, 8), (4, 8), (3, 8), (2, 8), (1, 8), (0, 8), //
  (0, 7), (0, 6), //
];

/// Corners of the four bases.
const _bases = [(0, 0), (9, 0), (9, 9), (0, 9)];

/// The squares of somebody's own colour. The first is next to the path.
(int, int) _lane(int seat, int i) => switch (seat) {
      0 => (1 + i, 7),
      1 => (7, 1 + i),
      2 => (13 - i, 7),
      _ => (7, 13 - i),
    };

/// The middle of the square a piece is on, in squares.
Offset ludoSpot(int seat, int steps, int piece) {
  if (steps < 0) {
    final (x, y) = _bases[seat];
    return Offset(x + 2.0 + 2 * (piece % 2), y + 2.0 + 2 * (piece ~/ 2));
  }
  final shared = Ludo.square(seat, steps);
  if (shared != null) {
    final (x, y) = _path[shared];
    return Offset(x + 0.5, y + 0.5);
  }
  if (steps < Ludo.home) {
    final (x, y) = _lane(seat, steps - 51);
    return Offset(x + 0.5, y + 0.5);
  }
  return const [
    Offset(6.6, 7.5),
    Offset(7.5, 6.6),
    Offset(8.4, 7.5),
    Offset(7.5, 8.4),
  ][seat];
}

class LudoView extends StatefulWidget {
  const LudoView(this.table, {super.key});

  final GameTable table;

  @override
  State<LudoView> createState() => _LudoViewState();
}

class _LudoViewState extends State<LudoView> {
  static final _random = Random();
  bool _busy = false;

  GameTable get table => widget.table;

  Future<void> _roll() async {
    if (_busy) return;
    setState(() => _busy = true);
    await table.move((m) => Ludo.roll(m, table.myId, _random));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _move(int piece) async {
    if (_busy) return;
    setState(() => _busy = true);
    await table.move((m) => Ludo.move(m, table.myId, piece));
    if (mounted) setState(() => _busy = false);
  }

  List<Widget> _pieces(double cell) {
    final m = table.match;
    final spots = <Offset, int>{};
    final result = <Widget>[];
    for (final id in m.players) {
      final seat = Ludo.seat(m, id);
      for (final (i, steps) in Ludo.pieces(m, id).indexed) {
        final spot = ludoSpot(seat, steps, i);
        // Several pieces on one square stand a little apart.
        final before = spots.update(spot, (n) => n + 1, ifAbsent: () => 0);
        final at = spot + Offset(0.16, -0.16) * before.toDouble();
        final can =
            id == table.myId && table.isMyTurn && Ludo.canMove(m, id, i);
        final size = cell * 0.8;
        // A finger needs more room than one square.
        final touch = max(cell * 1.3, 34.0);
        result.add(AnimatedPositioned(
          key: ValueKey('$id$i'),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeInOutCubic,
          left: at.dx * cell - touch / 2,
          top: at.dy * cell - touch / 2,
          width: touch,
          height: touch,
          child: IgnorePointer(
            ignoring: !can,
            child: Pressable(
              label: '${table.name(id)}, piece ${i + 1}',
              onTap: can ? () => _move(i) : null,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: can ? size * 1.15 : size,
                  height: can ? size * 1.15 : size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ludoColors[seat],
                    border: Border.all(
                        color: can ? Colors.black : Colors.white,
                        width: can ? 3 : 2),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x55000000),
                          blurRadius: 3,
                          offset: Offset(0, 1)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ));
      }
    }
    // The ones you can move are on top.
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final m = table.match;
    final canRoll = table.isMyTurn && Ludo.dice(m) == 0;
    return Column(
      children: [
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          runSpacing: 8,
          children: [
            for (final id in m.players)
              Seat(
                table: table,
                userId: id,
                color: ludoColors[Ludo.seat(m, id)],
                detail:
                    '${Ludo.pieces(m, id).where((p) => p == Ludo.home).length} home',
              ),
          ],
        ),
        News(table.tell(Ludo.news(m))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: LayoutBuilder(
                  builder: (context, box) => Stack(
                    children: [
                      const Positioned.fill(
                          child: CustomPaint(painter: _BoardPainter())),
                      ..._pieces(box.maxWidth / 15),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Pressable(
              label:
                  canRoll ? 'Roll the die' : 'The die shows ${Ludo.shown(m)}',
              onTap: canRoll && !_busy ? _roll : null,
              child: Die(Ludo.shown(m), isReady: canRoll),
            ),
            const SizedBox(width: 16),
            Flexible(
              child: Text(
                  !table.isMyTurn
                      ? m.isDone
                          ? 'Finished'
                          : 'Wait for ${table.name(m.turn)}…'
                      : canRoll
                          ? 'Your turn. Tap the die.'
                          : 'Choose a piece to move.',
                  style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      color: table.isMyTurn ? colors.tint : colors.text)),
            ),
          ],
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}

class Die extends StatelessWidget {
  const Die(this.value, {super.key, required this.isReady});

  final int value;
  final bool isReady;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 62,
        height: 62,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: isReady ? AppColors.accent : const Color(0xFFCDD1DA),
              width: isReady ? 3.5 : 1.5),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (child, a) =>
              RotationTransition(turns: a, child: child),
          child: CustomPaint(
              key: ValueKey(value),
              size: const Size.square(55),
              painter: _DotsPainter(value)),
        ),
      );
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter(this.value);

  final int value;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF20232B);
    const a = 0.26, b = 0.5, c = 0.74;
    const corners = [(a, a), (c, c), (a, c), (c, a), (a, b), (c, b)];
    final dots = [
      if (value.isOdd) (b, b),
      ...corners.take(value - value % 2),
    ];
    for (final (x, y) in dots) {
      canvas.drawCircle(
          Offset(x * size.width, y * size.height), size.width * 0.085, paint);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.value != value;
}

class _BoardPainter extends CustomPainter {
  const _BoardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 15;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xFFC9CDD6);
    Rect at((int, int) p) =>
        Rect.fromLTWH(p.$1 * cell, p.$2 * cell, cell, cell);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);

    for (final (seat, (x, y)) in _bases.indexed) {
      final base = Rect.fromLTWH(x * cell, y * cell, cell * 6, cell * 6);
      canvas
        ..drawRect(base, Paint()..color = ludoColors[seat])
        ..drawRRect(
            RRect.fromRectAndRadius(
                base.deflate(cell * 0.9), Radius.circular(cell * 0.7)),
            Paint()..color = Colors.white);
      for (var i = 0; i < 4; i++) {
        canvas.drawCircle(ludoSpot(seat, -1, i) * cell, cell * 0.62,
            Paint()..color = ludoColors[seat].withAlpha(60));
      }
    }
    for (final (i, p) in _path.indexed) {
      if (i % 13 == 0) {
        canvas.drawRect(at(p), Paint()..color = ludoColors[i ~/ 13]);
      } else if (Ludo.safe.contains(i)) {
        canvas.drawRect(at(p), Paint()..color = const Color(0xFFD5D9E2));
      }
      canvas.drawRect(at(p), line);
    }
    for (var seat = 0; seat < 4; seat++) {
      for (var i = 0; i < 5; i++) {
        canvas
          ..drawRect(at(_lane(seat, i)), Paint()..color = ludoColors[seat])
          ..drawRect(at(_lane(seat, i)), line);
      }
    }
    // The four triangles in the middle.
    final middle = Offset(7.5 * cell, 7.5 * cell);
    final corners = [
      Offset(6 * cell, 9 * cell),
      Offset(6 * cell, 6 * cell),
      Offset(9 * cell, 6 * cell),
      Offset(9 * cell, 9 * cell),
    ];
    for (var seat = 0; seat < 4; seat++) {
      canvas.drawPath(
          Path()
            ..moveTo(middle.dx, middle.dy)
            ..lineTo(corners[seat].dx, corners[seat].dy)
            ..lineTo(corners[(seat + 1) % 4].dx, corners[(seat + 1) % 4].dy)
            ..close(),
          Paint()..color = ludoColors[seat]);
    }
  }

  @override
  bool shouldRepaint(_BoardPainter old) => false;
}
