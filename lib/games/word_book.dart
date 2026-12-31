import 'package:flutter/services.dart';

import 'words.dart';

/// Loaded the first time somebody opens Word tiles. Half a megabyte.
Future<WordBook> loadWordBook() => _book ??= _load();

Future<WordBook>? _book;

Future<WordBook> _load() async {
  try {
    return WordBook(
        await rootBundle.loadString('assets/words/words.txt', cache: false));
  } catch (_) {
    _book = null; // Tries again the next time.
    rethrow;
  }
}
