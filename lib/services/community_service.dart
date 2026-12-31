import 'dart:async';

import '../db/db.dart';

import '../models.dart';
import 'live_streams.dart';

enum CommunityKind {
  state('States'),
  school('Schools'),
  other('More');

  const CommunityKind(this.label);

  final String label;
}

/// A place for everyone from one state or school, open to all of Ping.
class Community {
  const Community({
    required this.id,
    required this.name,
    required this.kind,
    this.about = '',
    this.by = '',
  });

  final String id;
  final String name;
  final CommunityKind kind;
  final String about;

  /// Who made it, and may remove posts. Nobody for the states.
  final String by;

  static const _states = [
    'Abia', 'Adamawa', 'Akwa Ibom', 'Anambra', 'Bauchi', 'Bayelsa', 'Benue',
    'Borno', 'Cross River', 'Delta', 'Ebonyi', 'Edo', 'Ekiti', 'Enugu',
    'FCT Abuja', 'Gombe', 'Imo', 'Jigawa', 'Kaduna', 'Kano', 'Katsina',
    'Kebbi', 'Kogi', 'Kwara', 'Lagos', 'Nasarawa', 'Niger', 'Ogun', 'Ondo',
    'Osun', 'Oyo', 'Plateau', 'Rivers', 'Sokoto', 'Taraba', 'Yobe',
    'Zamfara', //
  ];

  /// Always there, so nobody has to make them first.
  static final states = [
    for (final name in _states)
      Community(
          id: 'state_${name.toLowerCase().replaceAll(' ', '_')}',
          name: name,
          kind: CommunityKind.state),
  ];

  static Community? stateById(String id) =>
      states.where((s) => s.id == id).firstOrNull;
}

class CommunityPost {
  const CommunityPost({
    required this.id,
    required this.by,
    required this.name,
    required this.text,
    required this.at,
  });

  final String id;
  final String by;
  final String name;
  final String text;
  final DateTime at;
}

abstract class CommunityService {
  /// The ones you joined.
  Stream<List<Community>> mine();

  /// Schools and others that people made.
  Future<List<Community>> find(CommunityKind kind);
  Future<Community> create(String name, CommunityKind kind, String about);
  Future<void> join(Community community);
  Future<void> leave(Community community);
  Future<int> size(String id);

  /// The ids of the people who joined, the newest first.
  Future<List<String>> members(String id);

  /// Newest first.
  Stream<List<CommunityPost>> posts(String id);
  Future<void> post(Community community, String text);
  Future<void> removePost(String id, CommunityPost post);

  /// When an account is deleted.
  Future<void> forgetMe();
}

class FirebaseCommunityService implements CommunityService {
  FirebaseCommunityService(this._me, this._live);

  final AppUser _me;
  final LiveStreams _live;

  static const _shown = 40;

  Db get _db => Db.instance;
  CollectionReference get _all => _db.collection('communities');
  CollectionReference get _joined =>
      _db.collection('users').doc(_me.id).collection('communities');

  static Community? _from(String id, Map<String, dynamic> d) {
    // Anyone could save a state first, so its name never comes from there.
    if (id.startsWith('state_')) return Community.stateById(id);
    final kind =
        CommunityKind.values.where((k) => k.name == d['kind']).firstOrNull;
    if (kind == null || d['name'] is! String) return null;
    return Community(
        id: id,
        name: d['name'] as String,
        kind: kind,
        about: '${d['about'] ?? ''}',
        by: '${d['by'] ?? ''}');
  }

  static Map<String, dynamic> _data(Community c) => {
        'name': c.name,
        'kind': c.kind.name,
        'about': c.about,
        'by': c.by,
        'at': FieldValue.serverTimestamp(),
      };

  @override
  Stream<List<Community>> mine() => _live.follow(() => _joined.snapshots()).map(
      (s) => s.docs.map((d) => _from(d.id, d.data())).nonNulls.toList()
        ..sort((a, b) => a.name.compareTo(b.name)));

  @override
  Future<List<Community>> find(CommunityKind kind) async {
    if (kind == CommunityKind.state) return Community.states;
    final found =
        await _all.where('kind', isEqualTo: kind.name).limit(100).get();
    return found.docs.map((d) => _from(d.id, d.data())).nonNulls.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<Community> create(
      String name, CommunityKind kind, String about) async {
    final ref = _all.doc();
    final made =
        Community(id: ref.id, name: name, kind: kind, about: about, by: _me.id);
    await ref.set(_data(made));
    await join(made);
    return made;
  }

  @override
  Future<void> join(Community c) async {
    if (c.kind == CommunityKind.state && !(await _all.doc(c.id).get()).exists) {
      try {
        await _all.doc(c.id).set(_data(c));
      } catch (_) {} // Somebody else was first.
    }
    final batch = _db.batch()
      ..set(_all.doc(c.id).collection('members').doc(_me.id),
          {'at': FieldValue.serverTimestamp()})
      ..set(_joined.doc(c.id), _data(c));
    await batch.commit();
  }

  @override
  Future<void> leave(Community c) => (_db.batch()
        ..delete(_all.doc(c.id).collection('members').doc(_me.id))
        ..delete(_joined.doc(c.id)))
      .commit();

  @override
  Future<int> size(String id) async =>
      (await _all.doc(id).collection('members').count().get()).count ?? 0;

  @override
  Future<List<String>> members(String id) async => [
        for (final d in (await _all
                .doc(id)
                .collection('members')
                .orderBy('at', descending: true)
                .limit(500)
                .get())
            .docs)
          d.id,
      ];

  CollectionReference _posts(String id) => _all.doc(id).collection('posts');

  @override
  Stream<List<CommunityPost>> posts(String id) => _live
      .follow(() =>
          _posts(id).orderBy('at', descending: true).limit(_shown).snapshots())
      .map((s) => [
            for (final d in s.docs)
              CommunityPost(
                id: d.id,
                by: '${d.data()['by'] ?? ''}',
                name: '${d.data()['name'] ?? 'Someone'}',
                text: '${d.data()['text'] ?? ''}',
                at: switch (d.data()['at']) {
                  final Timestamp at => at.toDate(),
                  _ => DateTime.now(),
                },
              ),
          ]);

  @override
  Future<void> post(Community c, String text) => _posts(c.id).add({
        'by': _me.id,
        'name': _me.name,
        'text': text,
        'at': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> removePost(String id, CommunityPost post) =>
      _posts(id).doc(post.id).delete();

  @override
  Future<void> forgetMe() async {
    for (final joined in (await _joined.get()).docs) {
      final mine = await _posts(joined.id).where('by', isEqualTo: _me.id).get();
      for (final post in mine.docs) {
        await post.reference.delete();
      }
      await _all.doc(joined.id).collection('members').doc(_me.id).delete();
      await joined.reference.delete();
    }
  }
}

class DemoCommunityService implements CommunityService {
  final _changes = StreamController<void>.broadcast();
  final Set<String> _joined = {'state_lagos'};
  final List<Community> _made = [
    const Community(
        id: 'unilag',
        name: 'University of Lagos',
        kind: CommunityKind.school,
        about: 'Akokites, past and present.'),
    const Community(
        id: 'uniben', name: 'University of Benin', kind: CommunityKind.school),
    const Community(
        id: 'tech',
        name: 'Naija tech people',
        kind: CommunityKind.other,
        about: 'Code, design and jobs.'),
  ];
  late final Map<String, List<CommunityPost>> _posts = {
    'state_lagos': [
      CommunityPost(
          id: 'p1',
          by: 'sade',
          name: 'Sade Balogun',
          text: 'Third Mainland is moving well this morning, for once 😅',
          at: DateTime.now().subtract(const Duration(minutes: 24))),
      CommunityPost(
          id: 'p2',
          by: 'emeka',
          name: 'Emeka Nwosu',
          text: 'Who knows a good tailor in Surulere?',
          at: DateTime.now().subtract(const Duration(hours: 3))),
    ],
  };
  int _next = 3;

  Stream<T> _watch<T>(T Function() read) => Stream<T>.multi((controller) {
        controller.add(read());
        final sub = _changes.stream.listen((_) => controller.add(read()));
        controller.onCancel = sub.cancel;
      });

  @override
  Stream<List<Community>> mine() => _watch(() => [
        for (final c in [...Community.states, ..._made])
          if (_joined.contains(c.id)) c,
      ]);

  @override
  Future<List<Community>> find(CommunityKind kind) async =>
      kind == CommunityKind.state
          ? Community.states
          : _made.where((c) => c.kind == kind).toList();

  @override
  Future<Community> create(
      String name, CommunityKind kind, String about) async {
    final made = Community(
        id: 'c${_next++}', name: name, kind: kind, about: about, by: 'me');
    _made.add(made);
    await join(made);
    return made;
  }

  @override
  Future<void> join(Community community) async {
    _joined.add(community.id);
    _changes.add(null);
  }

  @override
  Future<void> leave(Community community) async {
    _joined.remove(community.id);
    _changes.add(null);
  }

  @override
  Future<int> size(String id) async => (await members(id)).length;

  @override
  Future<List<String>> members(String id) async => [
        if (_joined.contains(id)) 'me',
        ...{for (final p in _posts[id] ?? const <CommunityPost>[]) p.by}
            .where((by) => by != 'me'),
      ];

  @override
  Stream<List<CommunityPost>> posts(String id) =>
      _watch(() => [...?_posts[id]]);

  @override
  Future<void> post(Community community, String text) async {
    (_posts[community.id] ??= []).insert(
        0,
        CommunityPost(
            id: 'p${_next++}',
            by: 'me',
            name: 'You',
            text: text,
            at: DateTime.now()));
    _changes.add(null);
  }

  @override
  Future<void> removePost(String id, CommunityPost post) async {
    _posts[id]?.removeWhere((p) => p.id == post.id);
    _changes.add(null);
  }

  @override
  Future<void> forgetMe() async {}
}
