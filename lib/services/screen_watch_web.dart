/// Browsers don't tell websites about screenshots and can't block them.
class ScreenWatch {
  ScreenWatch._();

  static final ScreenWatch instance = ScreenWatch._();

  Stream<void> get shots => const Stream.empty();

  Future<void> protect(bool on) async {}
}
