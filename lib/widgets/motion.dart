import 'package:flutter/material.dart';

/// Slides and fades its child in the first time it appears. Later ones in a
/// list wait a little longer, so a screen builds up from top to bottom.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  static const _step = 45;
  static const _length = 380;

  late final int _wait = widget.index.clamp(0, 10) * _step;
  late final _controller = AnimationController(
      vsync: this, duration: Duration(milliseconds: _wait + _length));
  late final _curve = CurvedAnimation(
      parent: _controller,
      curve:
          Interval(_wait / (_wait + _length), 1, curve: Curves.easeOutCubic));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    // Rows that come in by scrolling are simply there.
    final list = Scrollable.maybeOf(context)?.position;
    final scrolled = widget.index > 10 ||
        (list != null && list.hasPixels && list.pixels > 0);
    // Respect the phone's "reduce motion" setting.
    scrolled || MediaQuery.disableAnimationsOf(context)
        ? _controller.value = 1
        : _controller.forward();
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _curve,
        child: AnimatedBuilder(
          animation: _curve,
          builder: (_, child) => Transform.translate(
              offset: Offset(0, 18 * (1 - _curve.value)), child: child),
          child: widget.child,
        ),
      );
}

/// A button that sinks a little while you press it.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.label,
    this.selected,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Read aloud by screen readers instead of the child.
  final String? label;
  final bool? selected;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool value) {
    if (mounted && _down != value) setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: widget.onTap != null,
        label: widget.label,
        selected: widget.selected,
        excludeSemantics: widget.label != null,
        onTap: widget.label == null ? null : widget.onTap,
        child: MouseRegion(
          cursor: widget.onTap == null
              ? MouseCursor.defer
              : SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onTapDown: widget.onTap == null ? null : (_) => _set(true),
            onTapUp: (_) => _set(false),
            onTapCancel: () => _set(false),
            child: AnimatedScale(
              scale: _down ? 0.93 : 1,
              duration: const Duration(milliseconds: 110),
              curve: Curves.easeOut,
              child: widget.child,
            ),
          ),
        ),
      );
}
