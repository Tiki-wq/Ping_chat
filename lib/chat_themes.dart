import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'theme.dart';

/// The colours of one chat. Everyone in the chat sees the same theme.
class ChatTheme {
  const ChatTheme(this.id, this.name, this.top, this.bottom, {this.wall});

  final String id;
  final String name;

  /// Top and bottom colour of your own bubbles.
  final Color top;
  final Color bottom;

  /// The colour the wallpaper is made from. Null means no wallpaper.
  final Color? wall;

  static const standard =
      ChatTheme('', 'Ping', AppColors.bubbleTop, AppColors.bubbleBottom);

  static const all = [
    standard,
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
  ];

  static ChatTheme byId(String id) =>
      all.firstWhere((t) => t.id == id, orElse: () => standard);
}

/// The soft gradient and pattern behind the messages.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper(
      {super.key, required this.theme, required this.child, this.photo});

  final ChatTheme theme;

  /// Your own photo, which is shown in place of the pattern.
  final Uint8List? photo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    if (photo != null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(photo,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          // Dimmed a little at night.
          if (Theme.of(context).brightness == Brightness.dark)
            const ColoredBox(color: Color(0x59000000)),
          child,
        ],
      );
    }
    final wall = theme.wall;
    if (wall == null) return child;
    return CustomPaint(
      painter: _WallpaperPainter(wall, AppColors.of(context)),
      child: child,
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  const _WallpaperPainter(this.wall, this.colors);

  final Color wall;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final isDark = colors == AppColors.dark;
    Color mix(double amount) =>
        Color.lerp(colors.background, wall, amount) ?? colors.background;
    final area = Offset.zero & size;
    canvas.clipRect(area);
    canvas.drawRect(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [mix(isDark ? 0.10 : 0.09), mix(isDark ? 0.22 : 0.24)],
        ).createShader(area),
    );
    // Rows of small speech bubbles, every second one turned around.
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round
      ..color = wall.withAlpha(isDark ? 38 : 52);
    const step = 74.0;
    var row = 0;
    for (var y = 26.0; y < size.height + step; y += step) {
      var column = row;
      for (var x = row.isEven ? 22.0 : 59.0; x < size.width + step; x += step) {
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(column.isEven ? -0.22 : 0.18);
        if (column.isOdd) canvas.scale(-1, 1);
        canvas.drawPath(_bubble, line);
        canvas.restore();
        column++;
      }
      row++;
    }
  }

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
      old.wall != wall || old.colors != colors;
}
