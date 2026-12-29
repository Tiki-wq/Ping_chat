import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/services/shared_list.dart';

void main() {
  test('follows the list, and goes alone when the chat leaves it', () async {
    final shared = SharedList<(String, int)>();
    final own = StreamController<(String, int)?>();
    var opened = 0;
    final seen = <int?>[];
    shared.put([('a', 1), ('b', 1)]);
    final sub = shared.follow((c) => c.$1 == 'a', () {
      opened++;
      return own.stream;
    }).listen((c) => seen.add(c?.$2));
    await pumpEventQueue();
    shared.put([('a', 2)]);
    await pumpEventQueue();
    expect(seen, [1, 2]);
    expect(opened, 0);
    shared.put([('b', 2)]);
    await pumpEventQueue();
    own.add(('a', 3));
    await pumpEventQueue();
    shared.put([('a', 9)]);
    await pumpEventQueue();
    expect(seen, [1, 2, 3]);
    expect(opened, 1);
    await sub.cancel();
    expect(own.hasListener, isFalse);
  });

  test('goes alone when there is no list yet', () async {
    final shared = SharedList<int>();
    expect(await shared.follow((_) => true, () => Stream.value(7)).first, 7);
  });
}
