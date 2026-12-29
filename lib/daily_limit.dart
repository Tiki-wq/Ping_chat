import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase's free plan stops reading once Ping has used up the day's share.
/// It looks like a broken connection, so this finds out which one it is.
class DailyLimit {
  DailyLimit._();

  static final ValueNotifier<bool> isReached = ValueNotifier(false);
  static DateTime? _lastCheck;

  /// Asks the server, but not more than once a minute.
  static Future<void> check(Future<void> Function() ask) async {
    final now = DateTime.now();
    final last = _lastCheck;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    _lastCheck = now;
    try {
      await ask();
    } catch (_) {} // Noted, if that was the reason.
  }

  /// Reads something in a transaction with [read]. On the web, an error loses
  /// its reason on the way out of the transaction, so it is noted here.
  static Future<T> noting<T>(Future<T> Function() read) async {
    try {
      final value = await read();
      isReached.value = false;
      return value;
    } on FirebaseException catch (e) {
      if (e.code == 'resource-exhausted') isReached.value = true;
      rethrow;
    }
  }

  static String get message => 'Ping has used up its free limit for today. It '
      'works again after ${_clock(resetsAfter(DateTime.now()).toLocal())}.';

  static String _clock(DateTime t) =>
      '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';

  /// The next midnight in California, which is when Firebase starts again.
  static DateTime resetsAfter(DateTime now) {
    final utc = now.toUtc();
    for (var day = 0;; day++) {
      final date = DateTime.utc(utc.year, utc.month, utc.day + day);
      final at = date.add(Duration(hours: _isSummer(date) ? 7 : 8));
      if (at.isAfter(utc)) return at;
    }
  }

  /// From the day after the second Sunday of March, until the first Sunday of
  /// November. The clocks change at 2 am, so after that day's midnight.
  static bool _isSummer(DateTime date) {
    DateTime sunday(int month, int nth) {
      final first = DateTime.utc(date.year, month);
      return first.add(Duration(days: 7 - first.weekday + 7 * (nth - 1)));
    }

    return date.isAfter(sunday(3, 2)) && !date.isAfter(sunday(11, 1));
  }
}
