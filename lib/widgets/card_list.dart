import 'package:flutter/material.dart';

import '../theme.dart';

BoxDecoration _card(AppColors colors) =>
    BoxDecoration(color: colors.field, borderRadius: BorderRadius.circular(28));

/// A long list on one card that scrolls with it.
class CardList extends StatelessWidget {
  const CardList({
    super.key,
    required this.count,
    required this.builder,
    required this.bottom,
    this.controller,
  });

  final int count;
  final IndexedWidgetBuilder builder;

  /// Free space under the card, for what floats there.
  final double bottom;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => CustomScrollView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, bottom),
            sliver: DecoratedSliver(
              decoration: _card(AppColors.of(context)),
              sliver: SliverPadding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                sliver: SliverList.builder(
                  itemCount: count,
                  itemBuilder: (context, i) => Material(
                      type: MaterialType.transparency,
                      child: builder(context, i)),
                ),
              ),
            ),
          ),
        ],
      );
}

/// A few rows on a card.
class CardGroup extends StatelessWidget {
  const CardGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: _card(AppColors.of(context)),
        child: Material(
          type: MaterialType.transparency,
          child: Column(children: children),
        ),
      );
}

/// A round button beside the name of a tab.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.isMain = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// In the accent colour, for what people do most.
  final bool isMain;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return IconButton(
      tooltip: label,
      onPressed: onTap,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(46),
        backgroundColor: isMain ? AppColors.accent : colors.field,
      ),
      icon: Icon(icon, size: 22, color: isMain ? Colors.white : colors.text),
    );
  }
}
