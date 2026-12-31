import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/chat_locks.dart';
import 'package:ping_chat/data_saver.dart';
import 'package:ping_chat/announcement.dart';
import 'package:ping_chat/games_open.dart';
import 'package:ping_chat/main.dart';
import 'package:ping_chat/mentions.dart';
import 'package:ping_chat/models.dart';
import 'package:ping_chat/ongoing_call.dart';
import 'package:ping_chat/scheduled.dart';
import 'package:ping_chat/screens/games_screen.dart';
import 'package:ping_chat/screens/me_screen.dart';
import 'package:ping_chat/services/community_service.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/translate.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'word_tiles_explained': true});
    gamesAreOpen = true;
    // The list of one test must not reach the next.
    ChatLocks.instance.start(DemoChatService());
    await DataSaver.instance.setOn(false);
  });

  Future<DemoChatService> open(WidgetTester tester,
      [Size size = const Size(375, 760)]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = DemoChatService();
    await tester.pumpWidget(PingApp(service: service));
    await tester.pumpAndSettle();
    return service;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  /// Long lists only build what is near, so this scrolls there first.
  Future<void> showInMe(WidgetTester tester, String text) async {
    await tester.dragUntilVisible(
        find.text(text), find.byType(MeScreen), const Offset(0, -120));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> pin(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.bySemanticsLabel(digit));
      await tester.pump();
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  test('a PIN is not saved as it is, and wrong tries have to wait', () async {
    final locks = ChatLocks.instance;
    final service = DemoChatService();
    locks.start(service);
    await locks.setPin('4826');
    await locks.setLocked('c1', true);
    expect(service.hidden.value.pinHash.contains('4826'), isFalse);
    expect(locks.needsPin('c1'), isTrue);
    expect(locks.check('0000'), isFalse);
    expect(locks.check('4826'), isTrue);
    for (var i = 0; i < 5; i++) {
      locks.check('0000');
    }
    expect(locks.waitLeft, greaterThan(Duration.zero));
    expect(locks.check('4826'), isFalse, reason: 'too many tries');
  });

  test('mentions', () {
    expect(mentionsIn('hey @Amina and @everyone!', ['Amina']),
        [(4, 10), (15, 24)]);
    expect(mentionsIn('mail me@amina.com', ['Amina']), isEmpty);
    expect(isMentioned('@Aminat come', 'Amina Bello'), isFalse);
    expect(isMentioned('@amina, come', 'Amina Bello'), isTrue);
    expect(typingMention('hi @Am', 6), 'Am');
    expect(typingMention('hi @', 4), '');
    expect(typingMention('hi @Am ', 7), isNull);
    expect(typingMention('a@b', 3), isNull);
  });

  test('Pidgin into rough English', () {
    expect(pidginToEnglish('Abeg, how you dey?'), 'Please, how are you?');
    expect(pidginToEnglish('No wahala'), 'No problem');
    expect(pidginToEnglish('Good morning'), isNull);
    expect(pidginToEnglish('Donkey'), isNull);
  });

  test('birthdays', () {
    AppUser born(String day) =>
        AppUser(id: 'a', name: 'A', username: 'a', birthday: day);
    expect(born('07-24').hasBirthdayOn(DateTime(2027, 7, 24)), isTrue);
    expect(born('').hasBirthdayOn(DateTime(2027, 7, 24)), isFalse);
    expect(born('02-29').hasBirthdayOn(DateTime(2027, 2, 28)), isTrue);
    expect(born('02-29').hasBirthdayOn(DateTime(2028, 2, 28)), isFalse);
  });

  test('there are 36 states and Abuja, each once', () {
    expect(Community.states.length, 37);
    expect(Community.states.map((s) => s.id).toSet().length, 37);
    expect(
        Community.states
            .every((s) => RegExp(r'^state_[a-z_]+$').hasMatch(s.id)),
        isTrue);
  });

  test('a scheduled message goes out once, when it is time', () async {
    final service = DemoChatService();
    final all = ScheduledMessages.instance;
    await all.start(service);
    final now = DateTime.now();
    await all.add('me_yusuf', 'Later', now.add(const Duration(hours: 1)));
    await all.add('me_yusuf', 'Now', now.subtract(const Duration(seconds: 1)));
    await Future.wait([all.sendDue(service), all.sendDue(service)]);
    await all.sendDue(service);
    final sent = await service.messages('me_yusuf', limit: 50).first;
    expect(sent.where((m) => m.text == 'Now').length, 1);
    expect(sent.where((m) => m.text == 'Later'), isEmpty);
    expect(all.of('me_yusuf').single.text, 'Later');
    // Still there after a restart.
    all.stop();
    await all.start(service);
    expect(all.of('me_yusuf').single.text, 'Later');
    all.stop();
  });

  testWidgets('hiding a chat takes it off the list until the PIN is typed',
      (tester) async {
    await open(tester);
    await tester.longPress(find.text('Yusuf Danladi'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Hide chat'));
    expect(find.text('Choose a chat PIN'), findsOneWidget);
    await pin(tester, '1234');
    await pin(tester, '1235');
    expect(find.text('That is not the same PIN.'), findsOneWidget);
    await pin(tester, '1234');
    expect(find.text('Yusuf Danladi'), findsNothing);

    // Not through the search either.
    await tap(tester, find.byTooltip('Search'));
    await tester.enterText(find.byType(CupertinoSearchTextField), 'Yusuf');
    await tester.pumpAndSettle();
    expect(find.text('Yusuf Danladi'), findsNothing);
    await tap(tester, find.byTooltip('Close search'));
    await tester.pumpAndSettle();

    // Nothing on the first screen gives it away. It is in Me.
    expect(find.text('Hidden chats'), findsNothing);
    await tap(tester, find.byIcon(CupertinoIcons.person_crop_circle));
    await showInMe(tester, 'Hidden chats');
    await tap(tester, find.text('Hidden chats'));
    await pin(tester, '9999');
    expect(find.text('That PIN is not right.'), findsOneWidget);
    await pin(tester, '1234');
    expect(find.text('Yusuf Danladi'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a locked chat shows nothing until the PIN is typed',
      (tester) async {
    final service = await open(tester);
    await ChatLocks.instance.setPin('1234');
    await ChatLocks.instance.setLocked('amina_me', true);
    await tester.pumpAndSettle();
    expect(find.text('And come early if you can'), findsNothing);
    await tester.tap(find.text('Amina Bello'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('This chat is locked'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    var chat =
        await tester.runAsync(() => service.conversation('amina_me').first);
    expect(chat!.unread['me'], 2, reason: 'not read behind the cover');
    await pin(tester, '1234');
    expect(find.text('This chat is locked'), findsNothing);
    chat = await tester.runAsync(() => service.conversation('amina_me').first);
    expect(chat!.unread['me'], 0);
    await tap(tester, find.byTooltip('Back'));
    expect(ChatLocks.instance.needsPin('amina_me'), isTrue,
        reason: 'locked again after leaving');
    await close(tester);
  });

  testWidgets('archived chats have their own row on the first screen',
      (tester) async {
    final service = await open(tester);
    await service.setArchived('me_yusuf', true);
    await tester.pumpAndSettle();
    expect(find.text('Yusuf Danladi'), findsNothing);
    await tap(tester, find.text('Archived'));
    expect(find.text('Yusuf Danladi'), findsOneWidget);
    await close(tester);
  });

  Future<void> openGames(WidgetTester tester, String chat) async {
    await tap(tester, find.text(chat).first);
    await tap(tester, find.byTooltip('Add something'));
    await tap(tester, find.text('Games'));
  }

  for (final size in const [Size(320, 568), Size(390, 844), Size(1100, 800)]) {
    testWidgets('every game opens at ${size.width.round()} wide',
        (tester) async {
      await open(tester, size);
      await openGames(tester, 'Project team');
      for (final title in [
        'Whot',
        'Ludo',
        'Naija trivia',
        'Guess the song',
        'Pidgin charades',
        'Word tiles',
      ]) {
        await tester.scrollUntilVisible(find.text(title).last, 120,
            scrollable: find.byType(Scrollable).last);
        await tester.tap(find.text(title).last);
        // The others join and play meanwhile.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 700));
        }
        if (find.text('Start').evaluate().isNotEmpty) {
          await tester.ensureVisible(find.text('Start'));
          await tester.pump();
          await tester.tap(find.text('Start'));
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('Start'), findsNothing, reason: title);
        }
        await tester.pump(const Duration(milliseconds: 500));
        final error = tester.takeException();
        if (error is FlutterError) debugPrint(error.toStringDeep());
        expect(error, isNull, reason: title);
        await tester.tap(find.byTooltip('Back').last);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      await close(tester);
    });
  }

  testWidgets('a quiz from the first question to the result', (tester) async {
    await open(tester);
    await openGames(tester, 'Amina Bello');
    await tap(tester, find.text('Naija trivia'));
    for (var i = 1; i <= 10; i++) {
      expect(find.text('Question $i of 10'), findsOneWidget);
      final options = find.byWidgetPredicate((w) =>
          w is Container || w is AnimatedContainer
              ? (w is AnimatedContainer && w.constraints?.minHeight == 54)
              : false);
      await tester.tap(options.first);
      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('You got'), findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    await close(tester);
  });

  testWidgets('a message from the admin stays until you close it',
      (tester) async {
    await open(tester);
    final service = DemoChatService();
    await service.sendAnnouncement('Word tiles is here');
    await Announcements.instance.load(service.announcement);
    await tester.pumpAndSettle();
    expect(find.text('Word tiles is here'), findsOneWidget);
    await tap(tester, find.byTooltip('Close').first);
    expect(find.text('Word tiles is here'), findsNothing);
    await Announcements.instance.load(service.announcement);
    await tester.pumpAndSettle();
    expect(find.text('Word tiles is here'), findsNothing);
    await close(tester);
  });

  testWidgets('games asked for in a call open, but not past a lock',
      (tester) async {
    await open(tester);
    OngoingCall.instance.wantsGames.value = 'me_yusuf';
    await tester.pumpAndSettle();
    expect(find.byType(GamesScreen), findsOneWidget);
    await tap(tester, find.byTooltip('Back'));
    await ChatLocks.instance.setPin('1234');
    await ChatLocks.instance.setLocked('me_yusuf', true);
    OngoingCall.instance.wantsGames.value = 'me_yusuf';
    await tester.pumpAndSettle();
    expect(find.byType(GamesScreen), findsNothing);
    await pin(tester, '1234');
    expect(find.byType(GamesScreen), findsOneWidget);
    await close(tester);
  });

  testWidgets('an invitation takes answers', (tester) async {
    final service = await open(tester);
    await tap(tester, find.text('Yusuf Danladi').first);
    await tap(tester, find.byTooltip('Add something'));
    await tap(tester, find.text('Event'));
    await tester.enterText(find.byType(TextField).at(1), 'Beach day');
    await tester.pump();
    await tap(tester, find.text('Send invitation'));
    expect(find.text('Beach day'), findsOneWidget);
    await tester.tap(find.text('Maybe'));
    await tester.pump(const Duration(milliseconds: 500));
    final all = await tester
        .runAsync(() => service.messages('me_yusuf', limit: 9).first);
    expect(all!.firstWhere((m) => m.event != null).votes, {'me': 1});
    await close(tester);
  });

  testWidgets('typing @ offers names in a group', (tester) async {
    await open(tester);
    await tap(tester, find.text('Project team'));
    await tester.enterText(find.byType(TextField), 'hello @tu');
    await tester.pumpAndSettle();
    expect(find.text('@everyone'), findsNothing);
    await tap(tester, find.text('@Tunde'));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'hello @Tunde ');
    await close(tester);
  });

  testWidgets('communities: join and write', (tester) async {
    await open(tester);
    await tester.tap(find.byIcon(CupertinoIcons.person_2));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Communities'));
    expect(find.text('Lagos'), findsWidgets);
    await tester.enterText(
        find.byType(CupertinoSearchTextField).last, 'plateau');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Plateau'));
    await tap(tester, find.text('Join'));
    await tester.enterText(find.byType(TextField).last, 'Good morning Jos');
    await tap(tester, find.bySemanticsLabel('Send').last);
    expect(find.text('Good morning Jos'), findsWidgets);
    await close(tester);
  });

  testWidgets('saving a message', (tester) async {
    await open(tester);
    await tap(tester, find.text('Yusuf Danladi').first);
    await tester.longPress(find.text('Did you see the match?'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Save'));
    // The message at the bottom goes away again.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Back'));
    await tester.tap(find.byIcon(CupertinoIcons.person_crop_circle));
    await tester.pumpAndSettle();
    await showInMe(tester, 'Saved messages');
    await tap(tester, find.text('Saved messages'));
    expect(find.text('Did you see the match?'), findsOneWidget);
    await close(tester);
  });
}
