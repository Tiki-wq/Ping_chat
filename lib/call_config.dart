import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Phones on mobile data or strict Wi-Fi often can't reach each other
/// directly. A relay (TURN) server passes the sound and video between them.
///
/// Without a relay of your own, Ping uses the free shared one of the Open
/// Relay project, which is sometimes down. For your own, sign up at
/// https://dashboard.metered.ca, add a TURN credential, and follow "Make calls
/// reliable" in README.md. Keep the password out of Git.
const relayUsername = String.fromEnvironment('RELAY_USERNAME');
const relayPassword = String.fromEnvironment('RELAY_PASSWORD');

/// True if this copy of Ping was built with its own relay.
const hasOwnRelay = relayUsername != '' && relayPassword != '';

const _ownHost = 'standard.relay.metered.ca';

// Published by Open Relay for apps that sign in this way.
const _sharedHost = 'staticauth.openrelay.metered.ca';
const _sharedSecret = 'openrelayprojectsecret';

/// The servers that help two devices find each other.
List<Map<String, dynamic>> get iceServers =>
    iceServersFor(relayUsername, relayPassword);

/// Uses the shared relay unless both the username and password are given.
List<Map<String, dynamic>> iceServersFor(String username, String password) {
  final own = username.isNotEmpty && password.isNotEmpty;
  final host = own ? _ownHost : _sharedHost;
  final login = own
      ? (username: username, password: password)
      : sharedLogin(DateTime.now());
  return [
    {
      'urls': [
        'stun:stun.l.google.com:19302',
        'stun:stun.cloudflare.com:3478',
      ],
    },
    {
      // Several ways in, because some networks only allow one of them.
      'urls': [
        'turn:$host:80',
        'turn:$host:80?transport=tcp',
        'turns:$host:443?transport=tcp',
      ],
      'username': login.username,
      'credential': login.password,
    },
  ];
}

/// A login for the shared relay that works for one day.
({String username, String password}) sharedLogin(DateTime now) {
  final until = now.add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
  final username = '$until:ping';
  final code =
      Hmac(sha1, utf8.encode(_sharedSecret)).convert(utf8.encode(username));
  return (username: username, password: base64Encode(code.bytes));
}
