import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hidden_chats.dart';
import 'services/chat_service.dart';

/// Chats that are hidden or locked behind a PIN. The list and the PIN are saved
/// in your account, so they are the same on all your devices. What is open
/// right now, and wrong tries, belong to this device.
class ChatLocks extends ChangeNotifier {
  ChatLocks._();

  static final ChatLocks instance = ChatLocks._();
  static const pinLength = 4;
  static const _tries = 5;
  static const _wait = Duration(seconds: 30);

  ChatService? _service;
  String _userId = '';

  bool _hiddenOpen = false;
  final Set<String> _open = {};
  int _wrong = 0;
  DateTime? _waitUntil;

  HiddenChats get _saved =>
      _service?.hidden.value ?? const HiddenChats(isLoaded: false);

  String get _key => 'pin_tries_$_userId';

  /// False until the saved list is here. Nothing may be shown before that.
  bool get isReady => _saved.isLoaded;

  bool get hasPin => _saved.hasPin;
  bool isHidden(String chatId) => _saved.ids.contains(chatId);
  bool isLocked(String chatId) => _saved.locked.contains(chatId);

  /// Chats whose names and words may not show in lists and alerts.
  Set<String> get private => {..._saved.ids, ..._saved.locked};
  bool isPrivate(String chatId) => isLocked(chatId) || isHidden(chatId);

  /// True once the PIN was typed for the hidden chats.
  bool get hiddenIsOpen => _hiddenOpen;

  /// True if this chat may not be shown yet.
  bool needsPin(String chatId) =>
      hasPin &&
      !_open.contains(chatId) &&
      (isLocked(chatId) || (isHidden(chatId) && !_hiddenOpen));

  /// Call when somebody is signed in. Calling it again does no harm.
  void start(ChatService service) {
    final userId = service.me?.id ?? '';
    if (identical(_service, service) && _userId == userId) return;
    _service?.hidden.removeListener(notifyListeners);
    _service = service;
    _userId = userId;
    service.hidden.addListener(notifyListeners);
    _hiddenOpen = false;
    _open.clear();
    _wrong = 0;
    _waitUntil = null;
    _loadTries();
  }

  Future<void> _loadTries() async {
    final userId = _userId;
    try {
      final text = (await SharedPreferences.getInstance()).getString(_key);
      if (text == null || _userId != userId) return;
      final data = jsonDecode(text) as Map<String, dynamic>;
      _wrong = data['wrong'] as int? ?? 0;
      final until = data['until'] as int?;
      _waitUntil =
          until == null ? null : DateTime.fromMillisecondsSinceEpoch(until);
    } catch (_) {}
  }

  /// Kept, so that reloading Ping is no way around the wait.
  Future<void> _saveTries() async {
    try {
      await (await SharedPreferences.getInstance()).setString(
          _key,
          jsonEncode({
            'wrong': _wrong,
            'until': _waitUntil?.millisecondsSinceEpoch,
          }));
    } catch (_) {}
  }

  Future<void> setPin(String pin) async {
    await _service!.setHiddenPin(pin);
    _wrong = 0;
    _waitUntil = null;
    await _saveTries();
  }

  /// How long to wait after too many wrong tries.
  Duration get waitLeft {
    final left = _waitUntil?.difference(DateTime.now()) ?? Duration.zero;
    return left.isNegative ? Duration.zero : left;
  }

  bool check(String pin) {
    if (waitLeft > Duration.zero) return false;
    final right = _saved.matches(pin);
    if (right) {
      if (_wrong == 0) return true;
      _wrong = 0;
      _waitUntil = null;
    } else if (++_wrong >= _tries) {
      // Longer each time.
      _waitUntil = DateTime.now().add(_wait * (_wrong - _tries + 1));
    }
    _saveTries().ignore();
    return right;
  }

  void openHidden() {
    _hiddenOpen = true;
    notifyListeners();
  }

  void open(String chatId) {
    _open.add(chatId);
    notifyListeners();
  }

  /// When you leave a chat.
  void close(String chatId) => _open.remove(chatId);

  /// Asks for the PIN again from now on.
  void lock() {
    if (!_hiddenOpen && _open.isEmpty) return;
    _hiddenOpen = false;
    _open.clear();
    notifyListeners();
  }

  /// [stayOpen] is for the chat you are looking at.
  Future<void> setHidden(String chatId, bool value, {bool stayOpen = false}) {
    if (stayOpen) _open.add(chatId);
    return _service!.setChatHidden(chatId, value);
  }

  Future<void> setLocked(String chatId, bool value, {bool stayOpen = false}) {
    stayOpen ? _open.add(chatId) : _open.remove(chatId);
    return _service!.setChatLocked(chatId, value);
  }
}
