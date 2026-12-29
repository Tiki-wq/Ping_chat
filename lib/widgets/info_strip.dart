import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme.dart';

/// A strip above the chats with one thing to do.
class InfoStrip extends StatelessWidget {
  const InfoStrip({
    super.key,
    required this.leading,
    required this.text,
    required this.button,
    required this.onTap,
    required this.onClose,
  });

  final Widget leading;
  final String text;
  final String button;
  final VoidCallback? onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 5, 0, 5),
      decoration: BoxDecoration(
        color: colors.field,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          SizedBox(width: 34, height: 34, child: Center(child: leading)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: colors.text)),
          ),
          TextButton(
            onPressed: onTap,
            child: Text(button,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: onClose,
            icon: Icon(CupertinoIcons.xmark, size: 17, color: colors.secondary),
          ),
        ],
      ),
    );
  }
}
