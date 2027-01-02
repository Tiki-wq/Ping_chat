import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ping_chat/db/server.dart';
import 'package:ping_chat/main.dart';
import 'package:ping_chat/ongoing_call.dart';
import 'package:ping_chat/screens/admin_screen.dart';
import 'package:ping_chat/screens/auth_screen.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/theme.dart';
import 'package:ping_chat/updating.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const title = 'Ping is getting an update';

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Updating.instance
      ..ask = null
      ..isOn = false;
  });
  tearDown(() => Updating.instance
    ..ask = null
    ..isOn = false);

  Server server(int status, Object body,
          {List<Map<String, dynamic>>? sent,
          Future<String?> Function()? prove}) =>
      Server('http://x', 'k', prove: prove, client: MockClient((request) async {
        sent?.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode(body), status);
      }));

  Future<String> codeOf(Future<Object?> work) =>
      work.then((_) => 'fine', onError: (Object e) => (e as DbException).code);

  test('the database says that Ping is closed', () async {
    final closed = server(503, {'code': 'PT503', 'message': 'updating'});
    expect(await codeOf(closed.call('db_get', {})), 'unavailable');
    expect(Updating.instance.isOn, isTrue);
  });

  test('a server with a problem is not an update', () async {
    await codeOf(server(503, {'message': 'busy'}).call('db_get', {}));
    expect(Updating.instance.isOn, isFalse);
  });

  test('signing up and in carry a proof, and a new one each time', () async {
    final sent = <Map<String, dynamic>>[];
    var n = 0;
    final it = server(200, {'access_token': 'a', 'refresh_token': 'r'},
        sent: sent, prove: () async => 'proof${++n}');
    await it.signUp('a@x.com', 'secret123');
    await it.signIn('a@x.com', 'secret123');
    await it.sendReset('a@x.com', 'http://x');
    await it.changePassword('other1234');
    expect([for (final s in sent) s['gotrue_meta_security']?['captcha_token']],
        ['proof1', 'proof2', 'proof3', null]);
  });

  test('without a key nothing is added', () async {
    final sent = <Map<String, dynamic>>[];
    await server(200, {'access_token': 'a', 'refresh_token': 'r'}, sent: sent)
        .signIn('a@x.com', 'secret123');
    expect(sent.single.keys, {'email', 'password'});
  });

  test('why an account was refused', () async {
    Future<String> join(int status, String code, String text) => codeOf(
        server(status, {'error_code': code, 'msg': text}).signUp('a', 'b'));
    expect(await join(400, 'captcha_failed', 'no'), 'not-human');
    expect(await join(429, '', 'Too many new accounts from here.'),
        'too-many-requests');
    expect(await join(400, '', 'Use an email address that you keep.'),
        'throwaway-email');
    expect(Updating.instance.isOn, isFalse);
    await join(503, '', 'Ping is getting an update.');
    expect(Updating.instance.isOn, isTrue);
  });

  Future<void> start(WidgetTester tester, DemoChatService service) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(PingStart(load: () async => service));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 3));
  }

  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  testWidgets('the page comes and goes by itself', (tester) async {
    var closed = true;
    Updating.instance.ask = () async => closed;
    await start(tester, DemoChatService());
    expect(find.text(title), findsNothing);
    Updating.instance.isOn = true;
    await tester.pump();
    expect(find.text(title), findsOneWidget);
    expect(find.text('Sign in as an admin'), findsNothing);
    await tester.pump(const Duration(seconds: 21));
    expect(find.text(title), findsOneWidget);
    closed = false;
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(find.text(title), findsNothing);
    await stop(tester);
  });

  testWidgets('no connection does not open it', (tester) async {
    Updating.instance.ask = () async => throw 'offline';
    await start(tester, DemoChatService());
    Updating.instance.isOn = true;
    await tester.pump(const Duration(seconds: 41));
    expect(find.text(title), findsOneWidget);
    await stop(tester);
  });

  testWidgets('an admin who is signed out can get in', (tester) async {
    final service = DemoChatService();
    await service.signOut();
    await start(tester, service);
    Updating.instance.isOn = true;
    await tester.pump();
    await tester.tap(find.text('Sign in as an admin'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(AuthScreen), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a call goes on', (tester) async {
    await start(tester, DemoChatService());
    OngoingCall.instance.show(const Text('a call'));
    Updating.instance.isOn = true;
    await tester.pump();
    expect(find.text(title), findsNothing);
    OngoingCall.instance.close();
    await tester.pump();
    expect(find.text(title), findsOneWidget);
    await stop(tester);
  });

  testWidgets('the switch for admins asks first', (tester) async {
    final service = DemoChatService();
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: AdminScreen(service: service)));
    await tester.pumpAndSettle();
    final row = find.text('Closed for an update');
    Future<void> tap(Finder what) async {
      await tester.ensureVisible(what);
      await tester.pumpAndSettle();
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    await tester.scrollUntilVisible(row, 200,
        scrollable: find.byType(Scrollable).first);
    await tap(row);
    expect(await service.isUpdating(), isFalse);
    await tap(find.text('Cancel'));
    expect(await service.isUpdating(), isFalse);
    await tap(row);
    await tap(find.text('Close Ping'));
    expect(await service.isUpdating(), isTrue);
    await tap(row);
    expect(await service.isUpdating(), isFalse);
    await stop(tester);
  });
}
