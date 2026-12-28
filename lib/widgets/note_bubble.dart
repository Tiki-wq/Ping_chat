import 'package:flutter/material.dart';

import '../theme.dart';
import 'emoji_text.dart';

/// A few words in a small bubble, shown above or below somebody's photo.
class NoteBubble extends StatelessWidget {
  const NoteBubble(this.text,
      {super.key, this.maxWidth = 84, this.isHint = false});

  final String text;
  final double maxWidth;

  /// Grey, for "Add a note".
  final bool isHint;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final big = maxWidth > 100;
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding:
          EdgeInsets.symmetric(horizontal: big ? 14 : 8, vertical: big ? 8 : 4),
      decoration: BoxDecoration(
        color: colors.field,
        borderRadius: BorderRadius.circular(big ? 18 : 12),
        border: Border.all(color: colors.divider),
      ),
      child: EmojiText(text,
          maxLines: big ? 3 : 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: big ? 15 : 11.5,
              height: big ? null : 1.15,
              color: isHint ? colors.secondary : colors.text)),
    );
  }
}
