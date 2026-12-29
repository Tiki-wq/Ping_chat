import 'dart:async';

/// Lets an open chat follow the chat list that is already being watched.
/// Watching the same chat a second time would double what every change costs.
class SharedList<T> {
  List<T>? _latest;
  final _changes = StreamController<List<T>>.broadcast();

  void put(List<T> list) {
    _latest = list;
    _changes.add(list);
  }

  /// Call when somebody signs in or out.
  void clear() => _latest = null;

  /// Follows one item. If it is not in the list, or leaves it, [alone] is
  /// followed instead.
  Stream<T?> follow(bool Function(T item) isIt, Stream<T?> Function() alone) {
    late final StreamController<T?> out;
    StreamSubscription<Object?>? sub;
    var onItsOwn = false;

    void goAlone() {
      if (onItsOwn) return;
      onItsOwn = true;
      sub?.cancel();
      sub = alone().listen(out.add, onError: out.addError);
    }

    void use(List<T> list) {
      if (onItsOwn) return;
      final found = list.where(isIt).firstOrNull;
      found == null ? goAlone() : out.add(found);
    }

    out = StreamController<T?>(
      onListen: () {
        final latest = _latest;
        if (latest == null) return goAlone();
        sub = _changes.stream.listen(use);
        use(latest);
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }
}
