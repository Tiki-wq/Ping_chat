import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// Drag a message to the right to reply to it.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({super.key, required this.onReply, required this.child});

  /// Null turns the gesture off.
  final VoidCallback? onReply;
  final Widget child;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> {
  static const _trigger = 48.0;
  double _dx = 0;
  bool _dragging = false;

  void _update(DragUpdateDetails details) {
    final next = (_dx + details.delta.dx).clamp(0.0, 64.0).toDouble();
    if (_dx < _trigger && next >= _trigger) HapticFeedback.lightImpact();
    setState(() {
      _dragging = true;
      _dx = next;
    });
  }

  void _end({bool cancelled = false}) {
    if (!cancelled && _dx >= _trigger) widget.onReply?.call();
    setState(() {
      _dragging = false;
      _dx = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onReply == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: (_) => _end(),
      onHorizontalDragCancel: () => _end(cancelled: true),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(
            left: 14,
            child: Opacity(
              opacity: (_dx / _trigger).clamp(0.0, 1.0).toDouble(),
              child: Icon(CupertinoIcons.reply,
                  size: 20, color: AppColors.of(context).secondary),
            ),
          ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dragging ? 0 : 180),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
