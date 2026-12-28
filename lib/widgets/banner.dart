import 'package:flutter/material.dart';

/// Colours behind the photo on a profile. A profile saves the position in this
/// list, so only add new ones at the end.
const profileBanners = [
  [Color(0xFF2F6BFF), Color(0xFF7A4DF3)],
  [Color(0xFFFF7A59), Color(0xFFD6296B)],
  [Color(0xFF0FA47F), Color(0xFF0B6FA8)],
  [Color(0xFF7A2BC4), Color(0xFFE0457F)],
  [Color(0xFFE59A1C), Color(0xFFD4513A)],
  [Color(0xFF232B4A), Color(0xFF5B6BB0)],
  [Color(0xFF2B7A4B), Color(0xFFA3B83A)],
  [Color(0xFF30333D), Color(0xFF757C90)],
];

/// The coloured top of a profile, with soft rings like a ping.
class ProfileBanner extends StatelessWidget {
  const ProfileBanner(this.index, {super.key});

  final int index;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter:
            _BannerPainter(profileBanners[index.abs() % profileBanners.length]),
        size: Size.infinite,
      );
}

class _BannerPainter extends CustomPainter {
  const _BannerPainter(this.colors);

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.clipRect(area);
    canvas.drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors)
              .createShader(area));
    for (var i = 1; i <= 7; i++) {
      canvas.drawCircle(
          Offset(size.width * 0.86, size.height * 0.15),
          i * 34,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Colors.white.withAlpha(70 - i * 8));
    }
  }

  @override
  bool shouldRepaint(_BannerPainter old) => old.colors != colors;
}
