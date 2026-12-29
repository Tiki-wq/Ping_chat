import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'emoji_text.dart';
import 'motion.dart';

/// One choice in a menu.
class MenuItem<T> {
  const MenuItem(
    this.value,
    this.label,
    this.icon, {
    this.detail,
    this.danger = false,
    this.selected = false,
  });

  final T value;
  final String label;
  final IconData icon;
  final String? detail;
  final bool danger;
  final bool selected;
}

/// Ping's own menu, sliding up from the bottom. Returns null if it is closed
/// without choosing.
Future<T?> showPingMenu<T>(
  BuildContext context, {
  String? title,
  String? message,
  Widget? header,
  required List<MenuItem<T>> items,
}) {
  return showPingSheet<T>(
    context,
    title: title,
    message: message,
    header: header,
    builder: (sheet) {
      final colors = AppColors.of(sheet);
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Material(
          color: colors.field,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, item) in items.indexed) ...[
                if (i > 0)
                  Divider(height: 1, indent: 58, color: colors.divider),
                _MenuRow(item, () => Navigator.pop(sheet, item.value)),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.item, this.onTap);

  final MenuItem<Object?> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color = item.danger ? AppColors.danger : colors.text;
    return Semantics(
      button: true,
      selected: item.selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: (item.danger ? AppColors.danger : AppColors.accent)
                      .withAlpha(colors.isDark ? 56 : 28),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(item.icon,
                    size: 18, color: item.danger ? color : iconTint(colors)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText(item.label,
                        style: TextStyle(fontSize: 17, color: color)),
                    if (item.detail != null)
                      EmojiText(item.detail!,
                          style: TextStyle(
                              fontSize: 13.5, color: colors.secondary)),
                  ],
                ),
              ),
              if (item.selected)
                Icon(CupertinoIcons.checkmark_alt,
                    size: 21, color: iconTint(colors)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The accent colour, made lighter in dark mode so small things stay visible.
Color iconTint(AppColors colors) => colors.tint;

/// The rounded sheet that all of Ping's menus use.
Future<T?> showPingSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  Widget? header,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    constraints: const BoxConstraints(maxWidth: 520),
    sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 320),
        reverseDuration: Duration(milliseconds: 200),
        curve: Curves.easeOutCubic),
    builder: (sheet) {
      final colors = AppColors.of(sheet);
      return Padding(
        // Above the keyboard, for sheets with a text box.
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: Container(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.86),
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 5,
                    margin: const EdgeInsets.only(top: 10, bottom: 10),
                    decoration: BoxDecoration(
                      color: colors.divider,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  if (header != null) header,
                  if (title != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 6, 24, 2),
                      child: EmojiText(title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: colors.text)),
                    ),
                  if (message != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 4, 28, 4),
                      child: EmojiText(message,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 15,
                              height: 1.35,
                              color: colors.secondary)),
                    ),
                  if (title != null || message != null)
                    const SizedBox(height: 10),
                  builder(sheet),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Asks a yes or no question before something that matters.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? text,
  required String action,
  String cancel = 'Cancel',
  bool danger = true,
}) async {
  final sure = await showPingSheet<bool>(
    context,
    title: title,
    message: text,
    builder: (sheet) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BigButton(action,
              onTap: () => Navigator.pop(sheet, true),
              color: danger ? const Color(0xFFC62828) : null),
          const SizedBox(height: 10),
          BigButton(cancel,
              onTap: () => Navigator.pop(sheet, false), quiet: true),
        ],
      ),
    ),
  );
  return sure ?? false;
}

/// Asks for a short text. Returns null if it is closed.
Future<String?> askForText(
  BuildContext context, {
  required String title,
  required String value,
  required int maxLength,
  String? message,
  bool isSecret = false,
  String action = 'Save',
}) async {
  final text = EmojiTextController(text: value);
  return showPingSheet<String>(
    context,
    title: title,
    message: message,
    builder: (sheet) {
      final colors = AppColors.of(sheet);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: text,
              autofocus: true,
              obscureText: isSecret,
              maxLength: maxLength,
              onSubmitted: (value) => Navigator.pop(sheet, value),
              style: TextStyle(fontSize: 17, color: colors.text),
              decoration: InputDecoration(
                counterText: '',
                filled: true,
                fillColor: colors.field,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            BigButton(action, onTap: () => Navigator.pop(sheet, text.text)),
          ],
        ),
      );
    },
  );
}

/// A wide button with rounded ends.
class BigButton extends StatelessWidget {
  const BigButton(this.label,
      {super.key, required this.onTap, this.color, this.quiet = false});

  final String label;
  final VoidCallback? onTap;
  final Color? color;

  /// Grey, for the choice that changes nothing.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Pressable(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: Container(
          height: 52,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: quiet ? colors.field : color ?? AppColors.accent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: EmojiText(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: quiet ? colors.text : Colors.white)),
        ),
      ),
    );
  }
}
