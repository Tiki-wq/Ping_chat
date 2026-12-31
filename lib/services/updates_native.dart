import 'package:flutter/foundation.dart';

/// The app stores update the phone apps.
class Updates extends ChangeNotifier {
  Updates._();

  static final Updates instance = Updates._();

  bool get isReady => false;
  Future<void> check() async {}
  void apply() {}
}
