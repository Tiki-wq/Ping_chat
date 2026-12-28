import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/appearance.dart';
import 'package:ping_chat/chat_themes.dart';
import 'package:ping_chat/drafts.dart';
import 'package:ping_chat/main.dart';
import 'package:ping_chat/models.dart';
import 'package:ping_chat/screens/profile_screen.dart';
import 'package:ping_chat/services/chat_service.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/theme.dart';
import 'package:ping_chat/wallpapers.dart';
import 'package:ping_chat/widgets/composer.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // A phone, so that nothing is too wide for one.
  void usePhone(WidgetTester tester, [Size size = const Size(375, 760)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<DemoChatService> open(WidgetTester tester) async {
    usePhone(tester);
    final service = DemoChatService();
    await tester.pumpWidget(PingApp(service: service));
    await tester.pumpAndSettle();
    return service;
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  // In real time, because a live stream never finishes in simulated time.
  Future<List<Message>> latestOf(
          WidgetTester tester, DemoChatService service, String chat) async =>
      (await tester.runAsync(() => service.messages(chat, limit: 9).first))!;

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('the splash waits for the app, then opens it', (tester) async {
    usePhone(tester);
    final ready = Completer<ChatService>();
    await tester.pumpWidget(PingStart(load: () => ready.future));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Amina Bello'), findsNothing);
    ready.complete(DemoChatService());
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Amina Bello'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the splash offers to try again', (tester) async {
    usePhone(tester);
    var tries = 0;
    await tester.pumpWidget(PingStart(load: () async {
      if (++tries == 1) throw Exception('offline');
      return DemoChatService();
    }));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Try again'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Amina Bello'), findsOneWidget);
    await close(tester);
  });

  testWidgets('accepts a request and asks somebody else', (tester) async {
    final service = await open(tester);
    await tab(tester, 'Friends');
    expect(find.text('Added you  1'), findsOneWidget);
    expect(find.text('Friends with Amina and Yusuf'), findsOneWidget);

    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(service.friends.value.ids, contains('chioma'));
    expect(find.text('My friends  3'), findsOneWidget);

    await tester.ensureVisible(find.text('Add').first);
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    expect(find.text('Requested'), findsOneWidget);
    expect(service.friends.value.sent, {'sade'});
    await close(tester);
  });

  testWidgets('blocking somebody ends the friendship', (tester) async {
    final service = DemoChatService();
    await service
        .block(const AppUser(id: 'amina', name: 'Amina', username: 'amina'));
    expect(service.friends.value.stateOf('amina'), FriendState.none);
  });

  testWidgets('shows past calls and only the missed ones', (tester) async {
    await open(tester);
    await tab(tester, 'Calls');
    expect(find.textContaining('Missed video call'), findsOneWidget);
    expect(find.textContaining('Outgoing voice call'), findsOneWidget);
    await tester.tap(find.text('Missed'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Outgoing voice call'), findsNothing);
    await close(tester);
  });

  testWidgets('archives a chat and finds it again', (tester) async {
    await open(tester);
    await tester.longPress(find.text('Yusuf Danladi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(find.text('Yusuf Danladi'), findsNothing);
    await tester.ensureVisible(find.text('Archived'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archived'));
    await tester.pumpAndSettle();
    expect(find.text('Yusuf Danladi'), findsOneWidget);
    await close(tester);
  });

  testWidgets('changes the look and colour from the Me tab', (tester) async {
    await open(tester);
    await tab(tester, 'Me');
    await tester.ensureVisible(find.text('Appearance'));
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dim'));
    await tester.tap(find.bySemanticsLabel('Violet'));
    await tester.pumpAndSettle();
    expect(AppColors.accent, const Color(0xFF7A4DF3));
    final page = tester.element(find.text('Look'));
    expect(AppColors.of(page), AppColors.dimmed);

    // Still there after a restart.
    AppColors.chosen = Accent.all.first;
    await Appearance.instance.load();
    expect(AppColors.chosen.name, 'Violet');
    await Appearance.instance.choose(Look.system);
    await Appearance.instance.chooseAccent(Accent.all.first);
    await close(tester);
  });

  testWidgets('a double tap sends a heart', (tester) async {
    final service = await open(tester);
    await tester.tap(find.text('Amina Bello'));
    await tester.pumpAndSettle();
    final message = find.text('And come early if you can');
    await tester.tap(message.last);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(message.last);
    await tester.pumpAndSettle();
    final latest = (await latestOf(tester, service, 'amina_me')).first;
    expect(latest.reactions, {'me': '❤️'});
    await close(tester);
  });

  testWidgets('forwards a message to another chat', (tester) async {
    final service = await open(tester);
    await tester.tap(find.text('Amina Bello'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('And come early if you can').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forward'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Project team').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    final all = await latestOf(tester, service, 'group_project');
    expect(all.map((m) => m.text), contains('And come early if you can'));
    await close(tester);
  });

  testWidgets('keeps what you typed, and shows it in the list', (tester) async {
    await open(tester);
    await tester.tap(find.text('Amina Bello'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'See you at');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Draft: See you at'), findsOneWidget);
    await tester.tap(find.text('Amina Bello'));
    await tester.pumpAndSettle();
    expect(find.text('See you at'), findsOneWidget);
    await close(tester);
    Drafts.instance.clear();
  });

  testWidgets('changing a message brings your draft back', (tester) async {
    final node = FocusNode();
    Future<void> show(Message? editing) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Composer(
              onSend: (_) {},
              onTyping: (_) {},
              focusNode: node,
              editing: editing,
            ),
          ),
        ));
    await show(null);
    await tester.enterText(find.byType(TextField), 'half a thought');
    await show(Message(
        id: 'm', senderId: 'me', text: 'old words', sentAt: DateTime.now()));
    expect(find.widgetWithText(TextField, 'old words'), findsOneWidget);
    await show(null);
    expect(find.text('half a thought'), findsOneWidget);
    await close(tester);
    node.dispose();
  });

  testWidgets('your own background is saved for one chat', (tester) async {
    await Wallpapers.instance
        .choose('amina_me', const Wallpaper(pattern: WallPattern.stars));
    await Wallpapers.instance.load();
    expect(Wallpapers.instance.of('amina_me')?.pattern, WallPattern.stars);
    expect(Wallpapers.instance.of('me_yusuf'), isNull);
    await Wallpapers.instance.choose('amina_me', null);
    expect(Wallpapers.instance.of('amina_me'), isNull);
  });

  testWidgets('every tab fits small phones and wide screens', (tester) async {
    for (final size in const [Size(320, 568), Size(1280, 800)]) {
      usePhone(tester, size);
      await tester
          .pumpWidget(PingApp(key: UniqueKey(), service: DemoChatService()));
      await tester.pumpAndSettle();
      for (final label in ['Friends', 'Calls', 'Me', 'Chats']) {
        await tab(tester, label);
      }
      expect(tester.takeException(), isNull);
    }
    await close(tester);
  });

  test('friends in common are put into words', () {
    expect(mutualLabel(['Amina'], 1), 'Friends with Amina');
    expect(mutualLabel(['Amina', 'Yusuf'], 2), 'Friends with Amina and Yusuf');
    expect(
        mutualLabel(['Amina', 'Yusuf'], 4), 'Friends with Amina and 3 others');
    expect(mutualLabel([], 2), '2 friends in common');
  });
}
