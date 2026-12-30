import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'database.dart';
import 'search.dart';
import 'values.dart';
import 'writes.dart';

/// Takes the place of Firestore, so that everything written for Firestore
/// works with Ping's own server and its Oracle database. People still sign in
/// with Firebase.
///
/// It can do what Ping uses. Anything else throws [UnimplementedError].
class OracleFirestore extends FirebaseFirestorePlatform {
  OracleFirestore(this.database, {FirebaseApp? app}) : super(appInstance: app);

  final Database database;

  /// Call after Firebase has started, and before anything uses Firestore.
  static void use(String address) {
    final auth = FirebaseAuth.instance;
    final database = Database(
      address: Uri.parse(address),
      uid: () => auth.currentUser?.uid,
      token: (isRefused) async => auth.currentUser?.getIdToken(isRefused),
    );
    auth.authStateChanges().listen((_) => database.userChanged());
    install(database);
  }

  static void install(Database database) {
    FirebaseFirestorePlatform.instance = OracleFirestore(database);
    FieldValueFactoryPlatform.instance = FillFactory();
  }

  @override
  Settings settings = const Settings();

  @override
  FirebaseFirestorePlatform delegateFor(
          {required FirebaseApp app, required String databaseId}) =>
      OracleFirestore(database, app: app);

  @override
  CollectionReferencePlatform collection(String collectionPath) =>
      _Collection(this, collectionPath);

  @override
  DocumentReferencePlatform doc(String documentPath) =>
      _DocRef(this, documentPath);

  @override
  WriteBatchPlatform batch() => _Batch(database);

  @override
  Future<void> disableNetwork() async => database.turnOff();

  @override
  Future<void> enableNetwork() async => database.turnOn();

  @override
  Future<void> waitForPendingWrites() => database.allSaved();

  @override
  Future<T?> runTransaction<T>(TransactionHandler<T> transactionHandler,
      {Duration timeout = const Duration(seconds: 30), int maxAttempts = 5}) {
    Future<T?> run() async {
      for (var attempt = 1;; attempt++) {
        final t = _Transaction(this);
        final result = await transactionHandler(t);
        try {
          await database.writeIf(t.reads, t.writes);
          return result;
        } on FirebaseException catch (e) {
          if (e.code != 'aborted' || attempt >= maxAttempts) rethrow;
        }
        // Somebody else was first. Look again, after a short moment.
        await Future<void>.delayed(
            Duration(milliseconds: 20 + Random().nextInt(80 * attempt)));
      }
    }

    return run().timeout(timeout,
        onTimeout: () => throw FirebaseException(
            plugin: 'cloud_firestore', code: 'deadline-exceeded'));
  }

  DocumentSnapshotPlatform _snapshot(Doc doc, {bool isFromCache = false}) =>
      DocumentSnapshotPlatform(
        this,
        doc.path,
        doc.data == null ? null : mapForApp(doc.data!),
        InternalSnapshotMetadata(
            hasPendingWrites: doc.waiting.isNotEmpty, isFromCache: isFromCache),
      );

  QuerySnapshotPlatform _results(View now, [View? before]) {
    DocumentSnapshotPlatform snapshot(Doc d) =>
        _snapshot(d, isFromCache: now.isFromCache);
    final old = {
      for (final (i, d) in (before?.docs ?? const <Doc>[]).indexed)
        d.path: (i, d),
    };
    final stay = {for (final d in now.docs) d.path};
    final docs = now.docs.map(snapshot).toList();
    return QuerySnapshotPlatform(
      docs,
      [
        for (final (i, d) in old.values)
          if (!stay.contains(d.path))
            DocumentChangePlatform(
                DocumentChangeType.removed, i, -1, snapshot(d)),
        for (final (i, d) in now.docs.indexed)
          if (old[d.path] case (final was, final Doc other)?)
            if (d.isLike(other))
              ...[]
            else
              DocumentChangePlatform(
                  DocumentChangeType.modified, was, i, docs[i])
          else
            DocumentChangePlatform(DocumentChangeType.added, -1, i, docs[i]),
      ],
      SnapshotMetadataPlatform(now.isWaiting, now.isFromCache),
    );
  }
}

/// Leaves out what looks the same as before. Unless [withMetadata], that
/// includes news about the connection.
Stream<(View, View?)> _news(Stream<View> views, {required bool withMetadata}) {
  View? last;
  bool isNews(View v) {
    final old = last;
    if (old == null || old.docs.length != v.docs.length) return true;
    for (final (i, d) in v.docs.indexed) {
      if (d.path != old.docs[i].path || !d.isLike(old.docs[i])) return true;
    }
    return withMetadata && old.isFromCache != v.isFromCache;
  }

  return views.where(isNews).map((v) {
    final both = (v, last);
    last = v;
    return both;
  });
}

class _DocRef extends DocumentReferencePlatform {
  _DocRef(this._firestore, String path) : super(_firestore, path);

  final OracleFirestore _firestore;
  Database get _db => _firestore.database;

  @override
  Future<DocumentSnapshotPlatform> get(
          [GetOptions options = const GetOptions()]) async =>
      _firestore._snapshot(
          await _db.get(path, onlyServer: options.source == Source.server));

  @override
  Stream<DocumentSnapshotPlatform> snapshots(
          {bool includeMetadataChanges = false,
          required ListenSource listenSource}) =>
      _news(_db.watchDoc(path), withMetadata: includeMetadataChanges).map((v) =>
          _firestore._snapshot(v.$1.docs.single,
              isFromCache: v.$1.isFromCache));

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) =>
      _db.write([Write.set(path, data, options)]);

  @override
  Future<void> update(Map<FieldPath, dynamic> data) =>
      _db.write([Write.update(path, data)]);

  @override
  Future<void> delete() => _db.write([Write.delete(path)]);
}

mixin _Searching on QueryPlatform {
  OracleFirestore get _oracle;
  String get _collection;
  Search get _search => Search(_collection, parameters);

  _Query _with(Map<String, dynamic> more) =>
      _Query(_oracle, _collection, {...parameters, ...more});

  @override
  bool get isCollectionGroupQuery => false;

  @override
  Future<QuerySnapshotPlatform> get(
          [GetOptions options = const GetOptions()]) async =>
      _oracle._results(View(
          await _oracle.database
              .find(_search, onlyServer: options.source == Source.server),
          isFromCache: false));

  @override
  Stream<QuerySnapshotPlatform> snapshots(
          {bool includeMetadataChanges = false,
          required ListenSource listenSource}) =>
      _news(_oracle.database.watch(_search),
              withMetadata: includeMetadataChanges)
          .map((v) => _oracle._results(v.$1, v.$2));

  @override
  QueryPlatform where(List<List<dynamic>> conditions) =>
      _with({'where': conditions});

  @override
  QueryPlatform orderBy(Iterable<List<dynamic>> orders) =>
      _with({'orderBy': orders.toList()});

  @override
  QueryPlatform limit(int limit) => _with({'limit': limit});

  @override
  QueryPlatform startAt(Iterable<dynamic> fields) =>
      _with({'startAt': fields.toList(), 'startAfter': null});

  @override
  QueryPlatform startAfter(Iterable<dynamic> fields) =>
      _with({'startAfter': fields.toList(), 'startAt': null});

  @override
  QueryPlatform startAtDocument(
          Iterable<dynamic> orders, Iterable<dynamic> values) =>
      _with({
        'orderBy': List<List<dynamic>>.from(orders),
        'startAt': values.toList(),
        'startAfter': null,
      });

  @override
  QueryPlatform startAfterDocument(
          List<dynamic> orders, List<dynamic> values) =>
      _with({
        'orderBy': List<List<dynamic>>.from(orders),
        'startAfter': values,
        'startAt': null,
      });

  @override
  AggregateQueryPlatform count() => _Count(this);
}

class _Query extends QueryPlatform with _Searching {
  _Query(this._oracle, this._collection, Map<String, dynamic> parameters)
      : super(_oracle, parameters);

  @override
  final OracleFirestore _oracle;
  @override
  final String _collection;
}

class _Collection extends CollectionReferencePlatform with _Searching {
  _Collection(this._oracle, String path) : super(_oracle, path);

  @override
  final OracleFirestore _oracle;
  @override
  String get _collection => path;

  @override
  Map<String, dynamic> get parameters => const {
        'where': <List<dynamic>>[],
        'orderBy': <List<dynamic>>[],
      };

  @override
  DocumentReferencePlatform doc([String? path]) =>
      _DocRef(_oracle, '${this.path}/${path ?? _newId()}');

  static final _random = Random.secure();

  static String _newId() {
    const letters =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    return [
      for (var i = 0; i < 20; i++) letters[_random.nextInt(letters.length)],
    ].join();
  }
}

class _Count extends AggregateQueryPlatform {
  _Count(_Searching super.query);

  @override
  Future<AggregateQuerySnapshotPlatform> get(
      {required AggregateSource source}) async {
    final search = (query as _Searching)._search;
    return AggregateQuerySnapshotPlatform(
        count: await (query as _Searching)._oracle.database.count(search),
        sum: const [],
        average: const []);
  }
}

class _Batch extends WriteBatchPlatform {
  _Batch(this._db);

  final Database _db;
  final _writes = <Write>[];

  @override
  Future<void> commit() => _db.write(_writes);

  @override
  void delete(String documentPath) => _writes.add(Write.delete(documentPath));

  @override
  void set(String documentPath, Map<String, dynamic> data,
          [SetOptions? options]) =>
      _writes.add(Write.set(documentPath, data, options));

  @override
  void update(String documentPath, Map<FieldPath, dynamic> data) =>
      _writes.add(Write.update(documentPath, data));
}

class _Transaction extends TransactionPlatform {
  _Transaction(this._firestore);

  final OracleFirestore _firestore;
  final reads = <String, int>{};
  final writes = <Write>[];

  @override
  Future<DocumentSnapshotPlatform> get(String documentPath) async {
    final doc = await _firestore.database.get(documentPath, onlyServer: true);
    reads[documentPath] = doc.version;
    return _firestore._snapshot(doc);
  }

  @override
  TransactionPlatform delete(String documentPath) {
    writes.add(Write.delete(documentPath));
    return this;
  }

  @override
  TransactionPlatform set(String documentPath, Map<String, dynamic> data,
      [SetOptions? options]) {
    writes.add(Write.set(documentPath, data, options));
    return this;
  }

  @override
  TransactionPlatform update(
      String documentPath, Map<FieldPath, dynamic> data) {
    writes.add(Write.update(documentPath, data));
    return this;
  }
}
