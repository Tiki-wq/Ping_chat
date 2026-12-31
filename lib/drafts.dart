import 'dart:async';

import 'package:flutter/foundation.dart';

/// Messages you started but did not send, until Ping is closed.
class Drafts extends ChangeNotifier {
  Drafts._();

  static final Drafts instance = Drafts._();

  final Map<String, String> _texts = {};

  bool get isEmpty => _texts.isEmpty;

  String of(String conversationId) => _texts[conversationId] ?? '';

  void save(String conversationId, String text) {
    if (of(conversationId) == text) return;
    text.trim().isEmpty
        ? _texts.remove(conversationId)
        : _texts[conversationId] = text;
    // Chats save their draft while they close, when nothing may be redrawn.
    scheduleMicrotask(notifyListeners);
  }

  /// When somebody signs out.
  void clear() {
    _texts.clear();
    scheduleMicrotask(notifyListeners);
  }
}
