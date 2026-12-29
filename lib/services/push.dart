import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// A notification the user tapped.
class PushTap {
  const PushTap({
    required this.to,
    required this.conversationId,
    required this.isCall,
  });

  /// Null if this is not one of our notifications.
  static PushTap? from(Map<String, dynamic> data) {
    final to = data['to'];
    final conversationId = data['conversationId'];
    if (to is! String || conversationId is! String || conversationId.isEmpty) {
      return null;
    }
    return PushTap(
        to: to, conversationId: conversationId, isCall: data['type'] == 'call');
  }

  /// Who it was for. Someone else may have signed in on this phone since.
  final String to;
  final String conversationId;
  final bool isCall;
}

/// Notifications for when Ping is closed. The phone shows them by itself; this
/// only tells Cloud Functions (see functions/) where to send them, and which
/// one was tapped. The demo never starts it.
///
/// Each phone is saved as devices/{token}, so a phone belongs to one account
/// at a time, even if the last one could not be signed out properly.
class Push {
  Push._();

  static final Push instance = Push._();

  /// Set until the chat list has opened it.
  final ValueNotifier<PushTap?> tapped = ValueNotifier(null);

  static bool get _isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static const _patience = Duration(seconds: 5);

  String? _userId;
  String? _token;
  bool _isListening = false;

  CollectionReference<Map<String, dynamic>> get _devices =>
      FirebaseFirestore.instance.collection('devices');

  /// Asks for permission the first time. Never throws: Ping works without
  /// notifications.
  Future<void> start(String userId) async {
    if (!_isSupported || _userId == userId) return;
    _userId = userId;
    try {
      final messaging = FirebaseMessaging.instance;
      if (!_isListening) {
        _isListening = true;
        FirebaseMessaging.onMessageOpenedApp.listen(_onTap);
        // Also brings the first token, if it isn't ready below.
        messaging.onTokenRefresh.listen(_save, onError: (Object _) {});
        final opened = await messaging.getInitialMessage();
        if (opened != null) _onTap(opened);
      }
      await messaging.requestPermission();
      final token = await messaging.getToken();
      if (token != null && _userId == userId) await _save(token);
    } catch (e) {
      debugPrint('Notifications are not available: $e');
    }
  }

  void _onTap(RemoteMessage message) =>
      tapped.value = PushTap.from(message.data) ?? tapped.value;

  Future<void> _save(String token) async {
    final userId = _userId;
    if (userId == null) return;
    final old = _token;
    _token = token;
    try {
      await _devices.doc(token).set({
        'uid': userId,
        'platform': defaultTargetPlatform.name.toLowerCase(),
        'at': FieldValue.serverTimestamp(),
      });
      if (old != null && old != token) await _devices.doc(old).delete();
      // Apart, so that older rules still save the phone itself.
      if (_private.isNotEmpty) await setPrivate(_private);
    } catch (e) {
      debugPrint('Could not save this phone for notifications: $e');
    }
  }

  Set<String> _private = const {};

  /// Chats whose words must not show in notifications.
  Future<void> setPrivate(Set<String> chatIds) async {
    _private = chatIds;
    final token = _token;
    if (token == null) return;
    try {
      await _devices.doc(token).update({'private': chatIds.toList()});
    } catch (e) {
      debugPrint('Could not save the private chats: $e');
    }
  }

  /// Call while still signed in. Does not wait long without a connection.
  Future<void> stop() async {
    if (_userId == null) return;
    final token = _token;
    _userId = null;
    _token = null;
    await Future.wait([
      if (token != null) _try(() => _devices.doc(token).delete()),
      // Makes the token useless, in case it could not be removed above.
      _try(FirebaseMessaging.instance.deleteToken),
    ]);
  }

  Future<void> _try(Future<void> Function() action) async {
    try {
      await action().timeout(_patience);
    } catch (_) {}
  }
}
