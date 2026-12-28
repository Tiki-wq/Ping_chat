import 'dart:math';

import 'package:flutter/material.dart';

import 'emoji_text.dart';

/// Slowly moving colours behind a call.
class CallBackdrop extends StatefulWidget {
  const CallBackdrop({super.key, required this.color});

  final Color color;

  @override
  State<CallBackdrop> createState() => _CallBackdropState();
}

class _CallBackdropState extends State<CallBackdrop>
    with SingleTickerProviderStateMixin {
  late final _move =
      AnimationController(vsync: this, duration: const Duration(seconds: 14));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _move.stop() : _move.repeat();
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(painter: _BackdropPainter(_move, widget.color)),
      );
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.move, this.color) : super(repaint: move);

  final Animation<double> move;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const base = Color(0xFF0E1224);
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    final turn = move.value * 2 * pi;
    void glow(double x, double y, double radius, Color shade) {
      final area = Rect.fromCircle(
          center: Offset(size.width * x, size.height * y),
          radius: size.longestSide * radius);
      canvas.drawRect(
          Offset.zero & size,
          Paint()
            ..shader = RadialGradient(colors: [shade, shade.withAlpha(0)])
                .createShader(area));
    }

    glow(0.25 + 0.15 * sin(turn), 0.2 + 0.08 * cos(turn), 0.55,
        color.withAlpha(120));
    glow(0.8 + 0.12 * cos(turn), 0.75 + 0.1 * sin(turn), 0.5,
        HSLColor.fromColor(color).withLightness(0.3).toColor().withAlpha(150));
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.color != color;
}

/// Rings that spread out from a picture, like a ping, while a phone rings.
class PingRings extends StatefulWidget {
  const PingRings({
    super.key,
    required this.child,
    required this.size,
    this.active = true,
    this.color = Colors.white,
  });

  final Widget child;
  final double size;
  final bool active;
  final Color color;

  @override
  State<PingRings> createState() => _PingRingsState();
}

class _PingRingsState extends State<PingRings>
    with SingleTickerProviderStateMixin {
  late final _spread = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));

  void _start() => widget.active && !MediaQuery.disableAnimationsOf(context)
      ? _spread.repeat()
      : _spread.stop();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(PingRings old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _start();
  }

  @override
  void dispose() {
    _spread.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: widget.active
            ? _RingsPainter(_spread, widget.size / 2, widget.color)
            : null,
        child: SizedBox.square(dimension: widget.size, child: widget.child),
      );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.spread, this.radius, this.color) : super(repaint: spread);

  final Animation<double> spread;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final t = (spread.value + i / 3) % 1;
      canvas.drawCircle(
          size.center(Offset.zero),
          radius * (1 + 0.85 * Curves.easeOut.transform(t)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 * (1 - t) + 0.5
            ..color = color.withAlpha((110 * (1 - t)).round()));
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.radius != radius || old.color != color;
}

/// An emoji that floats up and fades away.
class FloatingEmoji extends StatelessWidget {
  const FloatingEmoji({
    super.key,
    required this.emoji,
    required this.fromRight,
    required this.seed,
    required this.onDone,
  });

  final String emoji;
  final bool fromRight;
  final int seed;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final random = Random(seed);
    final x = (fromRight ? 0.62 : 0.08) + random.nextDouble() * 0.24;
    final sway = 14 + random.nextDouble() * 16;
    return Positioned.fill(
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 2400),
          onEnd: onDone,
          builder: (_, t, child) => Align(
            alignment: Alignment(x * 2 - 1, 0.62 - 1.2 * t),
            child: Transform.translate(
              offset: Offset(sin(t * 3 * pi) * sway, 0),
              child: Opacity(
                opacity: (t < 0.7 ? 1.0 : (1 - t) / 0.3).clamp(0.0, 1.0),
                child: Transform.scale(
                    scale: Curves.elasticOut
                        .transform((t * 3).clamp(0.0, 1.0))
                        .clamp(0.0, 1.4),
                    child: child),
              ),
            ),
          ),
          child: EmojiText(emoji, style: const TextStyle(fontSize: 52)),
        ),
      ),
    );
  }
}
