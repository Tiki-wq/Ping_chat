import 'package:flutter/foundation.dart';
import 'package:no_screenshot/no_screenshot.dart';
import 'package:ping_shots/ping_shots.dart';

/// Notices screenshots on iPhones, and blocks them on phones.
class ScreenWatch {
  ScreenWatch._();

  static final ScreenWatch instance = ScreenWatch._();

  static bool get _isPhone =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  Stream<void>? _shots;

  /// One event for each screenshot. Only iPhones report them so far.
  Stream<void> get shots => defaultTargetPlatform == TargetPlatform.iOS
      ? _shots ??= screenshots()
      : const Stream.empty();

  /// While this is on, screenshots of Ping come out blank or are refused.
  Future<void> protect(bool on) async {
    if (!_isPhone) return;
    try {
      if (on) {
        await NoScreenshot.instance.screenshotOff();
      } else {
        await NoScreenshot.instance.screenshotOn();
      }
    } catch (_) {}
  }
}
