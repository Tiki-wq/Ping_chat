import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/push.dart';

/// Chats that are hidden or locked behind a PIN. Saved on this device only, so
/// the same account on another phone shows everything until you hide it there
/// too.
class ChatLocks extends ChangeNotifier {
  ChatLocks._();

  static final ChatLocks instance = ChatLocks._();
  static const pinLength = 4;
  static const _tries = 5;
  static const _wait = Duration(seconds: 30);

  /// Slows down trying every PIN on a copy of the saved data.
  static const _rounds = 4000;

  String _userId = '';
  String? _salt;
  String? _hash;

  /// Hidden chats, and whether each was muted before it was hidden.
  Map<String, bool> _hidden = {};
  Set<String> _locked = {};

  /// False until the saved list is here. Nothing may be shown before that.
  bool isReady = false;

  bool _hiddenOpen = false;
  final Set<String> _open = {};
  int _wrong = 0;
  DateTime? _waitUntil;

  String get _key => 'locks_$_userId';

  bool get hasPin => _hash != null;
  bool isHidden(String chatId) => _hidden.containsKey(chatId);
  bool isLocked(String chatId) => _locked.contains(chatId);
  bool wasMuted(String chatId) => _hidden[chatId] ?? false;

  /// True once the PIN was typed for the hidden chats.
  bool get hiddenIsOpen => _hiddenOpen;

  /// True if this chat may not be shown yet.
  bool needsPin(String chatId) =>
      hasPin &&
      !_open.contains(chatId) &&
      (isLocked(chatId) || (isHidden(chatId) && !_hiddenOpen));

  /// True if its messages may not show in lists and alerts.
  bool isPrivate(String chatId) => isLocked(chatId) || isHidden(chatId);

  Future<void> load(String userId) async {
    if (_userId == userId && isReady) return;
    _userId = userId;
    isReady = false;
    _salt = _hash = null;
    _hidden = {};
    _locked = {};
    _wrong = 0;
    _waitUntil = null;
    lock();
    try {
      final text = (await SharedPreferences.getInstance()).getString(_key);
      if (_userId != userId) return;
      if (text != null) {
        final data = jsonDecode(text) as Map<String, dynamic>;
        _salt = data['salt'] as String?;
        _hash = data['hash'] as String?;
        _hidden = Map<String, bool>.from(data['hidden'] as Map? ?? const {});
        _locked = {...(data['locked'] as List? ?? const []).cast<String>()};
        _wrong = data['wrong'] as int? ?? 0;
        final until = data['until'] as int?;
        _waitUntil =
            until == null ? null : DateTime.fromMillisecondsSinceEpoch(until);
      }
    } catch (_) {}
    isReady = true;
    _tellPush();
    notifyListeners();
  }

  Future<void> _save() async {
    _tellPush();
    notifyListeners();
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setString(
          _key,
          jsonEncode({
            'salt': _salt,
            'hash': _hash,
            'hidden': _hidden,
            'locked': _locked.toList(),
            'wrong': _wrong,
            'until': _waitUntil?.millisecondsSinceEpoch,
          }));
    } catch (_) {}
  }

  void _tellPush() =>
      Push.instance.setPrivate({..._locked, ..._hidden.keys}).ignore();

  static String _hashOf(String pin, String salt) {
    var bytes = utf8.encode('$salt:$pin') as List<int>;
    for (var i = 0; i < _rounds; i++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return base64Encode(bytes);
  }

  Future<void> setPin(String pin) {
    final random = Random.secure();
    _salt = base64Encode([for (var i = 0; i < 16; i++) random.nextInt(256)]);
    _hash = _hashOf(pin, _salt!);
    _wrong = 0;
    _waitUntil = null;
    return _save();
  }

  /// How long to wait after too many wrong tries.
  Duration get waitLeft {
    final left = _waitUntil?.difference(DateTime.now()) ?? Duration.zero;
    return left.isNegative ? Duration.zero : left;
  }

  bool check(String pin) {
    final salt = _salt;
    if (salt == null || waitLeft > Duration.zero) return false;
    final right = _hashOf(pin, salt) == _hash;
    if (right) {
      if (_wrong == 0) return true;
      _wrong = 0;
      _waitUntil = null;
    } else if (++_wrong >= _tries) {
      // Longer each time.
      _waitUntil = DateTime.now().add(_wait * (_wrong - _tries + 1));
    }
    _save().ignore();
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

  Future<void> setHidden(String chatId, bool value,
      {bool wasMuted = false, bool stayOpen = false}) {
    if (stayOpen) _open.add(chatId);
    value ? _hidden[chatId] = wasMuted : _hidden.remove(chatId);
    return _save();
  }

  /// [stayOpen] is for the chat you are looking at.
  Future<void> setLocked(String chatId, bool value, {bool stayOpen = false}) {
    value ? _locked.add(chatId) : _locked.remove(chatId);
    stayOpen ? _open.add(chatId) : _open.remove(chatId);
    return _save();
  }
}
