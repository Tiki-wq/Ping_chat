import 'dart:async';

/// Keeps live updates going. Firestore stops listening for good after an
/// error, so without this a chat would stay frozen until the page is reloaded.
class LiveStreams {
  LiveStreams({this.firstWait = const Duration(seconds: 2)});

  /// The wait after the first error. It doubles every time, up to 30 seconds.
  final Duration firstWait;
  static const _longestWait = Duration(seconds: 30);

  final Set<void Function()> _stopped = {};

  /// Follows a stream, and opens it again whenever it breaks. Only the first
  /// error in a row is passed on. Errors that [retry] turns down are final.
  Stream<T> follow<T>(Stream<T> Function() open,
      {bool Function(Object error)? retry}) {
    late final StreamController<T> out;
    StreamSubscription<T>? sub;
    Timer? timer;
    var wait = firstWait;
    var failing = false;
    late final void Function() start;

    void broke(Object error, StackTrace stack) {
      sub?.cancel().ignore();
      sub = null;
      if (!failing) out.addError(error, stack);
      failing = true;
      if (retry != null && !retry(error)) return;
      _stopped.add(start);
      timer = Timer(wait, start);
      wait = wait * 2 > _longestWait ? _longestWait : wait * 2;
    }

    start = () {
      timer?.cancel();
      _stopped.remove(start);
      try {
        sub = open().listen((value) {
          failing = false;
          wait = firstWait;
          out.add(value);
        }, onError: broke);
      } catch (error, stack) {
        broke(error, stack);
      }
    };

    out = StreamController<T>(
      onListen: start,
      onCancel: () {
        timer?.cancel();
        _stopped.remove(start);
        return sub?.cancel();
      },
    );
    return out.stream;
  }

  /// Opens the broken ones now instead of waiting.
  void restartStopped() {
    for (final start in _stopped.toList()) {
      start();
    }
  }
}
