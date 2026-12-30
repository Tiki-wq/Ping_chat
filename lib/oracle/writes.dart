import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';

import 'values.dart';

/// One change to one document. The app shows it at once, and the server does
/// the same in server/ping.js.
class Write {
  Write.delete(this.path)
      : kind = 'delete',
        data = null,
        fields = null;

  Write.set(this.path, Map<String, dynamic> this.data, SetOptions? options)
      : kind = options?.merge == true ? 'merge' : 'set',
        fields = null {
    if (options?.mergeFields != null) {
      throw UnimplementedError('mergeFields is not supported.');
    }
  }

  Write.update(this.path, Map<FieldPath, dynamic> changes)
      : kind = 'update',
        data = null,
        fields = [
          for (final e in changes.entries) (e.key.components, e.value),
        ];

  final String path;
  final String kind;
  final Map<String, dynamic>? data;
  final List<(List<String>, Object?)>? fields;

  Map<String, Object?> toMessage() => {
        'path': path,
        'kind': kind,
        if (data != null) 'data': toJson(data),
        if (fields != null)
          'fields': [
            for (final (names, value) in fields!) [names, toJson(value)],
          ],
      };

  /// The document after this. Null if it is gone, or not known here.
  Map<String, dynamic>? applyTo(Map<String, dynamic>? old) {
    switch (kind) {
      case 'delete':
        return null;
      case 'set':
        return _filled(data, null) as Map<String, dynamic>;
      case 'merge':
        return _merged(old ?? const {}, data!);
    }
    if (old == null) return null;
    final next = _copy(old);
    for (final (names, value) in fields!) {
      var map = next;
      for (final name in names.take(names.length - 1)) {
        final inner = map[name];
        map = map[name] =
            inner is Map<String, dynamic> ? inner : <String, dynamic>{};
      }
      _put(map, names.last, value);
    }
    return next;
  }

  static Map<String, dynamic> _copy(Map<String, dynamic> map) => {
        for (final e in map.entries)
          e.key: e.value is Map<String, dynamic>
              ? _copy(e.value as Map<String, dynamic>)
              : e.value,
      };

  static Object? _plain(Object? value) => value is FieldValuePlatform
      ? FieldValuePlatform.getDelegate(value)
      : value;

  static void _put(Map<String, dynamic> map, String key, Object? value) {
    final plain = _plain(value);
    if (plain is Fill && plain.kind == 'delete') {
      map.remove(key);
    } else {
      map[key] = _filled(plain, map[key]);
    }
  }

  static Map<String, dynamic> _merged(
      Map<String, dynamic> old, Map<Object?, Object?> data) {
    final next = _copy(old);
    for (final e in data.entries) {
      final key = e.key as String;
      if (e.value case final Map<Object?, Object?> value
          when value.isNotEmpty) {
        final inner = next[key];
        next[key] =
            _merged(inner is Map<String, dynamic> ? inner : const {}, value);
      } else {
        _put(next, key, e.value);
      }
    }
    return next;
  }

  static Object? _filled(Object? value, Object? old) {
    final plain = _plain(value);
    if (plain is Fill) {
      final list = old is List ? old : const <Object?>[];
      final change = plain.value;
      return switch (plain.kind) {
        'time' => const PendingTime(),
        'add' => (old is num ? old : 0) + (change as num),
        'union' => [
            ...list,
            for (final v in change as List)
              if (!list.any((o) => sameValue(o, v))) v,
          ],
        'remove' => [
            for (final o in list)
              if (!(change as List).any((v) => sameValue(o, v))) o,
          ],
        _ => throw ArgumentError('delete() only works in an update.'),
      };
    }
    if (plain is DateTime) return Timestamp.fromDate(plain);
    if (plain is List) return [for (final v in plain) _filled(v, null)];
    if (plain is Map) {
      return <String, dynamic>{
        for (final e in plain.entries) e.key as String: _filled(e.value, null),
      };
    }
    return plain;
  }
}
