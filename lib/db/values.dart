import 'dart:convert';
import 'dart:typed_data';

/// A moment, exact to the microsecond.
class Timestamp implements Comparable<Timestamp> {
  const Timestamp(this.microseconds);

  Timestamp.fromDate(DateTime date) : this(date.microsecondsSinceEpoch);
  Timestamp.now() : this.fromDate(DateTime.now());

  final int microseconds;

  int get millisecondsSinceEpoch => microseconds ~/ 1000;
  DateTime toDate() => DateTime.fromMicrosecondsSinceEpoch(microseconds);

  @override
  int compareTo(Timestamp other) => microseconds.compareTo(other.microseconds);

  @override
  bool operator ==(Object other) =>
      other is Timestamp && other.microseconds == microseconds;

  @override
  int get hashCode => microseconds.hashCode;

  @override
  String toString() => 'Timestamp(${toDate()})';
}

/// A small file, such as a photo or a piece of a voice message.
class Blob {
  const Blob(this.bytes);

  final Uint8List bytes;
}

/// An order for the database, instead of a value.
class FieldValue {
  const FieldValue._(this.order);

  final Map<String, Object?> order;

  /// The time on the server.
  static FieldValue serverTimestamp() => const FieldValue._({r'$now': 1});
  static FieldValue delete() => const FieldValue._({r'$del': 1});
  static FieldValue increment(num by) => FieldValue._({r'$inc': by});
  static FieldValue arrayUnion(List<Object?> add) =>
      FieldValue._({r'$add': add.map(pack).toList()});
  static FieldValue arrayRemove(List<Object?> remove) =>
      FieldValue._({r'$rem': remove.map(pack).toList()});
}

/// Turns a value into what is sent and saved.
Object? pack(Object? value) => switch (value) {
      null || bool() || num() || String() => value,
      Timestamp() => {r'$t': value.microseconds},
      DateTime() => {r'$t': value.microsecondsSinceEpoch},
      Blob() => {r'$b': base64Encode(value.bytes)},
      FieldValue() => value.order,
      Map() => {for (final e in value.entries) '${e.key}': pack(e.value)},
      Iterable() => value.map(pack).toList(),
      _ => throw ArgumentError('Can not save a ${value.runtimeType}'),
    };

/// And back. Always a fresh copy, so changing it changes nothing here.
Object? unpack(Object? value) {
  if (value is List) return value.map(unpack).toList();
  if (value is! Map) return value;
  if (value.containsKey(r'$t')) {
    return Timestamp((value[r'$t'] as num).toInt());
  }
  if (value.containsKey(r'$b')) {
    return Blob(base64Decode(value[r'$b'] as String));
  }
  // Not saved yet, so the server has not said what time it is.
  if (value.containsKey(r'$now')) return null;
  return <String, dynamic>{
    for (final e in value.entries) e.key as String: unpack(e.value),
  };
}

/// What a field becomes, worked out the same way as on the server. Null inside
/// a [Gone] means that the field goes away.
Object? settle(Object? old, Object? value, {required bool merging}) {
  if (value is! Map) return value;
  if (value.containsKey(r'$t') || value.containsKey(r'$b')) return value;
  if (value.containsKey(r'$now')) {
    return {r'$now': DateTime.now().microsecondsSinceEpoch};
  }
  if (value.containsKey(r'$del')) return const Gone();
  if (value.containsKey(r'$inc')) {
    return (old is num ? old : 0) + (value[r'$inc'] as num);
  }
  if (value.containsKey(r'$add')) {
    final list = old is List ? [...old] : <Object?>[];
    for (final item in value[r'$add'] as List) {
      if (!list.any((x) => isSame(x, item))) list.add(item);
    }
    return list;
  }
  if (value.containsKey(r'$rem')) {
    return [
      if (old is List)
        for (final x in old)
          if (!(value[r'$rem'] as List).any((y) => isSame(x, y))) x,
    ];
  }
  final before = old is Map ? old : const <String, Object?>{};
  final result = <String, Object?>{
    if (merging) ...before.cast<String, Object?>(),
  };
  for (final e in value.entries) {
    final next = settle(before[e.key], e.value, merging: merging);
    next is Gone ? result.remove(e.key) : result[e.key as String] = next;
  }
  return result;
}

class Gone {
  const Gone();
}

/// Changes one field, which can be inside another one: names.abc
Map<String, Object?> put(Object? data, List<String> field, Object? value) {
  final result = <String, Object?>{
    if (data is Map) ...data.cast<String, Object?>(),
  };
  final key = field.first;
  if (field.length == 1) {
    final next = settle(result[key], value, merging: false);
    next is Gone ? result.remove(key) : result[key] = next;
    return result;
  }
  if (value is Map && value.containsKey(r'$del') && result[key] is! Map) {
    return result;
  }
  result[key] = put(result[key], field.sublist(1), value);
  return result;
}

bool isSame(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && isSame(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!isSame(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// Which of two saved values comes first. Null if they can't be compared.
int? order(Object? a, Object? b) {
  if (a is num && b is num) return a.compareTo(b);
  if (a is String && b is String) return a.compareTo(b);
  if (a is Map && b is Map) {
    // What is still on its way is newer than everything else.
    final aWaits = a.containsKey(r'$now'), bWaits = b.containsKey(r'$now');
    if (aWaits != bWaits) return aWaits ? 1 : -1;
    final key = aWaits ? r'$now' : r'$t';
    return order(a[key], b[key]);
  }
  return null;
}
