import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'services/chat_service.dart';

/// A message to send later.
class Scheduled {
  const Scheduled({
    required this.id,
    required this.chatId,
    required this.text,
    required this.at,
  });

  final String id;
  final String chatId;
  final String text;
  final DateTime at;
}

/// Messages waiting for their time. They are kept on this device and Ping has
/// to be open to send them; one whose time passed goes out when Ping opens.
class ScheduledMessages extends ChangeNotifier {
  ScheduledMessages._();

  static final ScheduledMessages instance = ScheduledMessages._();
  static const _prefix = 'scheduled_';

  String _userId = '';
  List<Scheduled> _all = [];
  Timer? _clock;
  bool _sending = false;

  List<Scheduled> of(String chatId) =>
      _all.where((m) => m.chatId == chatId).toList()
        ..sort((a, b) => a.at.compareTo(b.at));

  /// Loads what this person planned and starts sending it.
  Future<void> start(ChatService service) async {
    final me = service.me;
    if (me == null) return;
    _userId = me.id;
    _all = [];
    try {
      final text =
          (await SharedPreferences.getInstance()).getString('$_prefix$_userId');
      if (_userId != me.id) return;
      _all = [
        for (final m in jsonDecode(text ?? '[]') as List)
          Scheduled(
            id: (m as Map)['id'] as String,
            chatId: m['chat'] as String,
            text: m['text'] as String,
            at: DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
          ),
      ];
    } catch (_) {}
    notifyListeners();
    _clock?.cancel();
    _clock =
        Timer.periodic(const Duration(seconds: 10), (_) => sendDue(service));
    await sendDue(service);
  }

  void stop() {
    _clock?.cancel();
    _clock = null;
    _userId = '';
    _all = [];
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setString(
          '$_prefix$_userId',
          jsonEncode([
            for (final m in _all)
              {
                'id': m.id,
                'chat': m.chatId,
                'text': m.text,
                'at': m.at.millisecondsSinceEpoch,
              },
          ]));
    } catch (_) {}
  }

  Future<void> add(String chatId, String text, DateTime at) {
    _all.add(Scheduled(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        chatId: chatId,
        text: text,
        at: at));
    return _save();
  }

  Future<void> remove(String id) {
    _all.removeWhere((m) => m.id == id);
    return _save();
  }

  /// Sends everything whose time has come.
  Future<void> sendDue(ChatService service) async {
    if (_sending || service.me?.id != _userId || service.offline.value) return;
    final now = DateTime.now();
    final due = _all.where((m) => !m.at.isAfter(now)).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    if (due.isEmpty) return;
    _sending = true;
    try {
      for (final m in due) {
        final Conversation? chat;
        try {
          chat = await service
              .conversation(m.chatId)
              .first
              .timeout(const Duration(seconds: 8));
        } on TimeoutException {
          break; // No connection. Tries again soon.
        }
        // Taken off first, so it can never be sent twice.
        await remove(m.id);
        if (chat == null) continue; // Left that group.
        await service
            .sendMessage(chat, Draft(text: m.text))
            .timeout(const Duration(seconds: 8), onTimeout: () {});
      }
    } catch (_) {
      // Refused, such as after being blocked.
    } finally {
      _sending = false;
    }
  }
}
