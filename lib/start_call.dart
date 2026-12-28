import 'models.dart';
import 'ongoing_call.dart';
import 'screens/call_screen.dart';
import 'services/call_session.dart';
import 'services/chat_service.dart';
import 'voice_player.dart';

/// Calls the other person of a one-to-one chat. If you are in a call already,
/// that one comes to the front instead.
void startCall(ChatService service, Conversation chat, {required bool video}) {
  final calls = service.calls;
  final me = service.me;
  if (calls == null || me == null || chat.isGroup) return;
  if (calls.busy) {
    OngoingCall.instance.expand();
    return;
  }
  calls.busy = true;
  VoicePlayer.instance.stop();
  final other = chat.othersThan(me.id).first;
  OngoingCall.instance.show(CallScreen(
    calls: calls,
    session: CallSession.outgoing(
      calls: calls,
      video: video,
      conversationId: chat.id,
      calleeId: other,
    ),
    name: chat.titleFor(me.id),
    userId: other,
    onFinished: (call) {
      if (!call.wasPlaced) return;
      // Leave a note in the chat, which also shows a missed call.
      final length = call.length;
      service
          .sendMessage(
              chat,
              Draft(
                  text: length == null
                      ? '📞 Missed ${video ? 'video' : 'voice'} call'
                      : '📞 ${video ? 'Video' : 'Voice'} call, '
                          '${callLength(length)}'))
          .ignore();
    },
  ));
}
