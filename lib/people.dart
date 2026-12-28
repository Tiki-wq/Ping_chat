import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models.dart';

/// Profiles that were already downloaded, so each photo is only loaded once.
class People extends ChangeNotifier {
  People._();

  static final People instance = People._();

  Future<AppUser?> Function(String userId)? _load;
  final Map<String, AppUser> _known = {};
  final Set<String> _asked = {};

  Future<Uint8List?> Function(String conversationId)? _loadGroupPhoto;
  final Map<String, Uint8List?> _groupPhotos = {};

  /// The photo of a group, once it has loaded.
  Uint8List? groupPhoto(Conversation group) {
    if (group.photoAt == null) return null;
    final key = '${group.id} ${group.photoAt}';
    if (!_groupPhotos.containsKey(key)) {
      _groupPhotos[key] = null;
      _loadGroup(group.id, key);
    }
    return _groupPhotos[key];
  }

  Future<void> _loadGroup(String id, String key) async {
    try {
      _groupPhotos[key] = await _loadGroupPhoto?.call(id);
      notifyListeners();
    } catch (_) {
      _later(() => _groupPhotos.remove(key));
    }
  }

  /// Call when somebody signs in.
  void start(Future<AppUser?> Function(String userId) load,
      Future<Uint8List?> Function(String conversationId) loadGroupPhoto) {
    _load = load;
    _loadGroupPhoto = loadGroupPhoto;
    _groupPhotos.clear();
    _known.clear();
    _asked.clear();
  }

  /// The profile if it is here. Otherwise it is fetched, and the screen is
  /// redrawn when it arrives.
  AppUser? find(String userId) {
    final user = _known[userId];
    if (user == null && _asked.add(userId)) refresh(userId);
    return user;
  }

  void put(AppUser user) {
    _asked.add(user.id);
    _known[user.id] = user;
    notifyListeners();
  }

  /// Fetches a profile again, in case it was edited.
  Future<void> refresh(String userId) async {
    try {
      final user = await _load?.call(userId);
      if (user != null) put(user);
    } catch (_) {
      // The coloured circle with initials is shown for now.
      if (!_known.containsKey(userId)) _later(() => _asked.remove(userId));
    }
  }

  /// Something failed to load, so it can be asked for again in a while.
  void _later(VoidCallback forget) => Timer(const Duration(seconds: 8), () {
        forget();
        notifyListeners();
      });
}
