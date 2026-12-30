import 'dart:convert';

import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';

/// Something the server fills in when it saves, such as its own clock.
class Fill {
  const Fill(this.kind, [this.value]);

  /// time, delete, add, union or remove.
  final String kind;
  final Object? value;
}

/// A time that the server has not set yet. It counts as the newest of all.
class PendingTime {
  const PendingTime();
}

class FillFactory extends FieldValueFactoryPlatform {
  @override
  Fill arrayUnion(List<dynamic> elements) => Fill('union', elements);
  @override
  Fill arrayRemove(List<dynamic> elements) => Fill('remove', elements);
  @override
  Fill delete() => const Fill('delete');
  @override
  Fill serverTimestamp() => const Fill('time');
  @override
  Fill increment(num value) => Fill('add', value);
}

/// To the JSON that server/values.js explains.
Object? toJson(Object? value) => switch (value) {
      null || String() || bool() || num() => value,
      Timestamp() => {'\$t': value.microsecondsSinceEpoch},
      DateTime() => {'\$t': value.microsecondsSinceEpoch},
      Blob() => {'\$b': base64Encode(value.bytes)},
      Fill(value: null) => {
          '\$f': [value.kind],
        },
      Fill() => {
          '\$f': [value.kind, toJson(value.value)],
        },
      FieldValuePlatform() => toJson(FieldValuePlatform.getDelegate(value)),
      List() => [for (final v in value) toJson(v)],
      Map() => _mapToJson(value),
      _ => throw ArgumentError.value(value, 'value', 'can not be saved'),
    };

Map<String, Object?> _mapToJson(Map<Object?, Object?> map) {
  final json = {for (final e in map.entries) '${e.key}': toJson(e.value)};
  return json.keys.any((k) => k.startsWith('\$')) ? {'\$m': json} : json;
}

Object? fromJson(Object? json) {
  if (json is List) return [for (final v in json) fromJson(v)];
  if (json is! Map) return json;
  if (json.length == 1) {
    final value = json.values.first;
    switch (json.keys.first) {
      case '\$t':
        return Timestamp.fromMicrosecondsSinceEpoch((value as num).toInt());
      case '\$b':
        return Blob(base64Decode(value as String));
      case '\$m':
        return _mapFromJson(value as Map);
    }
  }
  return _mapFromJson(json);
}

Map<String, dynamic> _mapFromJson(Map<Object?, Object?> json) =>
    {for (final e in json.entries) e.key as String: fromJson(e.value)};

/// What the app gets to see: a time that is still missing is null.
Object? forApp(Object? value) => switch (value) {
      PendingTime() => null,
      List() => [for (final v in value) forApp(v)],
      Map() => mapForApp(value),
      _ => value,
    };

Map<String, dynamic> mapForApp(Map<Object?, Object?> map) =>
    {for (final e in map.entries) e.key as String: forApp(e.value)};

int? _kind(Object? value) => switch (value) {
      null => 1,
      bool() => 2,
      num() => 3,
      Timestamp() || PendingTime() => 4,
      String() => 5,
      _ => null,
    };

bool canSort(Object? value) => _kind(value) != null;
bool sameKind(Object? a, Object? b) => _kind(a) != null && _kind(a) == _kind(b);

/// In the same order as the server.
int compareValues(Object? a, Object? b) {
  final kinds = (_kind(a) ?? 9).compareTo(_kind(b) ?? 9);
  if (kinds != 0) return kinds;
  return switch ((a, b)) {
    (bool x, bool y) => (x ? 1 : 0).compareTo(y ? 1 : 0),
    (num x, num y) => x.compareTo(y),
    (Timestamp x, Timestamp y) => x.compareTo(y),
    (PendingTime(), PendingTime()) => 0,
    (PendingTime(), _) => 1,
    (_, PendingTime()) => -1,
    (String x, String y) => compareTexts(x, y),
    _ => 0,
  };
}

/// By their bytes, which is not quite how Dart compares emojis.
int compareTexts(String a, String b) {
  final (x, y) = (a.runes.iterator, b.runes.iterator);
  while (true) {
    final (more, others) = (x.moveNext(), y.moveNext());
    if (!more || !others) return (more ? 1 : 0) - (others ? 1 : 0);
    if (x.current != y.current) return x.current - y.current;
  }
}

bool sameValue(Object? a, Object? b) => switch ((a, b)) {
      (List x, List y) => x.length == y.length &&
          Iterable<int>.generate(x.length).every((i) => sameValue(x[i], y[i])),
      (Map x, Map y) => x.length == y.length &&
          x.keys.every((k) => y.containsKey(k) && sameValue(x[k], y[k])),
      _ => a == b,
    };
