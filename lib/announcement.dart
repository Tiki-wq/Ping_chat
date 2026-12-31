import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A message from the admin of Ping to everybody.
class Announcement {
  const Announcement({required this.id, required this.words, required this.at});

  static const maxLength = 300;

  final int id;
  final String words;
  final DateTime at;
}

/// The one to show above the chats, until you close it.
class Announcements extends ChangeNotifier {
  Announcements._();

  static final Announcements instance = Announcements._();
  static const _key = 'announcement_closed';

  Announcement? _newest;
  int _closed = 0;

  Announcement? get open {
    final newest = _newest;
    return newest == null || newest.id <= _closed ? null : newest;
  }

  Future<void> load(Future<Announcement?> Function() fromServer) async {
    try {
      final saved = await SharedPreferences.getInstance();
      _closed = saved.getInt(_key) ?? 0;
    } catch (_) {}
    try {
      _newest = await fromServer();
    } catch (_) {} // No connection. It tries again when Ping opens.
    notifyListeners();
  }

  Future<void> close() async {
    final newest = _newest;
    if (newest == null) return;
    _closed = newest.id;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setInt(_key, newest.id);
    } catch (_) {}
  }
}
