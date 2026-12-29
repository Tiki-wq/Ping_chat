import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ping_chat/services/relay.dart';

void main() {
  test('uses its own relay, asks once, and falls back when refused', () async {
    var asked = 0;
    var status = 503;
    final relay = Relay(
        server: 'https://server',
        client: MockClient((request) async {
          asked++;
          expect(request.headers['authorization'], 'Bearer me');
          return http.Response(
              jsonEncode({
                'until': DateTime.now()
                    .add(const Duration(hours: 1))
                    .millisecondsSinceEpoch,
                'iceServers': [
                  {
                    'urls': ['stun:a']
                  },
                  {
                    'urls': ['turn:a'],
                    'username': 'u',
                    'credential': 'c'
                  },
                ],
              }),
              status);
        }));
    expect('${await relay.servers()}', contains('openrelay'));
    expect(asked, 0);

    relay.start(() async => 'me');
    expect('${await relay.servers()}', contains('openrelay'));
    expect(relay.isOwn, false);

    status = 200;
    final both = await Future.wait([relay.servers(), relay.servers()]);
    expect(both.first.last['credential'], 'c');
    expect(relay.isOwn, true);
    await relay.servers();
    expect(asked, 2);
  });
}
