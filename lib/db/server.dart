import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../updating.dart';

/// Something the server, or the way to it, did not like. The [code] is one of:
/// permission-denied, not-found, aborted, unavailable, unauthenticated,
/// invalid-credential, email-already-in-use, weak-password, invalid-email,
/// too-many-requests, not-human, throwaway-email, unknown.
class DbException implements Exception {
  const DbException(this.code, [this.message = '']);

  final String code;
  final String message;

  /// True if trying the same thing again later can help.
  bool get isPassing => code == 'unavailable' || code == 'too-many-requests';

  @override
  String toString() => 'DbException($code) $message';
}

/// Who is signed in. The [uid] stays the same for people who already had an
/// account before Ping moved here.
class Session {
  Session(this._json);

  final Map<String, dynamic> _json;

  Map<String, dynamic> get _user =>
      _json['user'] as Map<String, dynamic>? ?? const {};

  String get token => _json['access_token'] as String;
  String get refreshToken => _json['refresh_token'] as String;
  String get email => _user['email'] as String? ?? '';
  String get uid =>
      (_user['app_metadata'] as Map?)?['uid'] as String? ??
      _user['id'] as String;

  bool get isEnding =>
      DateTime.now().millisecondsSinceEpoch ~/ 1000 >
      ((_json['expires_at'] as num?)?.toInt() ?? 0) - 60;

  static Session? tryParse(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      return json['access_token'] is String && json['refresh_token'] is String
          ? Session(json)
          : null;
    } catch (_) {
      return null;
    }
  }
}

/// Talks to Supabase: signing in, and calling the functions of the database.
class Server {
  Server(this.url, this.key, {http.Client? client, this.prove})
      : _http = client ?? http.Client();

  final String url;

  /// The public key of the project. It only says which project this is.
  final String key;

  /// Proves that a person is there, for signing up and in. Works once each.
  final Future<String?> Function()? prove;

  final http.Client _http;
  static const _saved = 'ping_session';
  static const _patience = Duration(seconds: 20);

  /// Changes when somebody signs in or out, and when the sign-in is renewed.
  final ValueNotifier<Session?> session = ValueNotifier(null);

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    session.value = Session.tryParse(prefs.getString(_saved));
  }

  Future<void> _keep(Map<String, dynamic>? json) async {
    if (json != null) {
      json['expires_at'] ??= DateTime.now().millisecondsSinceEpoch ~/ 1000 +
          ((json['expires_in'] as num?)?.toInt() ?? 3600);
    }
    session.value = json == null ? null : Session(json);
    try {
      final prefs = await SharedPreferences.getInstance();
      json == null
          ? await prefs.remove(_saved)
          : await prefs.setString(_saved, jsonEncode(json));
    } catch (_) {} // You just have to sign in again next time.
  }

  Future<void> signUp(String email, String password) async {
    final json = await _auth('signup', {'email': email, 'password': password});
    if (json['access_token'] == null) {
      throw const DbException('operation-not-allowed',
          'Turn off "Confirm email" in Supabase, under Authentication.');
    }
    await _keep(json);
  }

  Future<void> signIn(String email, String password) async {
    final body = {'email': email, 'password': password};
    Map<String, dynamic> json;
    try {
      json = await _auth('token?grant_type=password', body);
    } on DbException catch (e) {
      if (e.code != 'invalid-credential') rethrow;
      // Somebody from before the move, signing in for the first time since.
      // This checks the old password, and saves it here if it is right.
      if (!await _bringPassword(body)) rethrow;
      json = await _auth('token?grant_type=password', body);
    }
    await _keep(json);
  }

  Future<bool> _bringPassword(Map<String, String> body) async {
    try {
      final answer = await _post('$url/functions/v1/old-password', body);
      return answer.statusCode == 200;
    } on DbException {
      return false;
    }
  }

  /// Throws if this is not the password of the person who is signed in.
  Future<void> checkPassword(String password) => _auth(
      'token?grant_type=password',
      {'email': session.value?.email ?? '', 'password': password});

  Future<void> sendReset(String email, String backTo) => _auth(
      'recover?redirect_to=${Uri.encodeQueryComponent(backTo)}',
      {'email': email});

  Future<void> changePassword(String password) =>
      _auth('user', {'password': password},
          method: 'PUT', token: session.value?.token);

  /// Signs in with the link from a "forgot password" email.
  Future<void> useLink(String refreshToken) async {
    final json = await _auth('token?grant_type=refresh_token', {
      'refresh_token': refreshToken,
    });
    await _keep(json);
  }

  Future<void> signOut() async {
    final token = session.value?.token;
    await _keep(null);
    if (token == null) return;
    try {
      await _auth('logout?scope=local', const {}, token: token);
    } catch (_) {} // Signed out here, which is what counts.
  }

  Future<Map<String, dynamic>> _auth(String path, Map<String, Object?> body,
      {String method = 'POST', String? token}) async {
    final asks = path == 'signup' ||
        path == 'token?grant_type=password' ||
        path.startsWith('recover');
    final proof = asks ? await prove?.call() : null;
    final answer = await _post(
        '$url/auth/v1/$path',
        {
          ...body,
          if (proof != null) 'gotrue_meta_security': {'captcha_token': proof},
        },
        method: method,
        token: token);
    Object? json;
    try {
      json = answer.body.isEmpty ? null : jsonDecode(answer.body);
    } catch (_) {}
    if (answer.statusCode < 300) {
      return json is Map<String, dynamic> ? json : {};
    }
    final map = json is Map ? json : const {};
    final code = '${map['error_code'] ?? map['error'] ?? map['code'] ?? ''}';
    final message =
        '${map['msg'] ?? map['error_description'] ?? map['message'] ?? ''}';
    // What `before_sign_up` in the database says.
    if (message.contains('getting an update')) Updating.instance.isOn = true;
    throw DbException(
        switch (code) {
          'captcha_failed' => 'not-human',
          _ when message.contains('an email address that you keep') =>
            'throwaway-email',
          'invalid_credentials' || 'invalid_grant' => 'invalid-credential',
          'user_already_exists' || 'email_exists' => 'email-already-in-use',
          'weak_password' => 'weak-password',
          'email_address_invalid' || 'validation_failed' => 'invalid-email',
          'over_request_rate_limit' ||
          'over_email_send_rate_limit' =>
            'too-many-requests',
          'refresh_token_not_found' ||
          'refresh_token_already_used' ||
          'session_not_found' ||
          'session_expired' ||
          'user_not_found' =>
            'unauthenticated',
          _ => answer.statusCode == 429
              ? 'too-many-requests'
              : answer.statusCode >= 500
                  ? 'unavailable'
                  : 'unknown',
        },
        message);
  }

  Future<http.Response> _post(String address, Object body,
      {String method = 'POST', String? token}) async {
    try {
      final request = http.Request(method, Uri.parse(address))
        ..headers.addAll({
          'apikey': key,
          'content-type': 'application/json',
          if (token != null) 'authorization': 'Bearer $token',
        })
        ..body = jsonEncode(body);
      return await http.Response.fromStream(
              await _http.send(request).timeout(_patience))
          .timeout(_patience);
    } catch (_) {
      throw const DbException('unavailable', 'No answer from the server.');
    }
  }

  Future<String?>? _renewing;

  /// A sign-in that still works, or null if nobody is signed in.
  Future<String?> token({bool renew = false}) {
    final now = session.value;
    if (now == null) return Future.value();
    if (!renew && !now.isEnding) return Future.value(now.token);
    return _renewing ??= _renew(now).whenComplete(() => _renewing = null);
  }

  Future<String?> _renew(Session old) async {
    // Another tab may have renewed it already.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final other = Session.tryParse(prefs.getString(_saved));
      if (other != null &&
          other.uid == old.uid &&
          other.token != old.token &&
          !other.isEnding) {
        session.value = other;
        return other.token;
      }
    } catch (_) {}
    try {
      final json = await _auth('token?grant_type=refresh_token',
          {'refresh_token': old.refreshToken});
      if (session.value?.uid != old.uid) return session.value?.token;
      await _keep(json);
      return session.value?.token;
    } on DbException catch (e) {
      if (e.code == 'unauthenticated' || e.code == 'invalid-credential') {
        if (session.value?.refreshToken == old.refreshToken) await _keep(null);
        return null;
      }
      rethrow;
    }
  }

  /// Calls a function of the database.
  Future<Object?> call(String function, Map<String, Object?> args) async {
    for (var again = false;; again = true) {
      final token = await this.token(renew: again);
      final answer =
          await _post('$url/rest/v1/rpc/$function', args, token: token);
      if (answer.statusCode < 300) {
        return answer.body.isEmpty
            ? null
            : jsonDecode(utf8.decode(answer.bodyBytes));
      }
      Map<Object?, Object?> json;
      try {
        json = jsonDecode(answer.body) as Map;
      } catch (_) {
        json = const {};
      }
      final code = '${json['code'] ?? ''}', text = '${json['message'] ?? ''}';
      if (code == 'PT503') Updating.instance.isOn = true;
      // The sign-in ran out.
      if (!again && token != null && code.startsWith('PGRST3')) continue;
      throw DbException(
          switch (code) {
            'PT409' => 'aborted',
            'PT404' => 'not-found',
            '42501' => 'permission-denied',
            '22023' => 'invalid-argument',
            _ when code.startsWith('PGRST3') => 'unauthenticated',
            _ when answer.statusCode == 429 => 'too-many-requests',
            _ when answer.statusCode >= 500 || answer.statusCode == 408 =>
              'unavailable',
            _ => 'unknown',
          },
          text);
    }
  }
}

/// The line on which the server says that something changed.
class LiveLine {
  LiveLine(this._server, this._onChange, this._onJoined, this._onRefused);

  final Server _server;
  final void Function(List<Object?> changes) _onChange;
  final void Function(String topic) _onJoined;
  final void Function(String topic) _onRefused;

  /// Whether the server can be heard right now.
  final ValueNotifier<bool> isOpen = ValueNotifier(false);

  final Map<String, _Topic> _topics = {};
  WebSocketChannel? _socket;
  StreamSubscription<Object?>? _sub;
  Timer? _beat, _again;
  String? _beatRef;
  int _ref = 0, _tries = 0, _life = 0;
  bool _stopped = true;

  void start() {
    if (!_stopped) return;
    _stopped = false;
    _server.session.addListener(_renewed);
    _open();
  }

  void stop() {
    _stopped = true;
    _server.session.removeListener(_renewed);
    _topics.clear();
    _close();
  }

  bool isJoined(String topic) => _topics[topic]?.joined ?? false;

  void join(String topic) {
    if (_topics.containsKey(topic)) return;
    _topics[topic] = _Topic();
    if (isOpen.value) _join(topic);
  }

  void leave(String topic) {
    final it = _topics.remove(topic);
    if (it?.ref != null) _send(topic, 'phx_leave', {}, joinRef: it!.ref);
  }

  /// Opens the line again. A phone that slept can keep a dead one for minutes.
  void reopen() {
    if (_stopped) return;
    _tries = 0;
    _close();
    _open();
  }

  /// Makes sure that somebody still answers.
  void check() {
    if (_stopped || !isOpen.value) return;
    final life = _life;
    final ref = _beatRef = _send('phoenix', 'heartbeat', {});
    Timer(const Duration(seconds: 5), () {
      if (_beatRef == ref) _broke(life);
    });
  }

  Future<void> _open() async {
    final life = ++_life;
    _again?.cancel();
    try {
      final address = '${_server.url.replaceFirst('http', 'ws')}'
          '/realtime/v1/websocket?apikey=${_server.key}&vsn=1.0.0';
      final socket = WebSocketChannel.connect(Uri.parse(address));
      _socket = socket;
      _sub = socket.stream.listen(_heard,
          onDone: () => _broke(life), onError: (Object _) => _broke(life));
      await socket.ready.timeout(const Duration(seconds: 12));
      if (life != _life) return;
      _tries = 0;
      isOpen.value = true;
      _beatRef = null;
      _beat = Timer.periodic(const Duration(seconds: 25), (_) {
        if (_beatRef != null) return _broke(life);
        _beatRef = _send('phoenix', 'heartbeat', {});
      });
      _topics.keys.toList().forEach(_join);
    } catch (_) {
      _broke(life);
    }
  }

  void _close() {
    _life++;
    _beat?.cancel();
    _again?.cancel();
    _sub?.cancel().ignore();
    _socket?.sink.close().ignore();
    _socket = null;
    for (final t in _topics.values) {
      t.reset();
    }
    isOpen.value = false;
  }

  void _broke(int life) {
    if (life != _life || _stopped) return;
    _close();
    // 1, 2, 4, 8 and then every 15 seconds, but not everybody at once.
    final seconds = min(15, 1 << min(_tries++, 4));
    _again = Timer(
        Duration(milliseconds: seconds * 1000 + Random().nextInt(700)), _open);
  }

  void _renewed() {
    final token = _server.session.value?.token;
    if (token == null) return;
    for (final e in _topics.entries) {
      if (e.value.joined) {
        _send(e.key, 'access_token', {'access_token': token},
            joinRef: e.value.ref);
      }
    }
  }

  Future<void> _join(String topic) async {
    final life = _life, it = _topics[topic];
    if (it == null) return;
    it.reset();
    String? token;
    try {
      token = await _server.token();
    } catch (_) {}
    if (life != _life || !identical(_topics[topic], it)) return;
    if (token == null) return it.retry(() => _join(topic));
    it.ref = _send(topic, 'phx_join', {
      'config': {
        'broadcast': {'ack': false, 'self': false},
        'presence': {'key': '', 'enabled': false},
        'postgres_changes': <Object>[],
        'private': true,
      },
      'access_token': token,
    });
    // No answer counts as a no.
    it.retry(() => _join(topic), after: const Duration(seconds: 12));
  }

  String _send(String topic, String event, Map<String, Object?> payload,
      {String? joinRef}) {
    final ref = '${++_ref}';
    _socket?.sink.add(jsonEncode({
      'topic': topic == 'phoenix' ? topic : 'realtime:$topic',
      'event': event,
      'payload': payload,
      'ref': ref,
      'join_ref': event == 'phx_join' ? ref : joinRef,
    }));
    return ref;
  }

  void _heard(Object? text) {
    final Map<Object?, Object?> m;
    try {
      m = jsonDecode(text as String) as Map;
    } catch (_) {
      return;
    }
    final payload = m['payload'] as Map? ?? const {};
    if (m['ref'] != null && m['ref'] == _beatRef) _beatRef = null;
    final topic = '${m['topic']}'.replaceFirst('realtime:', '');
    final it = _topics[topic];
    if (it == null) return;
    switch (m['event']) {
      case 'phx_reply' when m['ref'] == it.ref && !it.joined:
        if (payload['status'] == 'ok') {
          it.settle();
          _onJoined(topic);
        } else {
          // Not allowed, or too busy. Tried again, less and less often.
          it.retry(() => _join(topic));
          _onRefused(topic);
        }
      case 'broadcast' when payload['event'] == 'change':
        final changes = (payload['payload'] as Map?)?['c'];
        if (changes is List) _onChange(changes);
      case 'phx_error' || 'phx_close' when it.joined:
        it.retry(() => _join(topic));
    }
  }
}

class _Topic {
  String? ref;
  bool joined = false;
  Timer? _timer;
  int _tries = 0;

  void settle() {
    joined = true;
    _tries = 0;
    _timer?.cancel();
  }

  void reset() {
    joined = false;
    ref = null;
    _timer?.cancel();
  }

  void retry(void Function() join, {Duration? after}) {
    joined = false;
    _timer?.cancel();
    _timer =
        Timer(after ?? Duration(seconds: min(60, 2 << min(_tries++, 5))), join);
  }
}
