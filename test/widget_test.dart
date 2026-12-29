import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/call_config.dart';
import 'package:ping_chat/main.dart';
import 'package:ping_chat/models.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/services/live_streams.dart';
import 'package:ping_chat/time_format.dart';
import 'package:ping_chat/voice_codec.dart';
import 'package:ping_chat/widgets/sticker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingService extends DemoChatService {
  int refreshes = 0;

  @override
  Future<void> refresh() {
    refreshes++;
    return super.refresh();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows the chat list', (tester) async {
    await tester.pumpWidget(PingApp(service: DemoChatService()));
    await tester.pumpAndSettle();
    expect(find.text('Chats'), findsWidgets); // The title and the tab.
    expect(find.text('Amina Bello'), findsOneWidget);
    expect(find.text('Project team'), findsOneWidget);
  });

  test('live updates start again after an error', () async {
    final live = LiveStreams(firstWait: const Duration(milliseconds: 10));
    final opened = <StreamController<int>>[];
    final values = <int>[];
    var errors = 0;
    final sub = live.follow(() {
      opened.add(StreamController<int>());
      return opened.last.stream;
    }).listen(values.add, onError: (Object _) => errors++);

    opened.last.add(1);
    await pumpEventQueue();
    opened.last.addError('lost');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(opened, hasLength(2));
    opened.last.add(2);
    await pumpEventQueue();
    expect(values, [1, 2]);
    expect(errors, 1);

    await sub.cancel();
    expect(opened.last.hasListener, isFalse);
  });

  test('refreshing does not wait for the next try', () async {
    final live = LiveStreams(firstWait: const Duration(minutes: 5));
    final opened = <StreamController<int>>[];
    final sub = live.follow(() {
      opened.add(StreamController<int>());
      return opened.last.stream;
    }).listen((_) {}, onError: (Object _) {});

    live.restartStopped();
    expect(opened, hasLength(1)); // Working ones are left alone.
    opened.last.addError('lost');
    await pumpEventQueue();
    live.restartStopped();
    expect(opened, hasLength(2));
    await sub.cancel();
  });

  testWidgets('swiping down reloads chats and messages', (tester) async {
    final service = _CountingService();
    await tester.pumpWidget(PingApp(service: service));
    await tester.pumpAndSettle();
    await tester.fling(find.text('Amina Bello'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();
    expect(service.refreshes, 1);

    await tester.tap(find.text('Yusuf Danladi'));
    await tester.pumpAndSettle();
    await tester.fling(
        find.text('Did you see the match?'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();
    expect(service.refreshes, 2);
    await tester.pumpWidget(const SizedBox());
  });

  test('a reaction can be added and removed', () async {
    final service = DemoChatService();
    Future<Map<String, String>> reactions() async =>
        (await service.messages('amina_me', limit: 1).first).first.reactions;
    final message = (await service.messages('amina_me', limit: 1).first).first;

    await service.react('amina_me', message, '👍');
    expect(await reactions(), {'me': '👍'});
    await service.react('amina_me', message, null);
    expect(await reactions(), isEmpty);
  });

  test('a sticker and a notice can be sent', () async {
    final service = DemoChatService();
    final chat = (await service.conversation('amina_me').first)!;
    await service.sendMessage(chat, const Draft(sticker: 'ok'));
    await service.sendMessage(chat, const Draft.notice('changed the theme'));
    final latest = await service.messages('amina_me', limit: 2).first;
    expect(latest[0].isNotice, isTrue);
    expect(latest[1].preview, 'Sticker');
  });

  test('packed voice sounds like the original', () {
    final samples = Int16List.fromList(
        [for (var i = 0; i < 4000; i++) ((i % 160) - 80) * 100]);
    final back = unpackVoice(packVoice(samples));
    expect(back.length, samples.length);
    var gap = 0;
    for (var i = 500; i < samples.length; i++) {
      gap += (back[i] - samples[i]).abs();
    }
    expect(gap / 3500, lessThan(900));
  });

  test('reads GIPHY results', () {
    final gifs = gifsFrom('{"data":[{"images":{"fixed_width":{"url":'
        '"https://media1.giphy.com/a.gif","width":"200","height":"150"}}},'
        '{"images":{}}]}');
    expect(gifs.single.height, 150);
  });

  test('calls use your own relay only when it is set up', () {
    Map<String, dynamic> relay(String username, String password) =>
        iceServersFor(username, password).last;

    final own = relay('me', 'secret');
    expect(own['username'], 'me');
    expect(own['credential'], 'secret');
    expect(own['urls'], everyElement(contains('standard.relay.metered.ca')));

    final shared = relay('me', '');
    expect(shared['username'], endsWith(':ping'));
    expect(shared['urls'], everyElement(contains('openrelay')));
  });

  test('day labels', () {
    final now = DateTime(2026, 12, 28, 13);
    expect(dayLabel(DateTime(2026, 12, 28, 1), now: now), 'Today');
    expect(dayLabel(DateTime(2026, 12, 27, 23), now: now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 12, 3), now: now), '3 Dec');
    expect(dayLabel(DateTime(2025, 12, 3), now: now), '3 Dec 2025');
  });
}
