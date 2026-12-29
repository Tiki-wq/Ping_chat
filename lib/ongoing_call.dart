import 'dart:async';

import 'package:flutter/material.dart';

/// The call that is open now, if any. It lives above all pages, so it can
/// shrink to a small window while you use the rest of Ping.
class OngoingCall extends ChangeNotifier {
  OngoingCall._();

  static final OngoingCall instance = OngoingCall._();

  /// The call's own pages: menus of a call open here, not in the app below.
  var navigator = GlobalKey<NavigatorState>();

  Widget? _screen;
  bool _isSmall = false;
  bool _hasPicture = false;
  bool _canShrink = false;
  VoidCallback? _hangUp;

  /// Set to a chat whose games should open below the call.
  final wantsGames = ValueNotifier<String?>(null);

  void openGames(String chatId) {
    if (shrink()) wantsGames.value = chatId;
  }

  /// Set for a call with one other person.
  String? withUser;

  Widget? get screen => _screen;
  bool get isActive => _screen != null;
  bool get isSmall => _isSmall;

  /// The small window is a video tile, not a bar.
  bool get hasPicture => _hasPicture;

  void show(Widget screen) {
    navigator = GlobalKey<NavigatorState>();
    _screen = screen;
    _isSmall = _hasPicture = _canShrink = false;
    _hangUp = null;
    withUser = null;
    notifyListeners();
  }

  /// Called by the call page when it opens.
  void attach({required VoidCallback hangUp, String? withUser}) {
    _hangUp = hangUp;
    this.withUser = withUser;
  }

  /// A call that is still ringing for you can't be put aside.
  void update({required bool canShrink, required bool hasPicture}) {
    if (canShrink == _canShrink && hasPicture == _hasPicture) return;
    _canShrink = canShrink;
    _hasPicture = hasPicture;
    // Not during a screen update.
    scheduleMicrotask(notifyListeners);
  }

  /// False if there is no call that can be put aside.
  bool shrink() {
    if (!isActive || !_canShrink) return false;
    if (_isSmall) return true;
    navigator.currentState?.popUntil((route) => route.isFirst);
    _isSmall = true;
    notifyListeners();
    return true;
  }

  void expand() {
    if (!isActive || !_isSmall) return;
    _isSmall = false;
    notifyListeners();
  }

  /// Hangs up. The page closes by itself a moment later.
  void end() => _hangUp?.call();

  void close() {
    _screen = null;
    _isSmall = false;
    _hangUp = null;
    withUser = null;
    notifyListeners();
  }

  /// The back button puts a call aside. True if it was used for that.
  bool handleBack() {
    if (!isActive || _isSmall) return false;
    final pages = navigator.currentState;
    if (pages != null && pages.canPop()) {
      pages.pop();
    } else {
      shrink();
    }
    return true;
  }
}
