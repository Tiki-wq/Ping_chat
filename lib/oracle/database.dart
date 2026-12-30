import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'search.dart';
import 'writes.dart';

/// What somebody who is watching gets to see.
class View {
  const View(this.docs, {required this.isFromCache});

  final List<Doc> docs;

  /// True without a connection: this is only what the device still knew.
  final bool isFromCache;

  bool get isWaiting => docs.any((d) => d.waiting.isNotEmpty);
}

/// The connection with Ping's own server. It opens when it is needed, comes
/// back by itself, and then only asks for what has changed in the meantime.
class Database {
  Database({
    required this.address,
    required this.uid,
    required this.token,
    this.connect = WebSocketChannel.connect,
    this.patience = const Duration(seconds: 10),
  });

  final Uri address;

  /// Who is signed in right now, or null.
  final String? Function() uid;
  final Future<String?> Function(bool isRefused) token;
  final WebSocketChannel Function(Uri) connect;

  /// How long to wait before giving up on the connection for now.
  final Duration patience;

  static const _firstWait = Duration(milliseconds: 500);
  static const _longestWait = Duration(seconds: 15);
  static const _beat = Duration(seconds: 25);

  /// A tunnel or a change from WiFi to mobile data should not show.
  static const _grace = Duration(seconds: 5);

  final _random = Random.secure();
  int _number = 0;

  WebSocketChannel? _socket;
  String? _socketUid;
  bool _isOpen = false;
  bool _isOpening = false;
  bool _isOff = false;
  bool _wasRefused = false;
  bool _isOffline = false;
  Duration _wait = _firstWait;
  _Ask? _hello;
  Timer? _again, _beatTimer, _tokenTimer, _offlineTimer;
  DateTime _lastHeard = DateTime.now();

  final Map<int, _Ask> _asks = {};
  final Map<int, _Watch> _watches = {};
  final List<_Change> _changes = [];

  static FirebaseException _error(String code, [String? message]) =>
      FirebaseException(
          plugin: 'cloud_firestore', code: code, message: message);

  // --- For the app ---

  /// The document, with the changes that are still on their way.
  Future<Doc> get(String path, {bool onlyServer = false}) async {
    try {
      final m = await _ask({'do': 'get', 'path': path}, onlyServer: onlyServer);
      return _withChanges(
          m == null ? Doc(path, 0, null) : Doc.fromMessage(m as List));
    } on FirebaseException catch (e) {
      final known =
          e.code == 'unavailable' && !onlyServer ? _known(path) : null;
      if (known == null) rethrow;
      return known;
    }
  }

  Future<List<Doc>> find(Search search, {bool onlyServer = false}) async {
    final m = await _ask({'do': 'find', 'q': search.toMessage()},
        onlyServer: onlyServer);
    return _view(search, [
      for (final d in m! as List) Doc.fromMessage(d as List),
    ]);
  }

  Future<int> count(Search search) async =>
      ((await _ask({'do': 'count', 'q': search.toMessage()}))! as num).toInt();

  Stream<View> watchDoc(String path) => _watch(path, null);
  Stream<View> watch(Search search) => _watch(null, search);

  /// Shows the change at once. The future is done when it is saved, which can
  /// take until there is a connection again.
  Future<void> write(List<Write> writes) {
    final change = _Change(++_number, uid(), writes, {
      'do': 'commit',
      'id': _newId(),
      'writes': [for (final w in writes) w.toMessage()],
    });
    _changes.add(change);
    _show();
    _use();
    if (_isOpen) _sendChange(change);
    return change.done.future;
  }

  /// Saves only if nobody changed the [reads] in between.
  Future<void> writeIf(Map<String, int> reads, List<Write> writes) => _ask({
        'do': 'commit',
        'id': _newId(),
        'reads': reads,
        'writes': [for (final w in writes) w.toMessage()],
      }, onlyServer: true);

  Future<void> allSaved() =>
      Future.wait([for (final c in _changes) c.done.future.catchError((_) {})]);

  void turnOff() {
    _isOff = true;
    _drop();
  }

  void turnOn() {
    _isOff = false;
    _wait = _firstWait;
    _again?.cancel();
    _use();
  }

  /// Call when somebody signs in or out.
  void userChanged() {
    if (_socket != null || _isOpening) _use();
  }

  // --- Asking ---

  String _newId() {
    const letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return [
      for (var i = 0; i < 24; i++) letters[_random.nextInt(letters.length)],
    ].join();
  }

  Future<Object?> _ask(Map<String, Object?> message,
      {bool onlyServer = false}) {
    final ask = _Ask(++_number, message);
    _asks[ask.i] = ask;
    _use();
    if (_isOpen) _send(ask.i, message);
    // No need to wait long if we already know that there is no connection.
    final wait = _isOffline && !onlyServer ? patience ~/ 5 : patience;
    ask.timer = Timer(wait, () {
      _asks.remove(ask.i);
      ask.done.completeError(_error('unavailable', 'No connection.'));
    });
    return ask.done.future;
  }

  void _send(int i, Map<String, Object?> message) =>
      _socket?.sink.add(jsonEncode({'i': i, ...message}));

  void _sendChange(_Change change) => _send(change.i, change.message);

  void _sendWatch(_Watch w) => _send(w.i, {
        'do': 'listen',
        if (w.path != null) 'path': w.path,
        if (w.search != null) 'q': w.search!.toMessage(),
        'have': {for (final d in w.docs.values) d.path: d.version},
      });

  // --- Watching ---

  Stream<View> _watch(String? path, Search? search) {
    late final StreamController<View> out;
    _Watch? watch;
    out = StreamController<View>(
      onListen: () {
        final w = watch = _Watch(++_number, path, search, out);
        _watches[w.i] = w;
        _use();
        if (_isOpen) _sendWatch(w);
        // Something is better than nothing without a connection.
        w.timer = Timer(patience, () {
          if (!w.isLoaded) _showOne(w, even: true);
        });
      },
      onCancel: () {
        final w = watch!..timer?.cancel();
        if (_watches.remove(w.i) != null && _isOpen) {
          _send(w.i, {'do': 'stop'});
        }
      },
    );
    return out.stream;
  }

  Doc _withChanges(Doc doc) {
    for (final change in _changes) {
      for (final write in change.writes) {
        if (write.path != doc.path) continue;
        doc = Doc(doc.path, doc.version, write.applyTo(doc.data),
            waiting: [...doc.waiting, change.i]);
      }
    }
    return doc;
  }

  List<Doc> _view(Search search, Iterable<Doc> docs) {
    final all = {for (final d in docs) d.path: d};
    for (final change in _changes) {
      for (final write in change.writes) {
        // Other kinds only say what is different, which is not enough here.
        if (write.kind != 'set' ||
            !write.path.startsWith('${search.collection}/') ||
            write.path.indexOf('/', search.collection.length + 1) >= 0) {
          continue;
        }
        all.putIfAbsent(write.path, () => Doc(write.path, 0, null));
      }
    }
    final found = all.values.map(_withChanges).where(search.matches).toList()
      ..sort(search.compare);
    final limit = search.limit;
    return limit == null || found.length <= limit
        ? found
        : found.sublist(0, limit);
  }

  /// A document that somebody is watching anyway.
  Doc? _known(String path) {
    for (final w in _watches.values) {
      final doc = w.docs[path];
      if (doc != null) return _withChanges(doc);
    }
    final mine = _withChanges(Doc(path, 0, null));
    return mine.data == null ? null : mine;
  }

  void _show() => _watches.values.toList().forEach(_showOne);

  void _showOne(_Watch w, {bool even = false}) {
    if (!w.isLoaded && !even && !w.isShown) return;
    if (w.out.isClosed) return;
    w.isShown = true;
    final path = w.path;
    w.out.add(View(
        path != null
            ? [_withChanges(w.docs[path] ?? Doc(path, 0, null))]
            : _view(w.search!, w.docs.values),
        isFromCache: !w.isLoaded || _isOffline));
  }

  // --- The connection ---

  /// Makes sure that there is a connection, for the person who is signed in.
  void _use() {
    if (_isOff) return;
    if (_socketUid != uid() && (_socket != null || _isOpening)) {
      for (final w in _watches.values) {
        w.docs.clear();
      }
      // Never saved under the name of somebody else.
      for (final c in _changes.where((c) => c.uid != uid()).toList()) {
        _changes.remove(c);
        c.done.completeError(_error('cancelled', 'Signed out.'));
      }
      _wait = _firstWait;
      _drop();
      _again?.cancel();
    }
    if (_socket == null && !_isOpening && !(_again?.isActive ?? false)) {
      _open();
    }
  }

  Future<void> _open() async {
    _isOpening = true;
    final me = _socketUid = uid();
    bool isStale() => _isOff || me != uid() || _socketUid != me;
    WebSocketChannel? socket;
    try {
      final pass = me == null ? null : await token(_wasRefused);
      if (me != null && pass == null) throw _error('unauthenticated');
      if (isStale()) {
        _isOpening = false;
        return;
      }
      socket = connect(address);
      await socket.ready.timeout(patience);
      if (isStale()) {
        socket.sink.close().ignore();
        _isOpening = false;
        return;
      }
      _socket = socket;
      final hello = _hello = _Ask(++_number, const {});
      _asks[hello.i] = hello;
      final mine = socket;
      socket.stream.listen(
        (text) {
          if (identical(_socket, mine)) _receive(text as String);
        },
        onError: (Object _) => _lost(mine),
        onDone: () => _lost(mine),
      );
      _send(hello.i, {'do': 'auth', 'token': pass});
      try {
        await hello.done.future.timeout(patience);
        _wasRefused = false;
      } on FirebaseException catch (e) {
        _wasRefused = e.code == 'unauthenticated';
        rethrow;
      } finally {
        _hello = null;
        _asks.remove(hello.i);
      }
      if (!identical(_socket, mine)) return;
      _isOpening = false;
      _opened();
    } catch (_) {
      _isOpening = false;
      if (socket != null && identical(_socket, socket)) {
        _drop();
        _retry();
      } else {
        socket?.sink.close().ignore();
        _retry();
      }
    } finally {
      // Somebody else signed in while this was opening.
      if (!_isOpening && _socket == null && !_isOff && me != uid()) _use();
    }
  }

  void _opened() {
    _isOpen = true;
    _wait = _firstWait;
    _offlineTimer?.cancel();
    _offlineTimer = null;
    _isOffline = false;
    _changes.forEach(_sendChange);
    _asks.values.toList().forEach((a) => _send(a.i, a.message));
    _watches.values.forEach(_sendWatch);
    _lastHeard = DateTime.now();
    _beatTimer = Timer.periodic(_beat, (_) {
      if (DateTime.now().difference(_lastHeard) > _beat * 1.5) {
        final socket = _socket;
        if (socket != null) _lost(socket);
        return;
      }
      _send(++_number, {'do': 'ping'});
    });
    // The sign-in is good for an hour, so renew it before that.
    if (_socketUid != null) {
      _tokenTimer = Timer.periodic(const Duration(minutes: 20), (_) async {
        final mine = _socket;
        try {
          final pass = await token(false);
          if (pass != null && identical(_socket, mine)) {
            _send(++_number, {'do': 'auth', 'token': pass});
          }
        } catch (_) {} // Tries again next time.
      });
    }
  }

  void _receive(String text) {
    _lastHeard = DateTime.now();
    final m = jsonDecode(text) as Map<String, dynamic>;
    final code = m['error'] as String?;
    final error = code == null ? null : _error(code, m['message'] as String?);
    if (m['l'] case final int l) {
      final w = _watches[l];
      if (w == null) return;
      if (error != null) {
        _watches.remove(l);
        w.timer?.cancel();
        w.out.addError(error);
        w.out.close();
        return;
      }
      for (final path in m['gone'] as List) {
        w.docs.remove(path);
      }
      for (final d in m['set'] as List) {
        final doc = Doc.fromMessage(d as List);
        w.docs[doc.path] = doc;
      }
      final isFirst = !w.isLoaded;
      w.isLoaded = true;
      // If this is a change of our own, the news that it was saved comes right
      // after. Showing it now would count it twice for a moment.
      final isMine = _changes.any((c) => c.writes.any((change) =>
          (m['set'] as List).any((d) => (d as List)[0] == change.path)));
      if (isFirst || !isMine) _showOne(w);
      return;
    }
    final i = m['i'] as int;
    if (_asks[i] case final ask?) {
      _asks.remove(i);
      ask.timer?.cancel();
      if (ask.done.isCompleted) return;
      error == null
          ? ask.done.complete(m['ok'])
          : ask.done.completeError(error);
      return;
    }
    final at = _changes.indexWhere((c) => c.i == i);
    if (at < 0) return;
    // Not lost, only not now.
    if (code == 'unavailable') {
      final change = _changes[at];
      Timer(const Duration(seconds: 3), () {
        if (_isOpen && _changes.contains(change)) _sendChange(change);
      });
      return;
    }
    final change = _changes.removeAt(at);
    _show();
    error == null ? change.done.complete() : change.done.completeError(error);
  }

  void _lost(WebSocketChannel socket) {
    if (!identical(_socket, socket)) return;
    // Still introducing ourselves: _open sees the error and tries again.
    if (_hello case final hello? when !hello.done.isCompleted) {
      return hello.done.completeError(_error('unavailable'));
    }
    _drop();
    _retry();
  }

  void _drop() {
    final socket = _socket;
    _socket = null;
    _isOpen = false;
    _beatTimer?.cancel();
    _tokenTimer?.cancel();
    socket?.sink.close().ignore();
    if (_isOffline) return;
    _offlineTimer ??= Timer(_grace, () {
      _isOffline = true;
      _show();
    });
  }

  void _retry() {
    if (_isOff) return;
    _offlineTimer ??= Timer(_grace, () {
      _isOffline = true;
      _show();
    });
    _again?.cancel();
    // Not everybody at the same moment.
    final wait = _wait * (0.5 + _random.nextDouble() / 2);
    _wait = _wait * 2 > _longestWait ? _longestWait : _wait * 2;
    _again = Timer(wait, () {
      _again = null;
      if (_asks.isEmpty && _watches.isEmpty && _changes.isEmpty) return;
      _use();
    });
  }

  /// For tests.
  void dispose() {
    turnOff();
    _again?.cancel();
    _offlineTimer?.cancel();
    for (final ask in _asks.values) {
      ask.timer?.cancel();
    }
    for (final w in _watches.values) {
      w.timer?.cancel();
    }
  }
}

class _Ask {
  _Ask(this.i, this.message);

  final int i;
  final Map<String, Object?> message;
  final done = Completer<Object?>();
  Timer? timer;
}

class _Watch {
  _Watch(this.i, this.path, this.search, this.out);

  final int i;
  final String? path;
  final Search? search;
  final StreamController<View> out;
  final Map<String, Doc> docs = {};
  Timer? timer;
  bool isLoaded = false;
  bool isShown = false;
}

class _Change {
  _Change(this.i, this.uid, this.writes, this.message);

  final int i;
  final String? uid;
  final List<Write> writes;
  final Map<String, Object?> message;
  final done = Completer<void>();
}
