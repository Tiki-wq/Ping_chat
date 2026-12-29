import 'dart:async';

import 'package:flutter/foundation.dart';

import 'push_state.dart';

/// The installed apps can't get notifications yet: that needs the paid
/// developer accounts.
class Push extends ChangeNotifier {
  Push._();

  static final Push instance = Push._();

  PushState get state => PushState.unavailable;

  /// Set until the chat list has opened it.
  final ValueNotifier<PushTap?> tapped = ValueNotifier(null);

  Future<void> start(Future<String?> Function() token, String userId) async {}

  Future<void> stop() async {}

  Future<PushState> turnOn() async => state;

  Future<void> turnOff() async {}

  Future<void> remember(
      {required Map<String, String> names,
      required Set<String> hidden}) async {}
}
