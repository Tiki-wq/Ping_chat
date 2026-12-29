import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import '../time_format.dart';
import 'avatar.dart';
import 'emoji_text.dart';

/// One line in a list of chats.
class ChatTile extends StatelessWidget {
  const ChatTile({
    super.key,
    required this.chat,
    required this.myId,
    required this.onTap,
    required this.onHold,
  });

  final Conversation chat;
  final String myId;
  final VoidCallback onTap;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final c = chat;
    final title = c.titleFor(myId);
    final unread = c.unread[myId] ?? 0;
    final typing = c.typingNow(myId).isNotEmpty;

    var preview = c.lastText.isEmpty ? 'New group' : c.lastText;
    if (c.lastText.isNotEmpty) {
      if (c.lastSenderId == myId) {
        preview = 'You: $preview';
      } else if (c.isGroup) {
        preview = '${c.shortNameOf(c.lastSenderId)}: $preview';
      }
    }

    return InkWell(
      onTap: onTap,
      onLongPress: onHold,
      onSecondaryTap: onHold,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 16, 10),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              child: unread == 0
                  ? null
                  : const Icon(Icons.circle,
                      size: 11,
                      color: AppColors.accent,
                      semanticLabel: 'Unread'),
            ),
            Avatar.chat(c, myId, size: 54),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: colors.text)),
                      ),
                      const SizedBox(width: 8),
                      if (c.pinnedBy.contains(myId))
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Icon(CupertinoIcons.pin_fill,
                              size: 14,
                              color: colors.secondary,
                              semanticLabel: 'Pinned'),
                        ),
                      Text(listTime(c.updatedAt),
                          style:
                              TextStyle(fontSize: 14, color: colors.secondary)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  EmojiText(
                    typing ? 'typing…' : preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      color: typing
                          ? AppColors.accent
                          : unread > 0
                              ? colors.text
                              : colors.secondary,
                      fontWeight:
                          unread > 0 ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
