import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers on this device which stories you have opened, so the coloured
/// ring goes grey.
class SeenStories extends ChangeNotifier {
  SeenStories._();

  static final SeenStories instance = SeenStories._();
  static const _key = 'seen_stories';

  final List<String> _ids = [];

  Future<void> load() async {
    try {
      final saved = await SharedPreferences.getInstance();
      _ids
        ..clear()
        ..addAll(saved.getStringList(_key) ?? const []);
      notifyListeners();
    } catch (_) {}
  }

  bool contains(String id) => _ids.contains(id);

  Future<void> add(String id) async {
    if (_ids.contains(id)) return;
    _ids.add(id);
    // They last a day, so old ones are not needed.
    if (_ids.length > 300) _ids.removeRange(0, _ids.length - 300);
    notifyListeners();
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setStringList(_key, _ids);
    } catch (_) {}
  }
}
