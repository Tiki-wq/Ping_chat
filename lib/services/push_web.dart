import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../push_config.dart';
import 'install.dart';
import 'install_way.dart';
import 'push_state.dart';

/// Notifications for this browser. `web/ping_sw.js` shows them.
class Push extends ChangeNotifier {
  Push._() {
    if (!_canPush) return;
    web.window.navigator.serviceWorker.addEventListener(
        'message',
        ((web.MessageEvent event) {
          final data = event.data;
          if (!data.isA<JSObject>()) return;
          final chat = (data as JSObject).getProperty('openChat'.toJS);
          if (chat.isA<JSString>()) {
            final id = (chat as JSString).toDart;
            _tap(id);
          }
        }).toJS);
  }

  static final Push instance = Push._();

  static const _key = 'push_on';
  String _userId = '';

  /// Set until the chat list has opened it.
  final ValueNotifier<PushTap?> tapped = ValueNotifier(null);

  void _tap(String chat) {
    if (chat.isEmpty || _userId.isEmpty) return;
    tapped.value = PushTap(to: _userId, conversationId: chat);
  }

  Future<String?> Function()? _token;
  bool _isOn = false;

  static bool get _canPush {
    final window = web.window as JSObject;
    return window.has('PushManager') &&
        window.has('Notification') &&
        (web.window.navigator as JSObject).has('serviceWorker');
  }

  PushState get state {
    if (pushServer.isEmpty) return PushState.unavailable;
    if (Install.instance.way == InstallWay.share) return PushState.needsHome;
    if (!_canPush) return PushState.unavailable;
    if (web.Notification.permission == 'denied') return PushState.denied;
    return _isOn && web.Notification.permission == 'granted'
        ? PushState.on
        : PushState.off;
  }

  /// The chat of the notification that opened Ping.
  void _takeOpened() {
    final chat = Uri.base.queryParameters['chat'];
    if (chat == null) return;
    // Flutter keeps its own notes in the state, so that stays.
    final history = web.window.history;
    history.replaceState(history.state, '', '/');
    _tap(chat);
  }

  Future<web.ServiceWorkerRegistration> _worker() async {
    final workers = web.window.navigator.serviceWorker;
    // Its own corner of the site, away from Flutter's worker.
    // Called by name, because versions of package:web disagree about it.
    final worker = await (workers as JSObject)
        .callMethod<JSPromise<web.ServiceWorkerRegistration>>(
            'register'.toJS,
            '/ping_sw.js'.toJS,
            web.RegistrationOptions(scope: '/push/', updateViaCache: 'none'))
        .toDart;
    // A new worker needs a moment before it can subscribe.
    for (var i = 0; i < 50 && worker.active == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return worker;
  }

  Future<Map<String, dynamic>> _ask(String path, [Object? body]) async {
    final url = Uri.parse('$pushServer$path');
    final answer = body == null
        ? await http.get(url)
        : await http.post(url,
            headers: {
              'authorization': 'Bearer ${await _token?.call()}',
              'content-type': 'application/json',
            },
            body: jsonEncode(body));
    if (answer.statusCode != 200) throw Exception(answer.body);
    return jsonDecode(answer.body) as Map<String, dynamic>;
  }

  Future<void> _subscribe() async {
    final worker = await _worker();
    final key = (await _ask('/key'))['key'] as String;
    final options = web.PushSubscriptionOptionsInit(
        userVisibleOnly: true, applicationServerKey: _bytes(key).toJS as JSAny);
    web.PushSubscription subscription;
    try {
      subscription = await worker.pushManager.subscribe(options).toDart;
    } catch (_) {
      // Left over from another key.
      final old = await worker.pushManager.getSubscription().toDart;
      if (old == null) rethrow;
      await old.unsubscribe().toDart;
      subscription = await worker.pushManager.subscribe(options).toDart;
    }
    String part(String name) => base64Url
        .encode(subscription.getKey(name)!.toDart.asUint8List())
        .replaceAll('=', '');
    await _ask('/subscribe', {
      'endpoint': subscription.endpoint,
      'keys': {'p256dh': part('p256dh'), 'auth': part('auth')},
    });
  }

  static Uint8List _bytes(String text) =>
      base64Url.decode(text.padRight((text.length + 3) ~/ 4 * 4, '='));

  Future<void> _save(bool on) async {
    _isOn = on;
    notifyListeners();
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setBool(_key, on);
    } catch (_) {}
  }

  /// Call when somebody signs in. Tells the server about this device again,
  /// because browsers sometimes change the address.
  Future<void> start(Future<String?> Function() token, String userId) async {
    _token = token;
    _userId = userId;
    _takeOpened();
    if (state == PushState.unavailable || state == PushState.needsHome) return;
    try {
      final saved = await SharedPreferences.getInstance();
      _isOn = saved.getBool(_key) ?? false;
      notifyListeners();
      if (state == PushState.on) await _subscribe();
    } catch (_) {
      // Offline. The old address usually still works.
    }
  }

  /// Must run straight after a tap, or the browser refuses to ask.
  Future<PushState> turnOn() async {
    final answer = (await web.Notification.requestPermission().toDart).toDart;
    if (answer != 'granted') {
      notifyListeners();
      return state;
    }
    await _subscribe();
    await _save(true);
    return state;
  }

  Future<void> _forget() async {
    if (!_canPush) return;
    final worker = await web.window.navigator.serviceWorker
        .getRegistration('/push/')
        .toDart;
    final subscription = await worker?.pushManager.getSubscription().toDart;
    if (subscription == null) return;
    // First here, so nothing arrives even when the server can't be reached.
    await subscription.unsubscribe().toDart;
    await _ask('/unsubscribe', {'endpoint': subscription.endpoint});
  }

  Future<void> turnOff() async {
    await _save(false);
    try {
      await _forget();
    } catch (_) {}
  }

  /// Call before signing out, so the next person on this device does not get
  /// your messages.
  Future<void> stop() async {
    if (_isOn) {
      try {
        await turnOff().timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
    _token = null;
    await remember(names: const {}, hidden: const {});
  }

  /// Kept on this device for the notifications.
  Future<void> remember(
      {required Map<String, String> names, required Set<String> hidden}) async {
    if (pushServer.isEmpty || !_canPush) return;
    try {
      final cache = await web.window.caches.open('ping-push').toDart;
      await cache
          .put(
              '/push/settings'.toJS,
              web.Response(
                  jsonEncode({'names': names, 'hidden': hidden.toList()}).toJS))
          .toDart;
    } catch (_) {}
  }
}
