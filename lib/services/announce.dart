import 'dart:convert';

import 'package:http/http.dart' as http;

import '../push_config.dart';

/// Asks the server to notify the other people. Never holds up a message or a
/// call: without it they simply get no notification.
Future<void> announce(
    Future<String?> Function() token, Map<String, String> what) async {
  if (pushServer.isEmpty) return;
  try {
    await http
        .post(Uri.parse('$pushServer/notify'),
            headers: {
              'authorization': 'Bearer ${await token()}',
              'content-type': 'application/json',
            },
            body: jsonEncode(what))
        .timeout(const Duration(seconds: 15));
  } catch (_) {}
}
