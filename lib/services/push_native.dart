import 'dart:async';

import 'package:flutter/foundation.dart';

import 'push_state.dart';

/// The installed apps can't get notifications yet: that needs the paid
/// developer accounts.
class Push extends ChangeNotifier {
  Push._();

  static final Push instance = Push._();

  PushState get state => PushState.unavailable;

  Stream<String> get opened => const Stream.empty();

  String? takeOpened() => null;

  void start(Future<String?> Function() token) {}

  Future<void> stop() async {}

  Future<PushState> turnOn() async => state;

  Future<void> turnOff() async {}

  Future<void> remember(
      {required Map<String, String> names,
      required Set<String> hidden}) async {}
}
