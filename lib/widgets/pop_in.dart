import 'package:flutter/material.dart';

/// Pops its child in with a small bounce the first time it appears.
class PopIn extends StatelessWidget {
  const PopIn({
    super.key,
    required this.child,
    this.animate = true,
    this.alignment = Alignment.center,
  });

  final Widget child;
  final bool animate;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    // Respect the phone's "reduce motion" setting.
    final start = animate && !MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: start ? 0.0 : 1.0, end: 1.0),
      duration: const Duration(milliseconds: 520),
      builder: (_, t, child) => Opacity(
        opacity: (t * 4).clamp(0.0, 1.0).toDouble(),
        child: Transform.scale(
          scale: 0.4 + 0.6 * const ElasticOutCurve(0.65).transform(t),
          alignment: alignment,
          child: child,
        ),
      ),
      child: child,
    );
  }
}
