import 'package:flutter/foundation.dart';

/// Your own photo behind a chat. Only you see it. Each is downloaded once.
class Wallpapers extends ChangeNotifier {
  Wallpapers._();

  static final Wallpapers instance = Wallpapers._();

  Future<Uint8List?> Function(String conversationId)? _load;
  final Map<String, Uint8List?> _photos = {};

  /// Call when somebody signs in.
  void start(Future<Uint8List?> Function(String conversationId) load) {
    _load = load;
    _photos.clear();
  }

  /// The photo if it is here. Otherwise it is fetched, and the screen is
  /// redrawn when it arrives.
  Uint8List? find(String conversationId) {
    if (!_photos.containsKey(conversationId)) {
      _photos[conversationId] = null;
      _fetch(conversationId);
    }
    return _photos[conversationId];
  }

  Future<void> _fetch(String id) async {
    final load = _load;
    try {
      final photo = await load?.call(id);
      // Somebody else may have signed in meanwhile.
      if (photo != null && load == _load) put(id, photo);
    } catch (_) {
      // The theme is shown instead.
    }
  }

  void put(String conversationId, Uint8List? photo) {
    _photos[conversationId] = photo;
    notifyListeners();
  }
}
