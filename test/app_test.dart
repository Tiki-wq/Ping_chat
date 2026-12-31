import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/appearance.dart';
import 'package:ping_chat/chat_themes.dart';
import 'package:ping_chat/drafts.dart';
import 'package:ping_chat/main.dart';
import 'package:ping_chat/models.dart';
import 'package:ping_chat/screens/auth_screen.dart';
import 'package:ping_chat/screens/friends_screen.dart';
import 'package:ping_chat/screens/me_screen.dart';
import 'package:ping_chat/screens/profile_screen.dart';
import 'package:ping_chat/services/chat_service.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/theme.dart';
import 'package:ping_chat/wallpapers.dart';
import 'package:ping_chat/widgets/composer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Scrolls the Friends tab, because long lists only build what is near.
Future<void> showInFriends(WidgetTester tester, String text) async {
  await tester.dragUntilVisible(
      find.text(text), find.byType(FriendsScreen), const Offset(0, -60));
  await tester.pumpAndSettle();
}

/// The same for the Me tab, leaving the row clear of the buttons in the corner.
Future<void> showInMe(WidgetTester tester, String text) async {
  await tester.dragUntilVisible(
      find.text(text), find.byType(MeScreen), const Offset(0, -120));
  await tester.drag(find.byType(MeScreen), const Offset(0, -120));
  await tester.pumpAndSettle();
}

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
    usePhone(tester, const Size(375, 1000));
    await tab(tester, 'Friends');
    expect(find.text('Friend requests  1'), findsOneWidget);
    // Sade knows both of your friends. Friends are not listed here.
    expect(find.text('2+ mutual friends'), findsOneWidget);
    Finder inTab(String name) => find.descendant(
        of: find.byType(FriendsScreen), matching: find.text(name));
    expect(inTab('Amina Bello'), findsNothing);
    expect(tester.getTopLeft(find.text('Friend requests  1')).dy,
        lessThan(tester.getTopLeft(find.text('Quick add')).dy));

    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(service.friends.value.ids, contains('chioma'));
    expect(find.text('My friends  3'), findsOneWidget);
    expect(find.textContaining('No requests right now'), findsOneWidget);
    expect(inTab('Chioma Okafor'), findsNothing);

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
    await showInMe(tester, 'Appearance');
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
    expect(mutualLabel([], 2), '2+ mutual friends');
    expect([1, 2, 4, 5, 9, 10, 14, 15, 23, 100].map(mutualCount), [
      '1 mutual friend',
      for (final n in [2, 2, 5, 5, 10, 10, 15, 20, 100]) '$n+ mutual friends',
    ]);
  });

  test('a streak grows once a day, when both wrote', () {
    var s = const Streak().after('a', 'b', 10)!;
    expect(s.count, 0);
    s = s.after('b', 'a', 10)!;
    expect((s.count, s.day), (1, 10));
    expect(s.after('a', 'b', 10), isNull);
    s = s.after('b', 'a', 11)!;
    expect(s.countOn(11), 1);
    s = s.after('a', 'b', 11)!;
    expect(s.countOn(12), 2);
    // A missed day starts it again.
    expect(s.countOn(13), 0);
    s = s.after('a', 'b', 13)!.after('b', 'a', 13)!;
    expect(s.countOn(13), 1);
  });

  testWidgets('follows somebody back and lists the people', (tester) async {
    final service = await open(tester);
    await tab(tester, 'Friends');
    expect(find.text('New followers'), findsOneWidget);
    // Up a little, away from the buttons in the corner.
    await tester.drag(find.byType(FriendsScreen), const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Follow back'));
    await tester.pumpAndSettle();
    expect(service.follows.value.following, {'amina', 'tunde'});
    expect(find.text('New followers'), findsNothing);
    await tab(tester, 'Me');
    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    expect(find.text('Amina Bello'), findsOneWidget);
    await tester.tap(find.text('Following').last);
    await tester.pumpAndSettle();
    expect(service.follows.value.following, hasLength(1));
    await close(tester);
  });

  testWidgets('sign-up offers a profile picture', (tester) async {
    usePhone(tester, const Size(320, 568));
    await tester
        .pumpWidget(MaterialApp(home: AuthScreen(service: DemoChatService())));
    await tester.ensureVisible(find.text('Create a new account'));
    await tester.tap(find.text('Create a new account'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add a profile picture'));
    await tester.tap(find.text('Add a profile picture'));
    await tester.pumpAndSettle();
    expect(find.text('Take photo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mutual friends are readable on a small phone', (tester) async {
    usePhone(tester, const Size(320, 568));
    await open(tester);
    await tab(tester, 'Friends');
    await showInFriends(tester, '2+ mutual friends');
    final label = tester.renderObject<RenderParagraph>(find.descendant(
        of: find.text('2+ mutual friends'), matching: find.byType(RichText)));
    expect(label.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('arrows in the settings line up on the right', (tester) async {
    usePhone(tester, const Size(400, 800));
    await open(tester);
    await tab(tester, 'Me');
    await showInMe(tester, 'Saved messages');
    final arrows = {
      for (final e in find.byIcon(CupertinoIcons.chevron_right).evaluate())
        tester.getTopRight(find.byWidget(e.widget)).dx.round(),
    };
    expect(arrows, hasLength(1));
    await close(tester);
  });

  testWidgets('blocking ends following both ways', (tester) async {
    final service = DemoChatService();
    await service.follow('tunde');
    await service.block(const AppUser(id: 'tunde', name: 'T', username: 't'));
    expect(service.follows.value.following, {'amina'});
    expect(service.follows.value.followers, isEmpty);
  });

  testWidgets('sends a poll and votes in it', (tester) async {
    final service = await open(tester);
    await tester.tap(find.text('Project team'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add something'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Poll'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Ask a question'), 'Where do we meet?');
    await tester.enterText(
        find.widgetWithText(TextField, 'Answer 1'), 'Office');
    await tester.enterText(find.widgetWithText(TextField, 'Answer 2'), 'Café');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send poll'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Café'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('1 vote'), findsOneWidget);
    final all = await latestOf(tester, service, 'group_project');
    expect(all.firstWhere((m) => m.poll != null).votes, {'me': 1});
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('a note shows above your photo', (tester) async {
    await open(tester);
    expect(find.text('Who has a speaker? 🔊'), findsOneWidget);
    await tester.tap(find.text('Add a note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Out for lunch');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Out for lunch'), findsOneWidget);
    await close(tester);
  });
}
