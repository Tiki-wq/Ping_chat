import 'dart:async';
import 'dart:math';

import 'server.dart';
import 'values.dart';

export 'server.dart' show DbException, Server;
export 'values.dart' show Blob, FieldValue, Timestamp;

/// Ping's database. What you change shows right away and is sent behind the
/// scenes. What others change arrives by itself.
class Db {
  Db(this.server) {
    line = LiveLine(server, _heard, _joined, (_) {});
  }

  static late Db instance;

  final Server server;
  late final LiveLine line;

  /// What the server said last, by path.
  final Map<String, _Doc> _known = {};
  final Set<_Watch> _watches = {};
  final List<_Commit> _waiting = [];
  final Map<String, int> _joins = {};

  String? get _uid => server.session.value?.uid;

  CollectionReference collection(String path) =>
      CollectionReference._(this, path);
  DocumentReference doc(String path) => DocumentReference._(this, path);
  WriteBatch batch() => WriteBatch._(this);

  /// After signing in.
  void open() => line.start();

  /// After signing out. Nothing of the last person may stay.
  void close() {
    line.stop();
    for (final w in _watches.toList()) {
      w.end();
    }
    for (final c in _waiting) {
      c.isOff = true;
      if (!c.done.isCompleted) {
        c.done.completeError(const DbException('unauthenticated'));
      }
    }
    _waiting.clear();
    _known.clear();
    _joins.clear();
  }

  void reconnect() => line.reopen();

  /// Reads first and then saves, and starts again if somebody else changed it
  /// in between. Unlike other changes, it fails if there is no connection.
  Future<T> runTransaction<T>(Future<T> Function(Transaction t) work,
      {Duration timeout = const Duration(seconds: 30),
      int maxAttempts = 5}) async {
    Future<T> run() async {
      for (var i = 1;; i++) {
        final t = Transaction._(this);
        final result = await work(t);
        if (t._writes.isEmpty) return result;
        try {
          await _commit(_Commit(t._writes, expect: t._seen, isQueued: false));
          return result;
        } on DbException catch (e) {
          if (e.code != 'aborted' || i >= maxAttempts) rethrow;
          await Future<void>.delayed(
              Duration(milliseconds: 60 * i + Random().nextInt(120)));
        }
      }
    }

    return run().timeout(timeout,
        onTimeout: () => throw const DbException('unavailable'));
  }

  // ------------------------------------------------------------- reading

  /// Asked for in the same moment, so they go in one question.
  final Map<String, Completer<_Doc>> _asking = {};

  Future<_Doc> _ask(String path) {
    if (_asking.isEmpty) scheduleMicrotask(_askNow);
    return (_asking[path] ??= Completer()).future;
  }

  void _askNow() {
    final all = Map.of(_asking);
    _asking.clear();
    // Files can be large, and should not hold up the rest.
    final files = all.keys.where((p) => p.contains('/media/')).toSet();
    final rest = all.keys.where((p) => !files.contains(p)).toList();
    for (final path in files) {
      _askFor([path], all);
    }
    for (var i = 0; i < rest.length; i += 100) {
      _askFor(rest.sublist(i, min(i + 100, rest.length)), all);
    }
  }

  Future<void> _askFor(
      List<String> paths, Map<String, Completer<_Doc>> all) async {
    try {
      final had = {
        for (final p in paths)
          if (_known[p] case final d? when d.data != null) p: d,
      };
      final rows = await server.call('db_get', {
        'paths': paths,
        'known': {for (final e in had.entries) e.key: e.value.version},
      }) as List;
      for (final row in rows.cast<Map<Object?, Object?>>()) {
        final path = row['p'] as String, done = all[path]!;
        if (row['e'] != null) {
          _known.remove(path);
          done.completeError(DbException(row['e'] as String));
          continue;
        }
        done.complete(_keep(row, had[path]));
      }
    } catch (e, stack) {
      for (final p in paths) {
        if (!all[p]!.isCompleted) all[p]!.completeError(e, stack);
      }
    }
  }

  /// Remembers a row from the server, unless something newer is known.
  _Doc _keep(Map<Object?, Object?> row, _Doc? had) {
    final path = row['p'] as String;
    final version = (row['v'] as num).toInt();
    final data = row.containsKey('d')
        ? (row['d'] as Map).cast<String, Object?>()
        : had != null && had.version == version
            ? had.data
            : null;
    final now = _known[path];
    // Version 0 means that nothing is there. That is news, unless it was saved
    // while the question was on its way.
    if (now != null && now.version > version && version > 0) return now;
    final doc = _Doc(version, data);
    // Files are kept by those who asked for them.
    if (!path.contains('/media/')) _known[path] = doc;
    return doc;
  }

  void _tidy() {
    if (_known.length < 1500) return;
    final used = {for (final w in _watches) ...w.paths};
    _known.removeWhere((path, _) =>
        !used.contains(path) && !_waiting.any((c) => c.touches(path)));
  }

  /// How a document looks here, with the changes that are still on their way.
  Map<String, Object?>? _view(String path, [_Doc? from]) {
    var data = (from ?? _known[path])?.data;
    for (final c in _waiting) {
      for (final w in c.writes) {
        if (w.path == path) data = w.applyTo(data);
      }
    }
    return data;
  }

  bool _isWaiting(String path) => _waiting.any((c) => c.touches(path));

  DocumentSnapshot _snap(String path, [_Doc? from]) => DocumentSnapshot._(
      DocumentReference._(this, path),
      _view(path, from),
      SnapshotMetadata._(_isWaiting(path), !line.isOpen.value));

  // -------------------------------------------------------------- saving

  Future<void> _commit(_Commit commit) {
    _waiting.add(commit);
    _touched(commit.paths);
    _send(commit);
    return commit.done.future;
  }

  Future<void> _send(_Commit commit) async {
    // Changes to the same thing go one after the other.
    final before = [
      for (final c in _waiting.takeWhile((c) => !identical(c, commit)))
        if (c.paths.any(commit.paths.contains)) c.over.future,
    ];
    await Future.wait(before);
    var wait = 1;
    while (!commit.isOff) {
      try {
        final answer = await server.call('db_commit', {
          'writes': [for (final w in commit.writes) w.json],
          'expect': commit.expect,
          'once': commit.id,
        }) as Map;
        if (commit.isOff) break;
        _saved(commit, answer);
        commit.done.complete();
        break;
      } catch (e, stack) {
        if (commit.isOff) break;
        if (e is DbException && e.isPassing && commit.isQueued) {
          // Goes out when the connection is back.
          await _pause(Duration(seconds: wait));
          wait = min(wait * 2, 20);
          continue;
        }
        _waiting.remove(commit);
        commit.done.completeError(e, stack);
        _touched(commit.paths);
        break;
      }
    }
    if (!commit.over.isCompleted) commit.over.complete();
  }

  /// Waits, but no longer than until the connection is back.
  Future<void> _pause(Duration time) {
    final done = Completer<void>();
    late final Timer timer;
    void check() {
      if (line.isOpen.value && !done.isCompleted) done.complete();
    }

    timer = Timer(time, () {
      if (!done.isCompleted) done.complete();
    });
    line.isOpen.addListener(check);
    return done.future.whenComplete(() {
      timer.cancel();
      line.isOpen.removeListener(check);
    });
  }

  void _saved(_Commit commit, Map<Object?, Object?> answer) {
    final versions = (answer['v'] as Map).cast<String, Object?>();
    final time = {r'$t': answer['t']};
    for (final path in commit.paths) {
      final version = (versions[path] as num?)?.toInt();
      final known = _known[path];
      if (version == null || path.contains('/media/')) continue;
      // Somebody else changed it after us, and that arrived first.
      if (known != null && known.version >= version) continue;
      var data = known?.data;
      // Only what is known completely can be worked out here.
      final canTell = known?.data != null ||
          commit.writes.any((w) => w.path == path && w.isWhole);
      if (!canTell) continue;
      for (final w in commit.writes) {
        if (w.path == path) data = w.applyTo(data);
      }
      _known[path] = _Doc(
          version, _withTime(data, time) as Map<String, Object?>?,
          isGuess: true);
    }
    _waiting.remove(commit);
    _touched(commit.paths);
  }

  /// Fills in the time that the server gave.
  static Object? _withTime(Object? value, Map<String, Object?> time) {
    if (value is List) return [for (final v in value) _withTime(v, time)];
    if (value is! Map) return value;
    if (value.containsKey(r'$now')) return time;
    if (value.containsKey(r'$b') || value.containsKey(r'$t')) return value;
    return <String, Object?>{
      for (final e in value.entries) e.key as String: _withTime(e.value, time),
    };
  }

  // -------------------------------------------------------- live updates

  /// The line on which changes to this path are announced.
  String? _topicOf(String path) {
    final p = path.split('/');
    return switch (p[0]) {
      'presence' => 'presence:${p[1]}',
      'communities' when p.length > 2 => 'community:${p[1]}',
      'feedback' => 'feedback',
      'users' when p.length > 2 && p[1] == _uid => 'user:$_uid',
      'conversations' ||
      'calls' ||
      'follows' ||
      'friendRequests' =>
        'user:$_uid',
      _ => null,
    };
  }

  void _start(_Watch watch) {
    _watches.add(watch);
    final topic = watch.topic = _topicOf(watch.path);
    if (topic != null) {
      _joins[topic] = (_joins[topic] ?? 0) + 1;
      line.join(topic);
    }
    watch.load();
  }

  void _stop(_Watch watch) {
    if (!_watches.remove(watch)) return;
    final topic = watch.topic;
    if (topic == null) return;
    _joins[topic] = (_joins[topic] ?? 1) - 1;
    // Often opened again right away. Your own line always stays.
    if (topic.startsWith('user:')) return;
    Timer(const Duration(seconds: 5), () {
      if ((_joins[topic] ?? 0) <= 0) {
        _joins.remove(topic);
        line.leave(topic);
      }
    });
  }

  /// Something may have been missed while the line was down.
  void _joined(String topic) {
    for (final w in _watches.toList()) {
      if (w.topic == topic) w.load();
    }
    _tidy();
  }

  void _heard(List<Object?> changes) {
    final touched = <String>[], missing = <String>[];
    for (final c in changes.cast<Map<Object?, Object?>>()) {
      final path = c['p'] as String;
      final version = (c['v'] as num).toInt();
      final known = _known[path];
      if (known != null &&
          (known.version > version ||
              known.version == version && !known.isGuess)) {
        continue;
      }
      if (c['x'] != null) {
        _known[path] = _Doc(version, null);
        touched.add(path);
      } else if (c['d'] case final Map<Object?, Object?> d) {
        _known[path] = _Doc(version, d.cast<String, Object?>());
        touched.add(path);
      } else if (known?.version != version &&
          _watches.any((w) => w.covers(path))) {
        missing.add(path);
      }
    }
    _touched(touched);
    for (final path in missing) {
      _ask(path).then((_) => _touched([path]), onError: (Object _) {
        // The list is asked for again when the line comes back.
      });
    }
  }

  void _touched(Iterable<String> paths) {
    for (final w in _watches.toList()) {
      if (paths.any(w.covers)) w.show();
    }
  }
}

class _Doc {
  const _Doc(this.version, this.data, {this.isGuess = false});

  final int version;
  final Map<String, Object?>? data;

  /// Worked out here after saving. What the server sends is better.
  final bool isGuess;
}

class _Write {
  _Write(this.op, this.path, [Map<String, Object?>? data])
      : data = data == null
            ? null
            : {for (final e in data.entries) e.key: pack(e.value)};

  final String op, path;
  final Map<String, Object?>? data;

  /// Says everything, whatever was there before.
  bool get isWhole => op == 'set' || op == 'delete';

  Map<String, Object?> get json =>
      {'op': op, 'p': path, if (data != null) 'd': data};

  Map<String, Object?>? applyTo(Map<String, Object?>? old) {
    switch (op) {
      case 'delete':
        return null;
      case 'update':
        if (old == null) return null;
        var result = old;
        for (final e in data!.entries) {
          result = put(result, e.key.split('.'), e.value);
        }
        return result;
      default:
        return settle(old, data, merging: op == 'merge')
            as Map<String, Object?>?;
    }
  }
}

class _Commit {
  _Commit(this.writes, {this.expect = const {}, this.isQueued = true});

  final List<_Write> writes;
  final Map<String, int> expect;

  /// Waits for a connection. If not, it fails without one.
  final bool isQueued;

  final id = _newUuid();
  final done = Completer<void>();
  final over = Completer<void>();
  bool isOff = false;

  late final Set<String> paths = {for (final w in writes) w.path};

  bool touches(String path) => paths.contains(path);
}

final _random = Random.secure();

String _newUuid() {
  final b = List.generate(16, (_) => _random.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// Somebody who wants to know about every change of a document or a list.
class _Watch {
  _Watch.doc(this.db, this.path, this.out)
      : query = null,
        withMetadata = false;
  _Watch.query(this.db, Query this.query, this.out,
      {required this.withMetadata})
      : path = query._path;

  final Db db;
  final String path;
  final Query? query;
  final bool withMetadata;
  final StreamController<Object> out;

  String? topic;
  bool _isReady = false, _isLoading = false, _again = false, _isOver = false;
  int _tries = 0;
  Timer? _timer;
  List<DocumentSnapshot>? _last;

  Set<String> get paths =>
      query == null ? {path} : {for (final d in _last ?? const []) d.path};

  bool covers(String other) => query == null
      ? other == path
      : other.length > path.length &&
          other.startsWith('$path/') &&
          !other.contains('/', path.length + 1);

  void end() {
    if (_isOver) return;
    _isOver = true;
    _timer?.cancel();
    db._stop(this);
  }

  Future<void> load() async {
    if (_isOver) return;
    if (_isLoading) {
      _again = true;
      return;
    }
    _isLoading = true;
    _again = false;
    _timer?.cancel();
    try {
      final q = query;
      q == null ? await db._ask(path) : await _loadList(q);
      _tries = 0;
      if (_isOver) return;
      _isReady = true;
      show();
    } catch (e, stack) {
      if (_isOver) return;
      if (e is DbException && e.isPassing) {
        _timer = Timer(Duration(seconds: min(20, 1 << min(_tries++, 5))), load);
      } else {
        end();
        out.addError(e, stack);
      }
    } finally {
      _isLoading = false;
      if (_again && !_isOver) load().ignore();
    }
  }

  Future<void> _loadList(Query q) async {
    final before = {
      for (final d in q._find(waiting: false)) d: db._known[d]!,
    };
    final rows = await q._fetch(before);
    final there = {for (final r in rows) r['p'] as String};
    final isFull = q._limit != null && rows.length >= q._limit!;
    // What was here, but isn't any more.
    for (final e in before.entries) {
      if (there.contains(e.key) || !identical(db._known[e.key], e.value)) {
        continue;
      }
      if (!isFull || q._compare(e.key, rows.last['p'] as String) < 0) {
        db._known.remove(e.key);
      }
    }
  }

  void show() {
    if (_isOver || !_isReady) return;
    final q = query;
    if (q == null) {
      out.add(db._snap(path));
      return;
    }
    final now = [for (final p in q._find()) db._snap(p)];
    final last = _last;
    final changes = <DocumentChange>[];
    final had = {for (final d in last ?? const <DocumentSnapshot>[]) d.path: d};
    final has = {for (final d in now) d.path};
    for (final d in had.values) {
      if (!has.contains(d.path)) {
        changes.add(DocumentChange._(DocumentChangeType.removed, d));
      }
    }
    var isTheSame = true;
    for (final d in now) {
      final old = had[d.path];
      if (old == null) {
        changes.add(DocumentChange._(DocumentChangeType.added, d));
      } else if (!identical(old._data, d._data) &&
          !isSame(old._data, d._data)) {
        changes.add(DocumentChange._(DocumentChangeType.modified, d));
      } else if (old.metadata.hasPendingWrites != d.metadata.hasPendingWrites) {
        isTheSame = false;
      }
    }
    _last = now;
    // One was deleted from a list that shows only the newest: get the next.
    if (last != null &&
        q._limit != null &&
        last.length == q._limit &&
        now.length < last.length) {
      load().ignore();
    }
    if (last != null && changes.isEmpty && (isTheSame || !withMetadata)) {
      return;
    }
    out.add(QuerySnapshot._(now, changes, !db.line.isOpen.value));
  }
}

// ------------------------------------------------------------- the outside

class Query {
  Query._(this._db, this._path,
      {List<(String, String, Object?)> where = const [],
      String? order,
      bool isDescending = false,
      int? limit,
      (Object?, String)? after,
      String? from})
      : _where = where,
        _order = order,
        _isDescending = isDescending,
        _limit = limit,
        _after = after,
        _from = from;

  final Db _db;
  final String _path;
  final List<(String, String, Object?)> _where;
  final String? _order;
  final bool _isDescending;
  final int? _limit;
  final (Object?, String)? _after;
  final String? _from;

  Query _with(
          {List<(String, String, Object?)>? where,
          String? order,
          bool? isDescending,
          int? limit,
          (Object?, String)? after,
          String? from}) =>
      Query._(_db, _path,
          where: where ?? _where,
          order: order ?? _order,
          isDescending: isDescending ?? _isDescending,
          limit: limit ?? _limit,
          after: after ?? _after,
          from: from ?? _from);

  Query where(String field,
          {Object? isEqualTo,
          Object? isLessThan,
          Object? isLessThanOrEqualTo,
          Object? isGreaterThan,
          Object? isGreaterThanOrEqualTo,
          Object? arrayContains}) =>
      _with(where: [
        ..._where,
        if (isEqualTo != null) (field, '=', pack(isEqualTo)),
        if (isLessThan != null) (field, '<', pack(isLessThan)),
        if (isLessThanOrEqualTo != null)
          (field, '<=', pack(isLessThanOrEqualTo)),
        if (isGreaterThan != null) (field, '>', pack(isGreaterThan)),
        if (isGreaterThanOrEqualTo != null)
          (field, '>=', pack(isGreaterThanOrEqualTo)),
        if (arrayContains != null) (field, 'has', pack(arrayContains)),
      ]);

  Query orderBy(String field, {bool descending = false}) =>
      _with(order: field, isDescending: descending);

  Query limit(int count) => _with(limit: count);

  /// In the order of the ids, from this one on.
  Query startAtId(String id) => _with(from: id);

  Query startAfterDocument(DocumentSnapshot doc) =>
      _with(after: (doc._data?[_order], doc.id));

  Map<String, Object?> get _json => {
        'path': _path,
        if (_where.isNotEmpty)
          'where': [
            for (final (field, op, value) in _where) [field, op, value],
          ],
        if (_order != null) 'order': _order,
        if (_isDescending) 'desc': true,
        if (_limit != null) 'limit': _limit,
        if (_after case (final value, final id)) 'after': [value, id],
        if (_from != null) 'from': _from,
      };

  Future<List<Map<Object?, Object?>>> _fetch(Map<String, _Doc> had) async {
    final rows = await _db.server.call('db_query', {
      'q': _json,
      'known': {for (final e in had.entries) e.key: e.value.version},
    }) as List;
    final result = rows.cast<Map<Object?, Object?>>();
    for (final row in result) {
      _db._keep(row, had[row['p']]);
    }
    return result;
  }

  bool _fits(Map<String, Object?> data, String id) {
    for (final (field, op, value) in _where) {
      final x = data[field];
      final way = op == '=' || op == 'has' ? null : order(x, value);
      final fits = switch (op) {
        '=' => isSame(x, value),
        'has' => x is List && x.any((y) => isSame(y, value)),
        '<' => way != null && way < 0,
        '<=' => way != null && way <= 0,
        '>' => way != null && way > 0,
        _ => way != null && way >= 0,
      };
      if (!fits) return false;
    }
    if (_order != null && !data.containsKey(_order)) return false;
    if (_after case (final value, final after)) {
      var way = order(data[_order], value) ?? 0;
      if (way == 0) way = id.compareTo(after);
      if (_isDescending ? way >= 0 : way <= 0) return false;
    }
    return _from == null || id.compareTo(_from) >= 0;
  }

  int _compareData(Map<String, Object?>? a, String aId, Map<String, Object?>? b,
      String bId) {
    var way = _order == null ? 0 : order(a?[_order], b?[_order]) ?? 0;
    if (way == 0) way = aId.compareTo(bId);
    return _isDescending ? -way : way;
  }

  int _compare(String a, String b) => _compareData(
      _db._known[a]?.data, _idOf(a), _db._known[b]?.data, _idOf(b));

  /// The paths of everything here that fits, in order.
  List<String> _find({bool waiting = true}) {
    bool isHere(String p) =>
        p.length > _path.length &&
        p.startsWith('$_path/') &&
        !p.contains('/', _path.length + 1);
    final all = <String, Map<String, Object?>>{};
    void look(String p) {
      if (!isHere(p) || all.containsKey(p)) return;
      final data = waiting ? _db._view(p) : _db._known[p]?.data;
      if (data != null && _fits(data, _idOf(p))) all[p] = data;
    }

    _db._known.keys.forEach(look);
    if (waiting) {
      for (final c in _db._waiting) {
        c.paths.forEach(look);
      }
    }
    final paths = all.keys.toList()
      ..sort((a, b) => _compareData(all[a], _idOf(a), all[b], _idOf(b)));
    return _limit != null && paths.length > _limit
        ? paths.sublist(0, _limit)
        : paths;
  }

  Future<QuerySnapshot> get([GetOptions? options]) async {
    final had = {
      for (final p in _find(waiting: false)) p: _db._known[p]!,
    };
    final rows = await _fetch(had);
    return QuerySnapshot._([
      for (final row in rows)
        if (_db._snap(row['p'] as String, _db._known[row['p']]) case final d
            when d.exists)
          d,
    ], const [], false);
  }

  AggregateQuery count() => AggregateQuery._(this);

  Stream<QuerySnapshot> snapshots({bool includeMetadataChanges = false}) =>
      _follow((out) =>
          _Watch.query(_db, this, out, withMetadata: includeMetadataChanges));
}

Stream<T> _follow<T extends Object>(
    _Watch Function(StreamController<Object> out) open) {
  _Watch? watch;
  final out = StreamController<Object>();
  out.onListen = () {
    final w = watch = open(out);
    w.db._start(w);
  };
  out.onCancel = () => watch?.end();
  return out.stream.cast<T>();
}

class CollectionReference extends Query {
  CollectionReference._(super.db, super.path) : super._();

  DocumentReference doc([String? id]) =>
      DocumentReference._(_db, '$_path/${id ?? _newId()}');

  Future<DocumentReference> add(Map<String, Object?> data) async {
    final ref = doc();
    await ref.set(data);
    return ref;
  }
}

String _newId() {
  const letters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  return List.generate(20, (_) => letters[_random.nextInt(letters.length)])
      .join();
}

String _idOf(String path) => path.substring(path.lastIndexOf('/') + 1);

class DocumentReference {
  DocumentReference._(this._db, this.path);

  final Db _db;
  final String path;

  String get id => _idOf(path);

  CollectionReference collection(String name) =>
      CollectionReference._(_db, '$path/$name');

  Future<DocumentSnapshot> get([GetOptions? options]) async =>
      _db._snap(path, await _db._ask(path));

  Stream<DocumentSnapshot> snapshots() =>
      _follow((out) => _Watch.doc(_db, path, out));

  Future<void> set(Map<String, Object?> data, [SetOptions? options]) =>
      (_db.batch()..set(this, data, options)).commit();
  Future<void> update(Map<String, Object?> data) =>
      (_db.batch()..update(this, data)).commit();
  Future<void> delete() => (_db.batch()..delete(this)).commit();
}

class SetOptions {
  const SetOptions({this.merge = false});

  final bool merge;
}

enum Source { server }

/// Everything is always asked from the server, so there is nothing to choose.
class GetOptions {
  const GetOptions({required this.source});

  final Source source;
}

class SnapshotMetadata {
  const SnapshotMetadata._(this.hasPendingWrites, this.isFromCache);

  final bool hasPendingWrites, isFromCache;
}

class DocumentSnapshot {
  DocumentSnapshot._(this.reference, this._data, this.metadata);

  final DocumentReference reference;
  final Map<String, Object?>? _data;
  final SnapshotMetadata metadata;

  String get id => reference.id;
  String get path => reference.path;
  bool get exists => _data != null;

  Map<String, dynamic>? data() => unpack(_data) as Map<String, dynamic>?;
}

/// One from a list, which is always there.
extension type QueryDocumentSnapshot(DocumentSnapshot doc)
    implements DocumentSnapshot {
  Map<String, dynamic> data() => doc.data()!;
}

class QuerySnapshot {
  QuerySnapshot._(this._docs, this.docChanges, bool isFromCache)
      : metadata = SnapshotMetadata._(false, isFromCache);

  final List<DocumentSnapshot> _docs;
  final List<DocumentChange> docChanges;
  final SnapshotMetadata metadata;

  List<QueryDocumentSnapshot> get docs => _docs.cast<QueryDocumentSnapshot>();
  int get size => _docs.length;
}

enum DocumentChangeType { added, modified, removed }

class DocumentChange {
  DocumentChange._(this.type, DocumentSnapshot doc)
      : doc = QueryDocumentSnapshot(doc);

  final DocumentChangeType type;
  final QueryDocumentSnapshot doc;
}

class AggregateQuery {
  AggregateQuery._(this._query);

  final Query _query;

  Future<AggregateQuerySnapshot> get() async => AggregateQuerySnapshot._(
      (await _query._db.server.call('db_count', {'q': _query._json}) as num)
          .toInt());
}

class AggregateQuerySnapshot {
  AggregateQuerySnapshot._(this.count);

  final int? count;
}

/// Several changes at once: all of them, or none.
class WriteBatch {
  WriteBatch._(this._db);

  final Db _db;
  final List<_Write> _writes = [];

  void set(DocumentReference doc, Map<String, Object?> data,
          [SetOptions? options]) =>
      _writes.add(
          _Write(options?.merge ?? false ? 'merge' : 'set', doc.path, data));
  void update(DocumentReference doc, Map<String, Object?> data) =>
      _writes.add(_Write('update', doc.path, data));
  void delete(DocumentReference doc) => _writes.add(_Write('delete', doc.path));

  Future<void> commit() =>
      _writes.isEmpty ? Future.value() : _db._commit(_Commit(_writes));
}

class Transaction {
  Transaction._(this._db);

  final Db _db;
  final List<_Write> _writes = [];
  final Map<String, int> _seen = {};

  Future<DocumentSnapshot> get(DocumentReference doc) async {
    final now = await _db._ask(doc.path);
    _seen[doc.path] = now.data == null ? 0 : now.version;
    return DocumentSnapshot._(
        doc, now.data, const SnapshotMetadata._(false, false));
  }

  void set(DocumentReference doc, Map<String, Object?> data) =>
      _writes.add(_Write('set', doc.path, data));
  void update(DocumentReference doc, Map<String, Object?> data) =>
      _writes.add(_Write('update', doc.path, data));
  void delete(DocumentReference doc) => _writes.add(_Write('delete', doc.path));
}
