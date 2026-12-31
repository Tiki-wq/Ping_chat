import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../own_stickers.dart';

/// A photo that somebody turned into a sticker.
class OwnStickerView extends StatelessWidget {
  const OwnStickerView(
      {super.key, required this.look, required this.photo, this.size});

  final StickerLook look;
  final Uint8List photo;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final free = look.shape == StickerShape.none;
    final image = Image.memory(photo,
        fit: free ? BoxFit.contain : BoxFit.cover,
        alignment: Alignment(look.x, look.y),
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => const ColoredBox(
            color: Color(0xFFC9CEDA),
            child: Icon(Icons.broken_image_outlined,
                color: Colors.white, size: 60)));
    const inner = 200 - _Border.width * 2;
    final zoomed = OverflowBox(
      minWidth: inner * look.zoom,
      maxWidth: inner * look.zoom,
      minHeight: inner * look.zoom,
      maxHeight: inner * look.zoom,
      alignment: Alignment(look.x, look.y),
      child: image,
    );
    return Semantics(
      label: look.words.isEmpty ? 'Sticker' : 'Sticker: ${look.words}',
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        // Drawn at one size and then scaled, so it looks the same anywhere.
        child: FittedBox(
          child: MediaQuery.withNoTextScaling(
            child: SizedBox.square(
              dimension: 200,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (!free)
                    Positioned.fill(
                        child: CustomPaint(painter: _Border(look.shape))),
                  Positioned.fill(
                    left: _Border.width,
                    top: _Border.width,
                    right: _Border.width,
                    bottom: _Border.width,
                    child: free
                        ? ClipRect(child: zoomed)
                        : ClipPath(clipper: _Cut(look.shape), child: zoomed),
                  ),
                  if (look.words.isNotEmpty)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 6,
                      child: Center(child: _words()),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _words() => Transform.rotate(
        angle: -0.04,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 5, 13, 7),
          decoration: BoxDecoration(
            color: const Color(0xFF111318),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white, width: 4),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(look.words,
                maxLines: 1,
                style: const TextStyle(
                    fontSize: 25,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white)),
          ),
        ),
      );
}

Path stickerPath(StickerShape shape, Rect r) {
  switch (shape) {
    case StickerShape.circle:
      return Path()..addOval(r);
    case StickerShape.heart:
      Offset at(double x, double y) =>
          Offset(r.left + r.width * x, r.top + r.height * y);
      final path = Path()..moveTo(at(0.5, 0.98).dx, at(0.5, 0.98).dy);
      void curve(Offset a, Offset b, Offset c) =>
          path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
      curve(at(0.18, 0.76), at(0, 0.56), at(0, 0.32));
      curve(at(0, 0.13), at(0.13, 0.02), at(0.27, 0.02));
      curve(at(0.38, 0.02), at(0.46, 0.08), at(0.5, 0.17));
      curve(at(0.54, 0.08), at(0.62, 0.02), at(0.73, 0.02));
      curve(at(0.87, 0.02), at(1, 0.13), at(1, 0.32));
      curve(at(1, 0.56), at(0.82, 0.76), at(0.5, 0.98));
      return path..close();
    case StickerShape.flower:
      final path = Path();
      const steps = 180;
      for (var i = 0; i < steps; i++) {
        final angle = 2 * pi * i / steps;
        final far = 0.93 + 0.07 * cos(angle * 10);
        final p = r.center +
            Offset(cos(angle) * r.width / 2, sin(angle) * r.height / 2) * far;
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      return path..close();
    case StickerShape.round || StickerShape.none:
      return Path()
        ..addRRect(
            RRect.fromRectAndRadius(r, Radius.circular(r.shortestSide * 0.2)));
  }
}

class _Cut extends CustomClipper<Path> {
  const _Cut(this.shape);

  final StickerShape shape;

  @override
  Path getClip(Size size) => stickerPath(shape, Offset.zero & size);

  @override
  bool shouldReclip(_Cut old) => old.shape != shape;
}

/// The white edge around the photo, with a soft shadow.
class _Border extends CustomPainter {
  const _Border(this.shape);

  static const width = 9.0;
  final StickerShape shape;

  @override
  void paint(Canvas canvas, Size size) {
    final path = stickerPath(shape, (Offset.zero & size).deflate(width));
    canvas.drawPath(
        path.shift(const Offset(0, 2)),
        Paint()
          ..color = const Color(0x40000000)
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = width * 1.6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = width * 1.5);
  }

  @override
  bool shouldRepaint(_Border old) => old.shape != shape;
}
