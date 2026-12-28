import 'package:cloud_firestore/cloud_firestore.dart';

import '../models.dart';

/// Someone who is in a group call.
class Caller {
  const Caller({
    required this.id,
    required this.joinId,
    this.muted = false,
    this.cameraOff = false,
  });

  final String id;

  /// New every time somebody joins, so an old connection is never mixed up
  /// with a new one.
  final String joinId;
  final bool muted;
  final bool cameraOff;
}

/// A connection message from one person in the call to another.
class Signal {
  const Signal({
    required this.from,
    required this.fromJoin,
    required this.kind,
    required this.data,
  });

  final String from;
  final String fromJoin;

  /// offer, answer or routes.
  final String kind;
  final Map<String, dynamic> data;
}

/// How the people in one group call find each other.
abstract class GroupCallRoom {
  /// Shows the call to the whole group.
  Future<void> open({required bool video});
  Future<void> join(String joinId, {bool muted, bool cameraOff});

  /// Leaves, and closes the call for the group if nobody is left.
  Future<void> leave();
  Future<void> keepAlive();
  Stream<List<Caller>> callers();
  Stream<Signal> signals(String myJoinId);
  Future<void> send(String to, String toJoin, Signal signal);
}

class GroupCallService {
  const GroupCallService(this.me);

  final AppUser me;

  String newId() =>
      FirebaseFirestore.instance.collection('conversations').doc().id;

  GroupCallRoom room(String conversationId, String callId) =>
      _FirestoreRoom(me.id, callId, conversationId);
}

class _FirestoreRoom implements GroupCallRoom {
  _FirestoreRoom(this.myId, this.callId, String conversationId)
      : _chat = FirebaseFirestore.instance
            .collection('conversations')
            .doc(conversationId);

  final String myId;
  final String callId;
  final DocumentReference<Map<String, dynamic>> _chat;

  late final _callers = _chat.collection('callers');
  late final _signals = _chat.collection('signals');

  @override
  Future<void> open({required bool video}) => _chat.update({
        'groupCall': {
          'id': callId,
          'by': myId,
          'video': video,
          'startedAt': FieldValue.serverTimestamp(),
          'aliveAt': FieldValue.serverTimestamp(),
        },
      });

  @override
  Future<void> join(String joinId,
          {bool muted = false, bool cameraOff = false}) =>
      _callers.doc(myId).set({
        'callId': callId,
        'joinId': joinId,
        'muted': muted,
        'cameraOff': cameraOff,
      });

  @override
  Future<void> leave() async {
    await _callers.doc(myId).delete();
    final left =
        await _callers.where('callId', isEqualTo: callId).limit(1).get();
    if (left.docs.isEmpty) {
      await _ifCurrent({'groupCall': FieldValue.delete()});
    }
  }

  @override
  Future<void> keepAlive() =>
      _ifCurrent({'groupCall.aliveAt': FieldValue.serverTimestamp()});

  /// Changes the chat only while it still shows this call. It may be over, or
  /// somebody may have started a newer one.
  Future<void> _ifCurrent(Map<String, Object> change) =>
      FirebaseFirestore.instance.runTransaction((t) async {
        final call = (await t.get(_chat)).data()?['groupCall'];
        if (call is Map && call['id'] == callId) t.update(_chat, change);
      });

  @override
  Stream<List<Caller>> callers() =>
      _callers.where('callId', isEqualTo: callId).snapshots().map((s) => [
            for (final doc in s.docs)
              Caller(
                id: doc.id,
                joinId: doc.data()['joinId'] as String? ?? '',
                muted: doc.data()['muted'] as bool? ?? false,
                cameraOff: doc.data()['cameraOff'] as bool? ?? false,
              ),
          ]);

  @override
  Stream<Signal> signals(String myJoinId) async* {
    final waiting = _signals.where('to', isEqualTo: myId).snapshots();
    await for (final snapshot in waiting) {
      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final d = change.doc.data()!;
        // Read once, then removed: these include IP addresses.
        change.doc.reference.delete().ignore();
        if (d['toJoin'] != myJoinId) continue;
        yield Signal(
          from: d['from'] as String,
          fromJoin: d['fromJoin'] as String,
          kind: d['kind'] as String,
          data: Map<String, dynamic>.from(d['data'] as Map),
        );
      }
    }
  }

  @override
  Future<void> send(String to, String toJoin, Signal signal) => _signals.add({
        'to': to,
        'toJoin': toJoin,
        'from': myId,
        'fromJoin': signal.fromJoin,
        'kind': signal.kind,
        'data': signal.data,
      });
}
