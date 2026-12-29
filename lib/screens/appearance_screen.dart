import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../appearance.dart';
import '../theme.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';

/// Light or dark, and the colour of the app.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = Appearance.instance;
    return ListenableBuilder(
      listenable: appearance,
      builder: (context, _) {
        final colors = AppColors.of(context);
        Widget heading(String text) => Padding(
              padding: const EdgeInsets.fromLTRB(4, 24, 4, 12),
              child: Text(text,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: colors.text)),
            );
        return Scaffold(
          appBar: AppBar(
            backgroundColor: colors.background,
            surfaceTintColor: Colors.transparent,
            centerTitle: true,
            leading: IconButton(
              tooltip: 'Back',
              icon:
                  Icon(CupertinoIcons.back, color: iconTint(colors), size: 30),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text('Appearance',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: colors.text)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              heading('Look'),
              Wrap(
                spacing: 12,
                runSpacing: 16,
                children: [
                  for (final look in Look.values)
                    _look(context, colors, look, look == appearance.look),
                ],
              ),
              heading('Colour'),
              Wrap(
                spacing: 14,
                runSpacing: 16,
                children: [
                  for (final accent in Accent.all)
                    Pressable(
                      label: accent.name,
                      selected: accent == AppColors.chosen,
                      onTap: () => appearance.chooseAccent(accent),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 52,
                        height: 52,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: accent == AppColors.chosen
                                  ? colors.text
                                  : Colors.transparent,
                              width: 2.5),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [accent.top, accent.bottom]),
                          ),
                          child: accent == AppColors.chosen
                              ? const Icon(CupertinoIcons.checkmark_alt,
                                  color: Colors.white, size: 21)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                  'This is only for you. To change the theme or background of '
                  'one chat, open the chat and tap the name at the top.',
                  style: TextStyle(fontSize: 14, color: colors.secondary)),
            ],
          ),
        );
      },
    );
  }

  Widget _look(
      BuildContext context, AppColors colors, Look look, bool selected) {
    Widget preview(AppColors c) => ColoredBox(
          color: c.background,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _pill(c.incoming, Alignment.centerLeft, 36),
                const SizedBox(height: 7),
                _pill(AppColors.accent, Alignment.centerRight, 44),
                const SizedBox(height: 7),
                _pill(c.incoming, Alignment.centerLeft, 28),
              ],
            ),
          ),
        );
    return Pressable(
      label: look.label,
      selected: selected,
      onTap: () => Appearance.instance.choose(look),
      child: SizedBox(
        width: 78,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 108,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: selected ? AppColors.accent : colors.divider,
                    width: selected ? 3 : 1),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: switch (look) {
                  Look.light => preview(AppColors.light),
                  Look.dim => preview(AppColors.dimmed),
                  Look.black => preview(AppColors.dark),
                  Look.system => Row(
                      children: [
                        Expanded(
                            child: ClipRect(child: preview(AppColors.light))),
                        Expanded(
                            child: ClipRect(child: preview(AppColors.dark))),
                      ],
                    ),
                },
              ),
            ),
            const SizedBox(height: 7),
            Text(look == Look.system ? 'Automatic' : look.label,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    color: colors.text)),
          ],
        ),
      ),
    );
  }

  Widget _pill(Color color, Alignment side, double width) => Align(
        alignment: side,
        child: Container(
          constraints: BoxConstraints(maxWidth: width),
          height: 15,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(8)),
        ),
      );
}
