import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/chat_service.dart';
import 'emoji_text.dart';

const _reasons = [
  'Spam or scam',
  'Harassment or threats',
  'Sexual content',
  'Pretending to be someone else',
  'Something else',
];

/// Asks a yes or no question before something that matters.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async {
  final sure = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialog) => CupertinoAlertDialog(
      title: EmojiText(title),
      content: EmojiText(text),
      actions: [
        CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel')),
        CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(action)),
      ],
    ),
  );
  return sure ?? false;
}

Future<void> askToBlock(
    BuildContext context, ChatService service, AppUser user) async {
  final messenger = ScaffoldMessenger.of(context);
  final sure = await confirm(
    context,
    title: 'Block ${user.name}?',
    text: 'You won’t be able to message or call each other, and they won’t '
        'see your stories or when you’re online. They aren’t told.',
    action: 'Block',
  );
  if (!sure) return;
  try {
    await service.block(user);
    messenger
        .showSnackBar(SnackBar(content: EmojiText('${user.name} is blocked.')));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Could not block them. Please try again.')));
  }
}

/// Sends a report to the owner of the app.
Future<void> askToReport(
  BuildContext context,
  ChatService service, {
  required AppUser user,
  required String conversationId,
  Message? message,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final reason = await showCupertinoModalPopup<String>(
    context: context,
    builder: (sheet) => CupertinoActionSheet(
      title: EmojiText('Report ${user.name}'),
      message: EmojiText(message == null
          ? 'The Ping team will see your report. ${user.name} won’t be told.'
          : 'The Ping team will see your report and this message. '
              '${user.name} won’t be told.'),
      actions: [
        for (final reason in _reasons)
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, reason),
            child: Text(reason),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(sheet),
        child: const Text('Cancel'),
      ),
    ),
  );
  if (reason == null) return;
  try {
    await service.report(
      userId: user.id,
      reason: reason,
      conversationId: conversationId,
      message: message,
    );
    messenger.showSnackBar(
        const SnackBar(content: Text('Thank you. Your report was sent.')));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Could not send the report. Please try again.')));
    return;
  }
  if (context.mounted && !service.blocked.value.containsKey(user.id)) {
    await askToBlock(context, service, user);
  }
}
