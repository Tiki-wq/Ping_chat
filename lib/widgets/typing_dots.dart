import 'package:flutter/material.dart';

import '../theme.dart';

/// The three moving dots shown while someone is typing.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: colors.incoming,
        borderRadius: BorderRadius.circular(20),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 8,
                height: 8,
                margin: EdgeInsets.only(left: i == 0 ? 0 : 5),
                decoration: BoxDecoration(
                  color: colors.secondary.withAlpha(_alpha(i)),
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }

  int _alpha(int dot) {
    final phase = (_controller.value - dot * 0.18) % 1.0;
    final lift = phase < 0.5 ? 1 - (phase - 0.25).abs() * 4 : 0.0;
    return (90 + 165 * lift).round();
  }
}
