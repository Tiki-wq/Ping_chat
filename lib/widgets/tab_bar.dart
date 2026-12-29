import 'package:flutter/material.dart';

import '../theme.dart';

class PingTab {
  const PingTab(this.label, this.icon, this.selectedIcon,
      {this.count = 0, this.countLabel = ''});

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Shown in a red circle. Nothing is shown for zero.
  final int count;
  final String countLabel;
}

/// The bar at the bottom of the home screen.
class PingTabBar extends StatelessWidget {
  const PingTabBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onChoose,
  });

  final List<PingTab> tabs;
  final int selected;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.background,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.divider)),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(child: _tab(context, colors, i)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, AppColors colors, int i) {
    final tab = tabs[i];
    final on = i == selected;
    final color = on ? AppColors.accent : colors.secondary;
    return Semantics(
      button: true,
      selected: on,
      label: tab.count == 0
          ? tab.label
          : '${tab.label}, ${tab.count} ${tab.countLabel}',
      excludeSemantics: true,
      child: InkResponse(
        onTap: () => onChoose(i),
        radius: 44,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Badge(
                isLabelVisible: tab.count > 0,
                backgroundColor: AppColors.danger,
                textColor: Colors.white,
                label: Text(tab.count > 99 ? '99+' : '${tab.count}'),
                child: Icon(on ? tab.selectedIcon : tab.icon,
                    size: 26, color: color),
              ),
              const SizedBox(height: 3),
              Text(tab.label,
                  maxLines: 1,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.3),
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                      color: color)),
            ],
          ),
        ),
      ),
    );
  }
}
