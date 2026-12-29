import 'dart:convert';

import 'package:http/http.dart' as http;

import '../call_config.dart' as config;
import '../push_config.dart';

typedef IceServers = List<Map<String, dynamic>>;

/// Gets the login for Ping's own call relay from the server. If there is none,
/// calls use what is in call_config.dart.
class Relay {
  Relay({http.Client? client, this.server = pushServer})
      : _client = client ?? http.Client();

  static final instance = Relay();

  final String server;
  final http.Client _client;
  Future<String?> Function()? _token;
  Future<IceServers?>? _asking;
  IceServers? _own;
  DateTime _until = DateTime(0);

  /// True if calls go through Ping's own relay.
  bool get isOwn => config.hasOwnRelay || _isFresh;

  bool get _isFresh => _own != null && DateTime.now().isBefore(_until);

  /// Call when somebody signs in.
  void start(Future<String?> Function() token) {
    _token = token;
    _asking = null;
    _own = null;
  }

  /// The servers for a call. Never fails and never waits long.
  Future<IceServers> servers() async {
    if (config.hasOwnRelay) return config.iceServers;
    if (_isFresh) return _own!;
    final asking = _asking ??= _ask();
    final found = await asking;
    // Failed, so the next call asks again.
    if (found == null && identical(asking, _asking)) _asking = null;
    return found ?? config.iceServers;
  }

  Future<IceServers?> _ask() async {
    final token = _token;
    if (server.isEmpty || token == null) return null;
    try {
      final answer = await _load(token).timeout(const Duration(seconds: 5));
      if (answer.statusCode != 200) return null;
      final data = jsonDecode(answer.body) as Map<String, dynamic>;
      final servers = [
        for (final s in (data['iceServers'] as List).cast<Map>())
          <String, dynamic>{
            'urls': [for (final url in s['urls'] as List) '$url'],
            if (s['username'] != null) 'username': '${s['username']}',
            if (s['credential'] != null) 'credential': '${s['credential']}',
          }
      ];
      if (!servers.any((s) => s['credential'] != null)) return null;
      if (token != _token) return servers; // Somebody else signed in.
      _until = DateTime.fromMillisecondsSinceEpoch(data['until'] as int);
      _asking = null;
      return _own = servers;
    } catch (_) {
      return null;
    }
  }

  Future<http.Response> _load(Future<String?> Function() token) async =>
      _client.post(Uri.parse('$server/relay'), headers: {
        'authorization': 'Bearer ${await token()}',
        'content-type': 'application/json',
      });
}
