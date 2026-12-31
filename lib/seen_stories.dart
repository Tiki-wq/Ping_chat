import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which stories you have watched, so the coloured ring goes grey. This device
/// knows it at once, and the server knows it for all your devices.
class SeenStories extends ChangeNotifier {
  SeenStories._();

  static final SeenStories instance = SeenStories._();

  /// Watched before Ping kept a list for each account.
  static const _oldKey = 'seen_stories';

  final Set<String> _ids = {};
  String _userId = '';

  String get _key => '${_oldKey}_$_userId';

  /// Call when somebody signs in, and again to hear from the other devices.
  Future<void> load(
      String userId, Future<List<String>> Function() fromServer) async {
    if (userId != _userId) {
      _userId = userId;
      _ids.clear();
    }
    try {
      final saved = await SharedPreferences.getInstance();
      _addAll(userId, [
        ...?saved.getStringList(_key),
        ...?saved.getStringList(_oldKey),
      ]);
    } catch (_) {}
    try {
      _addAll(userId, await fromServer());
      await _save();
    } catch (_) {} // This device still knows its own.
  }

  void _addAll(String userId, Iterable<String> ids) {
    // Somebody else may have signed in while this was loading.
    if (userId != _userId || _ids.containsAll(ids)) return;
    _ids.addAll(ids);
    notifyListeners();
  }

  bool contains(String id) => _ids.contains(id);

  Future<void> add(String id) async {
    if (!_ids.add(id)) return;
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    try {
      final saved = await SharedPreferences.getInstance();
      // They last a day, so old ones are not needed.
      await saved.setStringList(
          _key, _ids.skip(_ids.length > 300 ? _ids.length - 300 : 0).toList());
    } catch (_) {}
  }
}
