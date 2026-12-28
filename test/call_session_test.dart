import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/models.dart';
import 'package:ping_chat/services/call_service.dart';
import 'package:ping_chat/services/call_session.dart';

class _Calls extends CallService {
  _Calls() : super(const AppUser(id: 'me', name: 'Me', username: 'me'));

  final changes = StreamController<Call?>();
  final finished = <String>[];

  @override
  Stream<Call?> watch(String callId) => changes.stream;

  @override
  Future<void> finish(String callId, String status) async =>
      finished.add(status);
}

Call _call(String status) => Call(
    id: 'c',
    callerId: 'amina',
    callerName: 'Amina',
    video: false,
    status: status);

void main() {
  testWidgets('answering on another device stops the ringing here',
      (tester) async {
    final calls = _Calls();
    final session = CallSession.incoming(calls: calls, call: _call('ringing'))
      ..watchIncoming();
    calls.changes.add(_call('accepted'));
    await tester.pump();
    expect(session.isOver, isTrue);
    // The call itself goes on, on the other device.
    expect(calls.finished, isEmpty);
  });

  testWidgets('an incoming call does not ring for ever', (tester) async {
    final calls = _Calls();
    final session = CallSession.incoming(calls: calls, call: _call('ringing'))
      ..watchIncoming();
    await tester.pump(const Duration(seconds: 45));
    expect(session.isOver, isFalse);
    await tester.pump(const Duration(seconds: 6));
    expect(session.isOver, isTrue);
    expect(calls.finished, ['missed']);
  });
}
