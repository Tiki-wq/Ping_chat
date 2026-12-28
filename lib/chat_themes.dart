import 'dart:math';

import 'package:flutter/material.dart';

import 'theme.dart';
import 'wallpapers.dart';

/// The small shapes on a wallpaper.
enum WallPattern {
  bubbles('Bubbles'),
  stars('Stars'),
  hearts('Hearts'),
  waves('Waves'),
  dots('Dots'),
  rings('Rings');

  const WallPattern(this.label);

  final String label;
}

/// The colours of one chat. Everyone in the chat sees the same theme.
class ChatTheme {
  const ChatTheme(this.id, this.name, this.top, this.bottom,
      {this.wall, this.wall2, this.pattern = WallPattern.bubbles});

  final String id;
  final String name;

  /// Top and bottom colour of your own bubbles.
  final Color top;
  final Color bottom;

  /// The colours the wallpaper is made from. Null means no wallpaper.
  final Color? wall;
  final Color? wall2;
  final WallPattern pattern;

  /// Follows the colour you chose for the app.
  static ChatTheme get standard =>
      ChatTheme('', 'Ping', AppColors.chosen.top, AppColors.chosen.bottom);

  static List<ChatTheme> get all => [standard, ..._more];

  static const _more = [
    ChatTheme('sunset', 'Sunset', Color(0xFFC6414F), Color(0xFFB02A5B),
        wall: Color(0xFFFF8A5B)),
    ChatTheme('forest', 'Forest', Color(0xFF23824A), Color(0xFF166238),
        wall: Color(0xFF4FAF6E)),
    ChatTheme('ocean', 'Ocean', Color(0xFF0E7C93), Color(0xFF075C78),
        wall: Color(0xFF2FB3C9)),
    ChatTheme('berry', 'Berry', Color(0xFFB13391), Color(0xFF86206F),
        wall: Color(0xFFE07AC6)),
    ChatTheme('grape', 'Grape', Color(0xFF7452E0), Color(0xFF5535BE),
        wall: Color(0xFF9B86F5)),
    ChatTheme('cocoa', 'Cocoa', Color(0xFF93603A), Color(0xFF6F4323),
        wall: Color(0xFFC79A6E)),
    ChatTheme('ink', 'Ink', Color(0xFF4A5266), Color(0xFF2C3242),
        wall: Color(0xFF8790A6)),
    ChatTheme('aurora', 'Aurora', Color(0xFF0F7F6E), Color(0xFF5A3FC0),
        wall: Color(0xFF35D0B0),
        wall2: Color(0xFF8A6BFF),
        pattern: WallPattern.waves),
    ChatTheme('galaxy', 'Galaxy', Color(0xFF6A3FD0), Color(0xFF2E2A7A),
        wall: Color(0xFF7A5CFF),
        wall2: Color(0xFFD65CFF),
        pattern: WallPattern.stars),
    ChatTheme('love', 'Love', Color(0xFFD62F62), Color(0xFFB01E6E),
        wall: Color(0xFFFF7A9C),
        wall2: Color(0xFFFFB07A),
        pattern: WallPattern.hearts),
    ChatTheme('candy', 'Candy', Color(0xFFC93A86), Color(0xFF7A45D6),
        wall: Color(0xFFFF8AC6),
        wall2: Color(0xFF8AC4FF),
        pattern: WallPattern.dots),
    ChatTheme('citrus', 'Citrus', Color(0xFFB65A00), Color(0xFF93480A),
        wall: Color(0xFFFFB636),
        wall2: Color(0xFFA6D94A),
        pattern: WallPattern.rings),
    ChatTheme('mint', 'Mint', Color(0xFF14806A), Color(0xFF0C6257),
        wall: Color(0xFF6FE3C4),
        wall2: Color(0xFF7AC8FF),
        pattern: WallPattern.dots),
    ChatTheme('midnight', 'Midnight', Color(0xFF3553B5), Color(0xFF1D2C6B),
        wall: Color(0xFF4C6FE0),
        wall2: Color(0xFF1FB6D6),
        pattern: WallPattern.rings),
    ChatTheme('rose', 'Rose gold', Color(0xFFA9556A), Color(0xFF86404F),
        wall: Color(0xFFE9A0A8),
        wall2: Color(0xFFF2C59B),
        pattern: WallPattern.waves),
  ];

  static ChatTheme byId(String id) =>
      all.firstWhere((t) => t.id == id, orElse: () => standard);
}

/// The soft gradient and pattern behind the messages, or your own background
/// for this chat.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper(
      {super.key, required this.theme, this.own, required this.child});

  final ChatTheme theme;
  final Wallpaper? own;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final own = this.own;
    final photo = own?.photo;
    if (photo != null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(photo,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          // Keeps the times and names readable on any photo.
          ColoredBox(color: colors.background.withAlpha(150)),
          child,
        ],
      );
    }
    if (own != null && own.pattern == null) return child; // Plain.
    final wall = theme.wall ?? (own == null ? null : AppColors.accent);
    if (wall == null) return child;
    return CustomPaint(
      painter: _WallpaperPainter(
          wall, theme.wall2 ?? wall, own?.pattern ?? theme.pattern, colors),
      child: child,
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  const _WallpaperPainter(this.wall, this.wall2, this.pattern, this.colors);

  final Color wall;
  final Color wall2;
  final WallPattern pattern;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final isDark = colors.isDark;
    Color mix(Color color, double amount) =>
        Color.lerp(colors.background, color, amount) ?? colors.background;
    final area = Offset.zero & size;
    canvas.clipRect(area);
    canvas.drawRect(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            mix(wall, isDark ? 0.12 : 0.11),
            mix(wall2, isDark ? 0.24 : 0.26)
          ],
        ).createShader(area),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round
      ..color = wall.withAlpha(isDark ? 38 : 52);
    if (pattern == WallPattern.waves) {
      _paintWaves(canvas, size, line);
      return;
    }
    final (shape, step) = switch (pattern) {
      WallPattern.stars => (_star, 66.0),
      WallPattern.hearts => (_heart, 68.0),
      WallPattern.dots => (_dot, 34.0),
      WallPattern.rings => (_rings, 78.0),
      _ => (_bubble, 74.0),
    };
    if (pattern == WallPattern.dots) line.style = PaintingStyle.fill;
    // Rows of small shapes, every second one turned around.
    var row = 0;
    for (var y = 26.0; y < size.height + step; y += step) {
      var column = row;
      for (var x = row.isEven ? 22.0 : 22 + step / 2;
          x < size.width + step;
          x += step) {
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(column.isEven ? -0.22 : 0.18);
        if (column.isOdd) canvas.scale(-1, 1);
        canvas.drawPath(shape, line);
        canvas.restore();
        column++;
      }
      row++;
    }
  }

  void _paintWaves(Canvas canvas, Size size, Paint line) {
    for (var y = 20.0; y < size.height + 30; y += 34) {
      final path = Path()..moveTo(-20, y);
      for (var x = -20.0; x < size.width + 20; x += 60) {
        path
          ..relativeQuadraticBezierTo(15, -14, 30, 0)
          ..relativeQuadraticBezierTo(15, 14, 30, 0);
      }
      canvas.drawPath(path, line);
    }
  }

  static final _star = () {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final radius = i.isEven ? 11.0 : 4.8;
      final angle = -pi / 2 + i * pi / 5;
      final x = radius * cos(angle), y = radius * sin(angle);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    return path..close();
  }();

  static final _heart = Path()
    ..moveTo(0, 10)
    ..cubicTo(-16, -1, -9, -13, 0, -5)
    ..cubicTo(9, -13, 16, -1, 0, 10)
    ..close();

  static final _dot = Path()
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 3));

  static final _rings = Path()
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 5))
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 12))
    ..addOval(Rect.fromCircle(center: Offset.zero, radius: 19));

  static final _bubble = Path()
    ..moveTo(-7, -9)
    ..lineTo(7, -9)
    ..quadraticBezierTo(13, -9, 13, -3)
    ..lineTo(13, 1)
    ..quadraticBezierTo(13, 7, 7, 7)
    ..lineTo(-3, 7)
    ..lineTo(-10, 12)
    ..lineTo(-9, 6.5)
    ..quadraticBezierTo(-13, 5, -13, 1)
    ..lineTo(-13, -3)
    ..quadraticBezierTo(-13, -9, -7, -9)
    ..close();

  @override
  bool shouldRepaint(_WallpaperPainter old) =>
      old.wall != wall ||
      old.wall2 != wall2 ||
      old.pattern != pattern ||
      old.colors != colors;
}
