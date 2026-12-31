import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'emoji_text.dart';

/// A rounded group of settings.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, this.note, required this.rows});

  final String? title;
  final String? note;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(title!,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.secondary)),
            ),
          Material(
            color: colors.field,
            borderRadius: BorderRadius.circular(26),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, row) in rows.indexed) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 60, color: colors.divider),
                  row,
                ],
              ],
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(note!,
                  style: TextStyle(fontSize: 14, color: colors.secondary)),
            ),
        ],
      ),
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    this.value,
    this.onTap,
    this.isOn,
    this.onChanged,
    this.danger = false,
  });

  final IconData icon;

  /// Behind the icon. White must be readable on it.
  final Color color;
  final String label;
  final String? value;
  final VoidCallback? onTap;

  /// Set for a switch.
  final bool? isOn;
  final ValueChanged<bool>? onChanged;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final on = isOn;
    return MergeSemantics(
      child: Semantics(
        button: on == null,
        child: InkWell(
          onTap: on == null ? onTap : () => onChanged?.call(!on),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 7, 12, 7),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                        color: color, borderRadius: BorderRadius.circular(10)),
                    child: Icon(icon, size: 18, color: Colors.white),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 17,
                            color: danger ? AppColors.danger : colors.text)),
                  ),
                  if (value != null)
                    Expanded(
                      child: EmojiText(value!,
                          maxLines: 1,
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 15, color: colors.secondary)),
                    ),
                  if (on != null)
                    CupertinoSwitch(
                        value: on,
                        activeTrackColor: AppColors.accent,
                        onChanged: onChanged)
                  else if (!danger)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(CupertinoIcons.chevron_right,
                          size: 15, color: colors.secondary),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
