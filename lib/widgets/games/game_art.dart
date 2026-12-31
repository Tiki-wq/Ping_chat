import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/match.dart';

/// The colours of a game's cards.
class GameLook {
  const GameLook(this.ground, this.ink, this.button);

  final Color ground;
  final Color ink;

  /// Behind white words.
  final Color button;

  static GameLook of(BuildContext context, PlayKind kind) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return switch (kind) {
      PlayKind.whot => isDark
          ? const GameLook(
              Color(0xFF3D111C), Color(0xFFFBE3E8), Color(0xFFB02E50))
          : const GameLook(
              Color(0xFFF7D9DF), Color(0xFF4A0C1C), Color(0xFF7A1730)),
      PlayKind.ludo => isDark
          ? const GameLook(
              Color(0xFF14244F), Color(0xFFDDE8FF), Color(0xFF2F62F0))
          : const GameLook(
              Color(0xFFD7E4FF), Color(0xFF0E2A73), Color(0xFF2359F0)),
      PlayKind.trivia => isDark
          ? const GameLook(
              Color(0xFF0D3320), Color(0xFFD6F5E1), Color(0xFF16834A))
          : const GameLook(
              Color(0xFFCFEFD9), Color(0xFF0A4422), Color(0xFF0F7A3C)),
      PlayKind.song => isDark
          ? const GameLook(
              Color(0xFF3B2D08), Color(0xFFFFEDB8), Color(0xFF9A6A00))
          : const GameLook(
              Color(0xFFFFE59A), Color(0xFF4A3400), Color(0xFF6B4B00)),
      PlayKind.charades => isDark
          ? const GameLook(
              Color(0xFF291A5C), Color(0xFFE9E2FF), Color(0xFF7146E8))
          : const GameLook(
              Color(0xFFE3DAFF), Color(0xFF2E1475), Color(0xFF5B32D6)),
      PlayKind.debate => isDark
          ? const GameLook(
              Color(0xFF43200C), Color(0xFFFFE4D2), Color(0xFFC24A0B))
          : const GameLook(
              Color(0xFFFFD8BF), Color(0xFF5C2100), Color(0xFFB54309)),
    };
  }
}

/// The pieces of a game, such as Whot cards or a Ludo board with a die.
class GameArt extends StatelessWidget {
  const GameArt(this.kind, {super.key, this.width = 145});

  final PlayKind kind;
  final double width;

  @override
  Widget build(BuildContext context) {
    final look = GameLook.of(context, kind);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, width * 112 / 145),
        painter: _Pieces(
            kind, look, Theme.of(context).brightness == Brightness.dark),
      ),
    );
  }
}

/// Drawn on 145 by 112.
class _Pieces extends CustomPainter {
  const _Pieces(this.kind, this.look, this.isDark);

  final PlayKind kind;
  final GameLook look;
  final bool isDark;

  static const _wine = Color(0xFF7A1730);
  static const _navy = Color(0xFF0E2A73);

  static Paint _fill(Color color) => Paint()..color = color;

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static RRect _box(double x, double y, double w, double h, double r) =>
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

  void _at(
      Canvas canvas, double x, double y, double degrees, VoidCallback draw) {
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(degrees * pi / 180);
    draw();
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 145);
    switch (kind) {
      case PlayKind.whot:
        _whot(canvas);
      case PlayKind.ludo:
        _ludo(canvas);
      case PlayKind.trivia:
        _trivia(canvas);
      case PlayKind.song:
        _record(canvas);
      case PlayKind.charades:
        _masks(canvas);
      case PlayKind.debate:
        _plate(canvas);
    }
  }

  void _whot(Canvas canvas) {
    final back = isDark ? look.button : _wine;
    _at(canvas, 34, 66, -17, () {
      canvas.drawRRect(_box(-23, -33, 46, 66, 7), _fill(back));
      canvas.drawRRect(
          _box(-18, -28, 36, 56, 4), _line(const Color(0xFFF7D9DF), 1.5));
      canvas.drawPath(
          Path()
            ..moveTo(-9, -8)
            ..lineTo(-5, 8)
            ..lineTo(0, -3)
            ..lineTo(5, 8)
            ..lineTo(9, -8),
          _line(const Color(0xFFF7D9DF), 3));
    });
    _at(canvas, 111, 66, 17, () {
      _face(canvas, '7');
      final star = Path();
      for (var i = 0; i < 10; i++) {
        final r = i.isEven ? 14.0 : 6.2;
        final a = -pi / 2 + i * pi / 5;
        i == 0
            ? star.moveTo(r * cos(a), r * sin(a))
            : star.lineTo(r * cos(a), r * sin(a));
      }
      canvas.drawPath(star..close(), _fill(_wine));
    });
    _at(canvas, 72, 58, 0, () {
      _face(canvas, '5');
      canvas.drawCircle(Offset.zero, 12, _fill(_wine));
    });
  }

  void _face(Canvas canvas, String number) {
    final card = _box(-23, -33, 46, 66, 7);
    // A gap in the colour of the ground keeps the cards apart.
    canvas.drawRRect(card.inflate(1.5), _fill(look.ground));
    canvas.drawRRect(card.deflate(1), _fill(Colors.white));
    final text = TextPainter(
      text: TextSpan(
          text: number,
          style: const TextStyle(
              fontFamily: 'Figtree',
              fontSize: 12,
              height: 1,
              fontWeight: FontWeight.w800,
              color: _wine)),
      textDirection: TextDirection.ltr,
    )..layout();
    for (final turn in [0.0, 180.0]) {
      _at(canvas, 0, 0, turn, () => text.paint(canvas, const Offset(-18, -28)));
    }
    text.dispose();
  }

  void _ludo(Canvas canvas) {
    _at(canvas, 56, 58, -10, () {
      canvas.drawRRect(_box(-41, -41, 82, 82, 9), _fill(Colors.white));
      for (final (x, y, color) in const [
        (-37.0, -37.0, Color(0xFF1E9E57)),
        (7.0, -37.0, Color(0xFFF0B400)),
        (-37.0, 7.0, Color(0xFFDB3340)),
        (7.0, 7.0, Color(0xFF2F6BFF)),
      ]) {
        canvas.drawRRect(_box(x, y, 30, 30, 5), _fill(color));
        canvas.drawCircle(Offset(x + 15, y + 15), 8, _fill(Colors.white));
      }
      canvas.drawRect(const Rect.fromLTWH(-7, -7, 14, 14), _fill(_navy));
    });
    _at(canvas, 113, 74, 14, () {
      final die = _box(-19, -19, 38, 38, 9);
      canvas.drawRRect(die.inflate(2), _fill(look.ground));
      canvas.drawRRect(die, _fill(isDark ? const Color(0xFF9DBBFF) : _navy));
      for (final x in const [-9.0, 9.0]) {
        for (final y in const [-9.0, 0.0, 9.0]) {
          canvas.drawCircle(
              Offset(x, y), 3.6, _fill(isDark ? _navy : Colors.white));
        }
      }
    });
  }

  void _trivia(Canvas canvas) {
    const green = Color(0xFF138A47);
    const ink = Color(0xFF0A4422);
    _at(canvas, 72, 60, -6, () {
      final flag = _box(-54, -36, 108, 72, 10);
      canvas.drawRRect(flag, _fill(green));
      canvas.drawRect(
          const Rect.fromLTRB(-18, -36, 18, 36), _fill(Colors.white));
      canvas.drawPath(
          Path()
            ..moveTo(-10, -10)
            ..arcToPoint(const Offset(3.5, -0.5),
                radius: const Radius.circular(10), largeArc: true)
            ..cubicTo(0, 1, 0, 4, 0, 7),
          _line(ink, 7));
      canvas.drawCircle(const Offset(0, 20), 4.6, _fill(ink));
    });
  }

  void _record(Canvas canvas) {
    const middle = Offset(62, 60);
    canvas.drawCircle(middle, 43, _fill(const Color(0xFF1C1A17)));
    for (final r in const [35.0, 28.0]) {
      canvas.drawCircle(middle, r, _line(const Color(0xFF5A544A), 1.5));
    }
    canvas.drawCircle(middle, 16, _fill(const Color(0xFFE8367E)));
    canvas.drawCircle(middle, 3.5, _fill(const Color(0xFFFFE59A)));
    final arm = isDark ? const Color(0xFFF0C65A) : const Color(0xFF7A5700);
    canvas.drawCircle(const Offset(122, 26), 8, _fill(arm));
    canvas.drawPath(
        Path()
          ..moveTo(122, 26)
          ..lineTo(122, 64)
          ..lineTo(92, 82),
        _line(arm, 5));
    canvas.drawPath(
        Path()
          ..addPolygon(const [
            Offset(96, 74),
            Offset(84, 81),
            Offset(89, 90),
            Offset(101, 83),
          ], true),
        _fill(arm));
  }

  static Path _mask(double w, double top, double side, double bottom) => Path()
    ..moveTo(-w, top)
    ..quadraticBezierTo(0, top + w / 3, w, top)
    ..lineTo(w, side)
    ..quadraticBezierTo(w, bottom - 9, 0, bottom)
    ..quadraticBezierTo(-w, bottom - 9, -w, side)
    ..close();

  void _masks(Canvas canvas) {
    final sad = isDark ? const Color(0xFFCDBDFF) : const Color(0xFF2E1475);
    final sadFace = isDark ? const Color(0xFF2E1475) : const Color(0xFFE3DAFF);
    _at(canvas, 98, 62, 12, () {
      canvas.drawPath(_mask(27, -30, 0, 34), _fill(sad));
      canvas.drawPath(
          Path()
            ..moveTo(-15, -6)
            ..quadraticBezierTo(-10, -1, -5, -6)
            ..moveTo(5, -6)
            ..quadraticBezierTo(10, -1, 15, -6)
            ..moveTo(-11, 20)
            ..quadraticBezierTo(0, 10, 11, 20),
          _line(sadFace, 4));
    });
    _at(canvas, 52, 54, -10, () {
      final mask = _mask(30, -33, 0, 38);
      canvas.drawPath(mask, _line(look.ground, 5));
      canvas.drawPath(mask, _fill(const Color(0xFF7A4DF3)));
      canvas.drawPath(
          Path()
            ..moveTo(-17, -5)
            ..quadraticBezierTo(-11, -12, -5, -5)
            ..moveTo(5, -5)
            ..quadraticBezierTo(11, -12, 17, -5),
          _line(Colors.white, 4.5));
      canvas.drawPath(
          Path()
            ..moveTo(-14, 9)
            ..lineTo(14, 9)
            ..quadraticBezierTo(12, 24, 0, 24)
            ..quadraticBezierTo(-12, 24, -14, 9)
            ..close(),
          _fill(Colors.white));
    });
  }

  void _plate(Canvas canvas) {
    const middle = Offset(72, 60);
    canvas.drawCircle(middle, 45, _fill(Colors.white));
    canvas.drawCircle(middle, 36, _line(const Color(0xFFFFD8BF), 2));
    canvas.drawPath(
        Path()
          ..moveTo(44, 58)
          ..relativeCubicTo(-2, -15, 12, -24, 27, -22)
          ..relativeCubicTo(16, -3, 30, 7, 28, 22)
          ..relativeCubicTo(1, 15, -13, 25, -28, 23)
          ..relativeCubicTo(-15, 2, -28, -8, -27, -23)
          ..close(),
        _fill(const Color(0xFFE4570F)));
    final grain = _line(const Color(0xFFFFB27A), 3.2);
    for (final (x, y, dx, dy) in const [
      (56.0, 52.0, 5.0, -3.0),
      (66.0, 46.0, 5.0, 3.0),
      (79.0, 46.0, 4.0, 3.0),
      (88.0, 56.0, 3.0, 4.0),
      (60.0, 63.0, 5.0, 2.0),
      (71.0, 58.0, 5.0, -2.0),
      (82.0, 66.0, -4.0, 4.0),
      (66.0, 73.0, 5.0, -2.0),
    ]) {
      canvas.drawLine(Offset(x, y), Offset(x + dx, y + dy), grain);
    }
    for (final (x, y, turn) in const [
      (93.0, 77.0, -24.0),
      (80.0, 84.0, -6.0)
    ]) {
      _at(canvas, x, y, turn, () {
        final dodo =
            Rect.fromCenter(center: Offset.zero, width: 20, height: 14);
        canvas.drawOval(dodo, _fill(const Color(0xFFFFC933)));
        canvas.drawOval(dodo, _line(const Color(0xFFB87A00), 2));
      });
    }
    canvas.drawPath(
        Path()
          ..moveTo(50, 80)
          ..relativeQuadraticBezierTo(2, -12, 14, -10)
          ..relativeQuadraticBezierTo(-2, 11, -14, 10)
          ..close(),
        _fill(const Color(0xFF1E9E57)));
    canvas.drawPath(
        Path()
          ..moveTo(17, 30)
          ..lineTo(17, 86)
          ..moveTo(11, 30)
          ..lineTo(11, 43)
          ..quadraticBezierTo(11, 49, 17, 49)
          ..quadraticBezierTo(23, 49, 23, 43)
          ..lineTo(23, 30)
          ..moveTo(128, 86)
          ..lineTo(128, 30)
          ..quadraticBezierTo(119, 38, 120, 54)
          ..lineTo(128, 54),
        _line(look.ink, 4));
  }

  @override
  bool shouldRepaint(_Pieces old) => old.kind != kind || old.look != look;
}
