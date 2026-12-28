import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme.dart';

/// Swipe down to load again. The child must be a scrolling list that uses
/// [AlwaysScrollableScrollPhysics], so it also works when the list is short.
class PullToRefresh extends StatelessWidget {
  const PullToRefresh(
      {super.key, required this.onRefresh, required this.child});

  final Future<void> Function() onRefresh;
  final Widget child;

  Future<void> _refresh(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await onRefresh();
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text('Could not refresh. Check your connection.')));
    }
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
        // Browsers on a computer don't allow dragging with the mouse unless
        // it is turned on.
        behavior: ScrollConfiguration.of(context)
            .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: RefreshIndicator(
          color: AppColors.accent,
          backgroundColor: AppColors.of(context).field,
          onRefresh: () => _refresh(context),
          child: child,
        ),
      );
}
