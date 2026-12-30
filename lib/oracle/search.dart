import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';

import 'values.dart';

/// A document as the server last sent it. [data] is null if there is none.
class Doc {
  const Doc(this.path, this.version, this.data, {this.waiting = const []});

  factory Doc.fromMessage(List<dynamic> m) => Doc(m[0] as String,
      (m[1] as num).toInt(), fromJson(m[2])! as Map<String, dynamic>);

  final String path;
  final int version;
  final Map<String, dynamic>? data;

  /// Changes from this device that are in [data] but not saved yet.
  final List<int> waiting;

  String get id => path.substring(path.lastIndexOf('/') + 1);
  String get parent => path.substring(0, path.lastIndexOf('/'));

  bool isLike(Doc other) =>
      version == other.version &&
      waiting.length == other.waiting.length &&
      (waiting.isEmpty || waiting.last == other.waiting.last);
}

/// A query: which documents of one collection, and in which order.
class Search {
  Search(this.collection, Map<String, dynamic> p) {
    for (final key in ['endAt', 'endBefore', 'limitToLast']) {
      if (p[key] != null) throw UnimplementedError('$key is not supported.');
    }
    for (final [field, op, value] in p['where'] as List? ?? const []) {
      if (!const ['==', '<', '<=', '>', '>=', 'array-contains'].contains(op)) {
        throw UnimplementedError('$op is not supported.');
      }
      where.add((_name(field), op as String, value));
    }
    final orders = [
      for (final [field, down] in p['orderBy'] as List? ?? const [])
        if (field != FieldPath.documentId) (_name(field), down as bool),
    ];
    if (orders.length > 1) {
      throw UnimplementedError('Sorting by two fields is not supported.');
    }
    final range = where
        .where((w) => w.$2 != '==' && w.$2 != 'array-contains')
        .firstOrNull;
    by = orders.firstOrNull?.$1 ?? range?.$1 ?? '';
    down = orders.firstOrNull?.$2 ??
        ((p['orderBy'] as List?)?.lastOrNull as List?)?[1] as bool? ??
        false;
    limit = p['limit'] as int?;
    final start = (p['startAfter'] ?? p['startAt']) as List?;
    if (start != null) {
      startsAfter = p['startAfter'] != null;
      hasStart = true;
      if (by != '') startValue = start.first;
      if (by == '' || start.length > 1) startId = start.last as String;
    }
  }

  static String _name(Object? field) {
    if (field is FieldPath && field.components.length == 1) {
      return field.components.single;
    }
    throw UnimplementedError('$field is not supported here.');
  }

  final String collection;
  final where = <(String, String, Object?)>[];

  /// The field to sort by. Empty means the id.
  late final String by;
  late final bool down;
  late final int? limit;
  bool hasStart = false;
  bool startsAfter = false;
  Object? startValue;
  String? startId;

  Map<String, Object?> toMessage() => {
        'in': collection,
        'where': [
          for (final (field, op, value) in where) [field, op, toJson(value)],
        ],
        'by': [by, down],
        if (hasStart)
          'from': {
            if (by != '') 'value': toJson(startValue),
            if (startId != null) 'id': startId,
            'after': startsAfter,
          },
        if (limit != null) 'limit': limit,
      };

  bool matches(Doc doc) {
    final data = doc.data;
    if (data == null) return false;
    for (final (field, op, value) in where) {
      if (!data.containsKey(field)) return false;
      final mine = data[field];
      if (op == 'array-contains') {
        if (mine is! List || !mine.any((v) => sameValue(v, value))) {
          return false;
        }
        continue;
      }
      if (!sameKind(mine, value)) return false;
      final c = compareValues(mine, value);
      final fits = switch (op) {
        '==' => c == 0,
        '<' => c < 0,
        '<=' => c <= 0,
        '>' => c > 0,
        _ => c >= 0,
      };
      if (!fits) return false;
    }
    if (by != '' && (!data.containsKey(by) || !canSort(data[by]))) return false;
    if (hasStart) {
      var c = by == '' ? 0 : compareValues(data[by], startValue);
      if (c == 0 && startId != null) c = compareTexts(doc.id, startId!);
      if (down) c = -c;
      if (startsAfter ? c <= 0 : c < 0) return false;
    }
    return true;
  }

  int compare(Doc a, Doc b) {
    var c = by == '' ? 0 : compareValues(a.data![by], b.data![by]);
    if (c == 0) c = compareTexts(a.id, b.id);
    return down ? -c : c;
  }
}
