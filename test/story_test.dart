import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/models.dart';
import 'package:ping_chat/screens/story_screens.dart';
import 'package:ping_chat/seen_stories.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/services/live_streams.dart';
import 'package:ping_chat/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

var _next = 0;

Story _story(String owner, String text, {bool hasPhoto = false}) {
  final now = DateTime.now();
  return Story(
    id: 'test${_next++}',
    ownerId: owner,
    text: text,
    hasPhoto: hasPhoto,
    createdAt: now,
    expiresAt: now.add(Story.lifetime),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final sent = <String>[];

  Future<void> open(WidgetTester tester, List<List<Story>> people,
      {DemoChatService? service}) async {
    sent.clear();
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => StoryViewer(
              service: service ?? DemoChatService(),
              people: [
                for (final list in people)
                  StoryPerson(name: list.first.ownerId, stories: list),
              ],
              onReply: (story, text) async => sent.add('${story.text}: $text'),
            ),
          )),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  }

  testWidgets('goes on to the next person, and back', (tester) async {
    await open(tester, [
      [_story('amina', 'one')],
      [_story('yusuf', 'two')],
    ]);
    expect(find.text('one'), findsOneWidget);
    await tester.tapAt(const Offset(600, 250));
    await tester.pump();
    expect(find.text('two'), findsOneWidget);
    await tester.tapAt(const Offset(60, 250));
    await tester.pump();
    expect(find.text('one'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6)); // By itself too.
    await tester.pump();
    expect(find.text('two'), findsOneWidget);
    await tester.tapAt(const Offset(600, 250));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    await close(tester);
  });

  testWidgets('reactions are sent, and missing one does not skip',
      (tester) async {
    await open(tester, [
      [_story('amina', 'one'), _story('amina', 'two')],
    ]);
    final laugh = tester.getCenter(find.text('😂'));
    final fire = tester.getCenter(find.text('🔥'));
    await tester.tapAt(Offset((laugh.dx + fire.dx) / 2, laugh.dy));
    await tester.pump();
    expect(find.text('one'), findsOneWidget);
    expect(sent, isEmpty);

    await tester.tapAt(laugh);
    await tester.pump(const Duration(milliseconds: 300));
    expect(sent, ['one: 😂']);
    expect(find.text('Sent 😂'), findsOneWidget);
    await close(tester);
  });

  testWidgets('stands still while you type', (tester) async {
    await open(tester, [
      [_story('amina', 'one'), _story('amina', 'two')],
    ]);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(find.text('one'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Nice');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 300));
    expect(sent, ['one: Nice']);
    await close(tester);
  });

  testWidgets('arrow keys and space work', (tester) async {
    await open(tester, [
      [_story('amina', 'one'), _story('amina', 'two')],
    ]);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(find.text('one'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.text('two'), findsOneWidget);
    await close(tester);
  });

  testWidgets('deleting one of your stories keeps the others open',
      (tester) async {
    await open(tester, [
      [_story('me', 'one'), _story('me', 'two')],
    ]);
    await tester.tap(find.byTooltip('Delete story'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('one'), findsNothing);
    expect(find.text('two'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a photo that did not load can be tried again', (tester) async {
    final story = _story('amina', '', hasPhoto: true);
    final service = _PhotoService();
    await open(
        tester,
        [
          [story],
        ],
        service: service);
    expect(find.text('Could not load this photo.'), findsOneWidget);
    expect(SeenStories.instance.contains(story.id), isFalse);
    service.photo = await tester.runAsync(() async =>
        (await rootBundle.load('assets/logo.png')).buffer.asUint8List());
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Photo story'), findsOneWidget);
    expect(SeenStories.instance.contains(story.id), isTrue);
    await close(tester);
  });

  testWidgets('asks before throwing a new story away', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: NewStoryScreen(service: DemoChatService(), chats: const [])));
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Throw this story away?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    await close(tester);
  });

  test('stories that are not shared are not asked for again', () async {
    final live = LiveStreams(firstWait: const Duration(milliseconds: 5));
    var opened = 0;
    final sub = live.follow<int>(() {
      opened++;
      return Stream.error('denied');
    }, retry: (e) => e != 'denied').listen((_) {}, onError: (Object _) {});
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(opened, 1);
    await sub.cancel();
  });
}

class _PhotoService extends DemoChatService {
  Uint8List? photo;

  @override
  Future<Uint8List?> loadStoryPhoto(Story story) async => photo;
}
