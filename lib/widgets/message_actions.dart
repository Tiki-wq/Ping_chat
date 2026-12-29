import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../theme.dart';
import 'emoji_text.dart';

const reactionChoices = ['❤️', '👍', '👎', '😂', '😮', '🙏'];

/// The sheet shown when a message is held down.
Future<void> showMessageActions(
  BuildContext context, {
  required Message message,
  required String myId,
  required ValueChanged<String?> onReact,
  required VoidCallback onReply,
  required VoidCallback onUnsend,
  VoidCallback? onEdit,
  VoidCallback? onForward,
  VoidCallback? onReport,
  VoidCallback? onSave,
  VoidCallback? onTranslate,
}) {
  HapticFeedback.mediumImpact();
  final current = message.reactions[myId];

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheet) {
      final colors = AppColors.of(sheet);

      Widget action(IconData icon, String label, VoidCallback onTap,
          {Color? color}) {
        return CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          onPressed: () {
            Navigator.pop(sheet);
            onTap();
          },
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style:
                        TextStyle(fontSize: 17, color: color ?? colors.text)),
              ),
              Icon(icon, size: 20, color: color ?? colors.text),
            ],
          ),
        );
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: colors.field,
                  borderRadius: BorderRadius.circular(32),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final emoji in reactionChoices)
                      GestureDetector(
                        onTap: () {
                          Navigator.pop(sheet);
                          onReact(emoji == current ? null : emoji);
                        },
                        child: Container(
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: emoji == current
                                ? AppColors.accent
                                : Colors.transparent,
                          ),
                          child: EmojiText(emoji,
                              style: const TextStyle(fontSize: 26)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // Scrolls on small phones and with large text.
              Flexible(
                child: SingleChildScrollView(
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.field,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      children: [
                        action(CupertinoIcons.reply, 'Reply', onReply),
                        if (message.text.isNotEmpty)
                          action(
                            CupertinoIcons.doc_on_doc,
                            'Copy',
                            () => Clipboard.setData(
                                ClipboardData(text: message.text)),
                          ),
                        if (onTranslate != null)
                          action(CupertinoIcons.globe, 'Say it in English',
                              onTranslate),
                        if (onSave != null)
                          action(CupertinoIcons.bookmark, 'Save', onSave),
                        if (onForward != null)
                          action(CupertinoIcons.arrowshape_turn_up_right,
                              'Forward', onForward),
                        if (onEdit != null)
                          action(CupertinoIcons.pencil, 'Edit', onEdit),
                        if (onReport != null)
                          action(CupertinoIcons.flag, 'Report', onReport,
                              color: AppColors.danger),
                        if (message.senderId == myId)
                          action(CupertinoIcons.trash, 'Unsend', onUnsend,
                              color: AppColors.danger),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
