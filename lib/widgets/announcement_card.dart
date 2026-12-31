import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'emoji_text.dart';

/// A message from Ping itself, at the top of the chats.
class AnnouncementCard extends StatelessWidget {
  const AnnouncementCard(this.words, {super.key, this.onClose});

  final String words;

  /// Null in the preview of the admin.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: EdgeInsets.fromLTRB(16, 13, onClose == null ? 16 : 4, 15),
        decoration: BoxDecoration(
            color: AppColors.accent, borderRadius: BorderRadius.circular(22)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(CupertinoIcons.speaker_2_fill,
                          size: 16, color: Colors.white),
                      SizedBox(width: 7),
                      Text('From Ping',
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                    ],
                  ),
                  const SizedBox(height: 5),
                  EmojiText(words,
                      style: const TextStyle(
                          fontSize: 16.5, height: 1.35, color: Colors.white)),
                ],
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: 'Close',
                onPressed: onClose,
                visualDensity: VisualDensity.compact,
                icon: const Icon(CupertinoIcons.xmark,
                    size: 18, color: Colors.white),
              ),
          ],
        ),
      );
}
