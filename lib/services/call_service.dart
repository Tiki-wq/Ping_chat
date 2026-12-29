import 'package:cloud_firestore/cloud_firestore.dart';

import '../models.dart';
import 'live_streams.dart';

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
  CallService(this.me, [LiveStreams? live, this.onPlaced])
      : _live = live ?? LiveStreams();

  /// Tells the phone of the other person that it should ring.
  final void Function(String callId)? onPlaced;

  final LiveStreams _live;

  /// Calls that already rang, so one can't ring twice after reconnecting.
  final Set<String> _rang = {};

  /// Kept up to date, because a call is refused if the name is an old one.
  AppUser me;
  late final _calls = FirebaseFirestore.instance.collection('calls');

  /// True while a call screen is open, so a second call can't interrupt.
  bool busy = false;

  Call? _callFrom(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    if (d == null) return null;
    Map<String, dynamic>? map(Object? value) =>
        value is Map<String, dynamic> ? value : null;
    String? text(Object? value) => value is String ? value : null;
    return Call(
      id: doc.id,
      callerId: text(d['callerId']) ?? '',
      callerName: text(d['callerName']) ?? 'Someone',
      video: d['video'] == true,
      status: text(d['status']) ?? 'ended',
      offer: map(d['offer']),
      answer: map(d['answer']),
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  /// New calls to me.
  Stream<Call> incoming() =>
      _live.follow(_incoming).where((call) => _rang.add(call.id));

  Stream<Call> _incoming() async* {
    var first = true;
    final calls = _calls
        .where('calleeId', isEqualTo: me.id)
        .where('status', isEqualTo: 'ringing')
        .snapshots(includeMetadataChanges: true);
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
      // What this device had saved comes first, then the server's answer.
      if (!snapshot.metadata.isFromCache) first = false;
    }
  }

  Stream<Call?> watch(String callId) =>
      _calls.doc(callId).snapshots().map(_callFrom);

  Future<String> create({
    required String conversationId,
    required String calleeId,
    required bool video,
    required Map<String, dynamic> offer,
  }) async {
    final ref = _calls.doc();
    // A plain write would wait for a connection and ring much later.
    await FirebaseFirestore.instance.runTransaction((t) async => t.set(ref, {
          'callerId': me.id,
          'callerName': me.name,
          'calleeId': calleeId,
          'conversationId': conversationId,
          'video': video,
          'status': 'ringing',
          'offer': offer,
          'createdAt': FieldValue.serverTimestamp(),
        }));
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
