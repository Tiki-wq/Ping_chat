import 'package:flutter/foundation.dart';

/// Names you gave to people, by user id. Only you see them.
class Nicknames extends ValueNotifier<Map<String, String>> {
  Nicknames._() : super(const {});

  static final Nicknames instance = Nicknames._();
}

/// The first name of somebody, or the whole name that you gave them.
String shortName(String userId, String name) =>
    Nicknames.instance.value[userId] ?? name.split(' ').first;
