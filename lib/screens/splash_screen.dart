import 'dart:math';

import 'package:flutter/material.dart';

import '../widgets/person_tile.dart';

/// The start of the app: the logo drops in, sends out a ping, the name rises
/// up letter by letter, and then a circle opens onto the chats.
class Splash extends StatefulWidget {
  const Splash({
    super.key,
    required this.ready,
    required this.app,
    this.error,
    this.onRetry,
  });

  /// True once the app behind it can be shown.
  final bool ready;
  final WidgetBuilder app;

  /// Set if Ping could not start.
  final String? error;
  final VoidCallback? onRetry;

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with TickerProviderStateMixin {
  static const _name = 'Ping';

  late final _intro = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500));
  late final _rings = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800));
  late final _reveal = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));

  bool _started = false;
  bool _gone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Respect the phone's "reduce motion" setting.
    if (MediaQuery.disableAnimationsOf(context)) {
      _intro.value = 1;
      _maybeReveal();
    } else {
      _rings.repeat();
      _intro.forward().whenComplete(_maybeReveal);
    }
  }

  @override
  void didUpdateWidget(Splash old) {
    super.didUpdateWidget(old);
    _maybeReveal();
  }

  void _maybeReveal() {
    if (!mounted || !widget.ready || !_intro.isCompleted) return;
    if (_reveal.isAnimating || _gone) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _gone = true);
      return;
    }
    // One frame later, so the first chats are drawn before the circle opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _reveal.isAnimating || _gone) return;
      _reveal.forward().whenComplete(() {
        _rings.stop();
        if (mounted) setState(() => _gone = true);
      });
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _rings.dispose();
    _reveal.dispose();
    super.dispose();
  }

  double _part(double from, double to, Curve curve) =>
      Interval(from, to, curve: curve).transform(_intro.value);

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        if (widget.ready) widget.app(context),
        if (!_gone)
          IgnorePointer(
            ignoring: _reveal.isAnimating,
            child: AnimatedBuilder(
              animation: Listenable.merge([_intro, _rings, _reveal]),
              builder: (context, _) => ClipPath(
                clipper: _HoleClipper(
                    Curves.easeInOutCubic.transform(_reveal.value)),
                child: _scene(),
              ),
            ),
          ),
      ],
    );
  }

  Widget _scene() {
    final logo = _part(0, 0.5, Curves.elasticOut);
    final fade = 1 - _reveal.value;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4B86FF), Color(0xFF2F6BFF), Color(0xFF5B3FE0)],
        ),
      ),
      child: CustomPaint(
        painter: _PingPainter(_rings.value, _part(0.2, 0.5, Curves.easeOut)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Material(
            type: MaterialType.transparency,
            child: Opacity(
              opacity: fade.clamp(0.0, 1.0),
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment.center,
                    child: Transform.scale(
                      scale: (0.3 + 0.7 * logo) * (1 + _reveal.value * 0.5),
                      child: Transform.rotate(
                        angle: (1 - logo) * -0.5,
                        child: Opacity(
                          opacity: _part(0, 0.12, Curves.easeOut),
                          child: Container(
                            width: 116,
                            height: 116,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(32),
                              boxShadow: const [
                                BoxShadow(
                                    color: Color(0x40000000),
                                    blurRadius: 30,
                                    offset: Offset(0, 12)),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(32),
                              child: Image.asset('assets/logo.png',
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: const Alignment(0, 0.36),
                    child: Semantics(
                      label: _name,
                      excludeSemantics: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < _name.length; i++) _letter(i),
                        ],
                      ),
                    ),
                  ),
                  if (widget.error != null)
                    Align(
                      alignment: const Alignment(0, 0.72),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(widget.error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 16)),
                            const SizedBox(height: 14),
                            PillButton('Try again',
                                quiet: true, onTap: widget.onRetry),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _letter(int i) {
    final from = 0.42 + i * 0.09;
    final t = _part(from, min(1, from + 0.3), Curves.easeOutBack);
    return Opacity(
      opacity: _part(from, min(1, from + 0.15), Curves.easeOut),
      child: Transform.translate(
        offset: Offset(0, 34 * (1 - t)),
        child: Text(_name[i],
            style: const TextStyle(
                color: Colors.white,
                fontSize: 44,
                letterSpacing: 1,
                fontWeight: FontWeight.w800)),
      ),
    );
  }
}

/// Rings spreading out from the logo.
class _PingPainter extends CustomPainter {
  const _PingPainter(this.time, this.strength);

  final double time;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength == 0) return;
    for (var i = 0; i < 3; i++) {
      final t = (time + i / 3) % 1;
      canvas.drawCircle(
          size.center(Offset.zero),
          58 + Curves.easeOut.transform(t) * size.shortestSide * 0.55,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * (1 - t) + 0.5
            ..color =
                Colors.white.withAlpha((120 * (1 - t) * strength).round()));
    }
  }

  @override
  bool shouldRepaint(_PingPainter old) =>
      old.time != time || old.strength != strength;
}

/// Cuts a growing circle out of the middle.
class _HoleClipper extends CustomClipper<Path> {
  const _HoleClipper(this.open);

  final double open;

  @override
  Path getClip(Size size) {
    final all = Path()..addRect(Offset.zero & size);
    if (open == 0) return all;
    final radius =
        open * sqrt(size.width * size.width + size.height * size.height) / 2;
    return Path.combine(
        PathOperation.difference,
        all,
        Path()
          ..addOval(Rect.fromCircle(
              center: size.center(Offset.zero), radius: radius)));
  }

  @override
  bool shouldReclip(_HoleClipper old) => old.open != open;
}
