import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/main.dart';
import 'package:ping_chat/screens/chat_screen.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/services/push.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const amina = PushTap(to: 'me', conversationId: 'amina_me', isCall: false);

  tearDown(() => Push.instance.tapped.value = null);

  test('reads only our own notifications', () {
    final tap = PushTap.from(
        {'type': 'call', 'conversationId': 'amina_me', 'to': 'me'})!;
    expect(tap.conversationId, 'amina_me');
    expect(tap.isCall, isTrue);
    expect(PushTap.from({}), isNull);
    expect(PushTap.from({'to': 'me', 'conversationId': ''}), isNull);
  });

  testWidgets('a tap that started the app opens the chat', (tester) async {
    Push.instance.tapped.value = amina;
    await tester.pumpWidget(PingApp(service: DemoChatService()));
    await tester.pumpAndSettle();
    expect(tester.widget<ChatScreen>(find.byType(ChatScreen)).conversationId,
        'amina_me');
    expect(Push.instance.tapped.value, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap opens the chat once', (tester) async {
    await tester.pumpWidget(PingApp(service: DemoChatService()));
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      Push.instance.tapped.value = amina;
      await tester.pumpAndSettle();
      expect(find.byType(ChatScreen, skipOffstage: false), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap for another account opens nothing', (tester) async {
    await tester.pumpWidget(PingApp(service: DemoChatService()));
    await tester.pump();
    Push.instance.tapped.value = const PushTap(
        to: 'someone else', conversationId: 'amina_me', isCall: false);
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
