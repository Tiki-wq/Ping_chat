import 'dart:async';

/// Keeps a stream open for a while after nobody listens any more. Opening a
/// chat reads all of its newest messages, so going back and forth between two
/// chats would otherwise pay for the same messages every time.
class KeptStreams<T> {
  KeptStreams({this.stay = const Duration(minutes: 5), this.most = 5});

  final Duration stay;

  /// How many may wait at once. The one left longest ago goes first.
  final int most;

  final Map<String, _Kept<T>> _all = {};

  Stream<T> follow(String key, Stream<T> Function() open) {
    late final StreamController<T> out;
    StreamSubscription<T>? sub;
    late _Kept<T> kept;
    out = StreamController<T>(
      onListen: () {
        // A broken one is not worth waiting for.
        if (_all[key]?.isBroken ?? false) _drop(key);
        kept = _all.remove(key) ?? _Kept<T>();
        _all[key] = kept; // Last in the row again.
        kept.users++;
        kept.timer?.cancel();
        if (kept.hasLatest) out.add(kept.latest as T);
        sub = kept.changes.stream.listen(out.add, onError: out.addError);
        kept.source ??= open().listen((value) {
          kept
            ..latest = value
            ..hasLatest = true
            ..isBroken = false
            ..changes.add(value);
        }, onError: (Object error, StackTrace stack) {
          kept
            ..isBroken = true
            ..changes.addError(error, stack);
        });
      },
      onCancel: () {
        sub?.cancel();
        kept.users--;
        if (kept.users > 0 || !identical(_all[key], kept)) return;
        kept.timer = Timer(stay, () => _drop(key));
        final waiting = [
          for (final e in _all.entries)
            if (e.value.users == 0) e.key,
        ];
        for (final old in waiting
            .take(waiting.length - most < 0 ? 0 : waiting.length - most)) {
          _drop(old);
        }
      },
    );
    return out.stream;
  }

  void _drop(String key) {
    final kept = _all.remove(key);
    kept?.timer?.cancel();
    kept?.source?.cancel().ignore();
  }

  /// Call when somebody signs in or out.
  void clear() => _all.keys.toList().forEach(_drop);
}

class _Kept<T> {
  final changes = StreamController<T>.broadcast();
  StreamSubscription<T>? source;
  Timer? timer;
  T? latest;
  bool hasLatest = false;
  bool isBroken = false;
  int users = 0;
}
