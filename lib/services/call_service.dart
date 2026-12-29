import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models.dart';

/// One call, as saved in Firestore while it is going on.
class Call {
  const Call({
    required this.id,
    required this.callerId,
    required this.callerName,
    required this.video,
    required this.status,
    this.offer,
    this.answer,
    this.createdAt,
  });

  final String id;
  final String callerId;
  final String callerName;
  final bool video;

  /// ringing, accepted, declined, missed or ended.
  final String status;
  final Map<String, dynamic>? offer;
  final Map<String, dynamic>? answer;
  final DateTime? createdAt;

  bool get isOver => status != 'ringing' && status != 'accepted';
}

/// Passes the messages two devices need to set up a call. The sound and video
/// never go through Firestore: they travel between the devices.
class CallService {
  CallService(this.me, {this.onPlaced});

  /// Tells the phone of the other person that it should ring.
  final void Function(String callId)? onPlaced;

  /// Kept up to date, because a call is refused if the name is an old one.
  AppUser me;
  late final _calls = FirebaseFirestore.instance.collection('calls');

  /// True while a call screen is open, so a second call can't interrupt.
  bool busy = false;

  Call? _callFrom(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    if (d == null) return null;
    return Call(
      id: doc.id,
      callerId: d['callerId'] as String? ?? '',
      callerName: d['callerName'] as String? ?? 'Someone',
      video: d['video'] as bool? ?? false,
      status: d['status'] as String? ?? 'ended',
      offer: d['offer'] as Map<String, dynamic>?,
      answer: d['answer'] as Map<String, dynamic>?,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  /// New calls to me.
  Stream<Call> incoming() async* {
    var first = true;
    final calls = _calls
        .where('calleeId', isEqualTo: me.id)
        .where('status', isEqualTo: 'ringing')
        .snapshots();
    await for (final snapshot in calls) {
      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final call = _callFrom(change.doc);
        if (call == null) continue;
        // On opening the app, skip calls left over from a caller who lost
        // connection without hanging up.
        final age = DateTime.now().difference(call.createdAt ?? DateTime.now());
        if (first && age > const Duration(minutes: 1)) continue;
        yield call;
      }
      first = false;
    }
  }

  /// Calls are found by month, which needs no extra index in Firebase.
  static String _month(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}';

  /// Calls you made and got, newest first.
  Stream<List<CallRecord>> history() => Stream.multi((out) {
        final now = DateTime.now().toUtc();
        final months = [
          _month(now),
          _month(DateTime.utc(now.year, now.month - 1)),
        ];
        final found = <bool, List<CallRecord>>{};
        StreamSubscription<void> follow({required bool mine}) => _calls
                .where(mine ? 'callerId' : 'calleeId', isEqualTo: me.id)
                .where('month', whereIn: months)
                .snapshots()
                .listen((snapshot) {
              found[mine] = [
                for (final doc in snapshot.docs)
                  _recordFrom(doc.id, doc.data(), mine: mine),
              ];
              if (found.length < 2) return;
              out.add([...found[true]!, ...found[false]!]
                ..sort((a, b) => b.at.compareTo(a.at)));
            }, onError: out.addError);
        final subs = [follow(mine: true), follow(mine: false)];
        out.onCancel = () => Future.wait([for (final s in subs) s.cancel()]);
      });

  CallRecord _recordFrom(String id, Map<String, dynamic> d,
          {required bool mine}) =>
      CallRecord(
        id: id,
        conversationId: d['conversationId'] as String? ?? '',
        isMine: mine,
        video: d['video'] as bool? ?? false,
        status: d['status'] as String? ?? 'ended',
        at: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );

  Stream<Call?> watch(String callId) =>
      _calls.doc(callId).snapshots().map(_callFrom);

  Future<String> create({
    required String conversationId,
    required String calleeId,
    required bool video,
    required Map<String, dynamic> offer,
  }) async {
    final ref = _calls.doc();
    await ref.set({
      'callerId': me.id,
      'callerName': me.name,
      'calleeId': calleeId,
      'conversationId': conversationId,
      'video': video,
      'status': 'ringing',
      'month': _month(DateTime.now().toUtc()),
      'offer': offer,
      'createdAt': FieldValue.serverTimestamp(),
    });
    onPlaced?.call(ref.id);
    return ref.id;
  }

  Future<void> accept(String callId, Map<String, dynamic> answer) =>
      _calls.doc(callId).update({'status': 'accepted', 'answer': answer});

  /// Also removes the connection details, which include IP addresses.
  Future<void> finish(String callId, String status) =>
      _calls.doc(callId).update({
        'status': status,
        'offer': FieldValue.delete(),
        'answer': FieldValue.delete(),
      });

  Future<DocumentReference<Map<String, dynamic>>> addCandidate(
          String callId, Map<String, dynamic> candidate) =>
      _calls
          .doc(callId)
          .collection('candidates')
          .add({'from': me.id, ...candidate});

  /// Connection routes sent by the other person.
  Stream<Map<String, dynamic>> candidates(String callId) => _calls
      .doc(callId)
      .collection('candidates')
      .snapshots()
      .expand((s) => s.docChanges)
      .where((c) => c.type == DocumentChangeType.added)
      .map((c) => c.doc.data()!)
      .where((d) => d['from'] != me.id);
}
