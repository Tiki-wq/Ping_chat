import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/services/kept_streams.dart';

void main() {
  late Map<String, StreamController<int>> sources;
  late int opened;
  late KeptStreams<int> kept;

  Stream<int> follow(String key) => kept.follow(key, () {
        opened++;
        return (sources[key] = StreamController<int>()).stream;
      });

  setUp(() {
    sources = {};
    opened = 0;
    kept = KeptStreams<int>(stay: const Duration(milliseconds: 60), most: 2);
  });

  test('coming back soon opens nothing and has what arrived since', () async {
    final first = <int>[], again = <int>[];
    var sub = follow('a').listen(first.add);
    sources['a']!.add(1);
    await pumpEventQueue();
    await sub.cancel();
    sources['a']!.add(2);
    await pumpEventQueue();
    sub = follow('a').listen(again.add);
    await pumpEventQueue();
    sources['a']!.add(3);
    await pumpEventQueue();
    expect(first, [1]);
    expect(again, [2, 3]);
    expect(opened, 1);
    await sub.cancel();
  });

  test('closes after a while', () async {
    final sub = follow('a').listen((_) {});
    await pumpEventQueue();
    await sub.cancel();
    expect(sources['a']!.hasListener, true);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(sources['a']!.hasListener, false);
  });

  test('keeps only a few, and never closes one in use', () async {
    final used = follow('used').listen((_) {});
    for (final key in ['a', 'b', 'c']) {
      await follow(key).listen((_) {}).cancel();
    }
    expect(sources['a']!.hasListener, false);
    expect(sources['c']!.hasListener, true);
    expect(sources['used']!.hasListener, true);
    kept.clear();
    expect(sources['c']!.hasListener, false);
    await used.cancel();
  });

  test('opens a broken one again', () async {
    final sub = follow('a').listen((_) {}, onError: (Object _) {});
    sources['a']!.addError('no');
    await pumpEventQueue();
    await sub.cancel();
    final next = follow('a').listen((_) {});
    expect(opened, 2);
    await next.cancel();
  });
}
