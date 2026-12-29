import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/call_session.dart';
import '../services/chat_service.dart';
import '../voice_player.dart';
import 'call_screen.dart';

/// Rings the other person in a one-to-one chat.
void placeCall(
  BuildContext context,
  ChatService service,
  Conversation chat, {
  required bool video,
}) {
  final calls = service.calls;
  if (calls == null || calls.busy) return;
  calls.busy = true;
  VoicePlayer.instance.stop();
  final myId = calls.me.id;
  final other = chat.othersThan(myId).first;
  final messenger = ScaffoldMessenger.of(context);
  final session = CallSession.outgoing(
    calls: calls,
    video: video,
    conversationId: chat.id,
    calleeId: other,
  );
  Navigator.of(context).push(CupertinoPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => CallScreen(
      calls: calls,
      session: session,
      name: chat.titleFor(myId),
      userId: other,
      onFinished: (call) async {
        if (!call.wasPlaced) return;
        // Leave a note in the chat, which also shows a missed call.
        final kind = video ? 'video' : 'voice';
        final length = call.length;
        try {
          await service.sendMessage(
              chat,
              Draft(
                  text: length == null
                      ? '📞 Missed $kind call'
                      : '📞 ${video ? 'Video' : 'Voice'} call, '
                          '${callLength(length)}'));
        } catch (_) {
          if (!messenger.mounted) return;
          messenger.showSnackBar(const SnackBar(
              content: Text('The call was not added to the chat.')));
        }
      },
    ),
  ));
}
