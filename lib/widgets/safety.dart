import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../ongoing_call.dart';
import '../services/chat_service.dart';
import 'emoji_text.dart';
import 'menu.dart';

export 'menu.dart' show confirm;

const _reasons = [
  ('Spam or scam', CupertinoIcons.exclamationmark_bubble),
  ('Harassment or threats', CupertinoIcons.exclamationmark_triangle),
  ('Sexual content', CupertinoIcons.eye_slash),
  ('Pretending to be someone else', CupertinoIcons.person_2),
  ('Something else', CupertinoIcons.ellipsis),
];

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
    if (OngoingCall.instance.withUser == user.id) OngoingCall.instance.end();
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
  final reason = await showPingMenu<String>(
    context,
    title: 'Report ${user.name}',
    message: message == null
        ? 'The Ping team will see your report. ${user.name} won’t be told.'
        : 'The Ping team will see your report and this message. '
            '${user.name} won’t be told.',
    items: [
      for (final (reason, icon) in _reasons) MenuItem(reason, reason, icon),
    ],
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
