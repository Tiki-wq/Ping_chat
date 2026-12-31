import 'dart:math';

import 'match.dart';

/// Every word that counts, in one long text in order, so nothing has to be
/// taken apart first.
class WordBook {
  const WordBook(this.text);

  final String text;

  /// Finds a word of small or capital letters by halving.
  bool has(String word) {
    final wanted = word.toLowerCase();
    var low = 0;
    var high = text.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      final start = middle == 0 ? 0 : text.lastIndexOf('\n', middle - 1) + 1;
      var end = text.indexOf('\n', start);
      if (end < 0) end = text.length;
      final order = text.substring(start, end).compareTo(wanted);
      if (order == 0) return true;
      order < 0 ? low = end + 1 : high = start;
    }
    return false;
  }
}

/// What a move would do.
class WordMove {
  const WordMove(this.words, this.points);

  /// The longest word is the one that people see.
  final List<String> words;
  final int points;

  String get best => words.reduce((a, b) => b.length > a.length ? b : a);
}

/// Word tiles: seven letters each, and words that cross on a board. A small
/// letter on the board is a blank tile, which is worth nothing.
abstract final class Words {
  static const size = 11;
  static const middle = size * size ~/ 2;
  static const each = 7;

  /// For using all seven at once.
  static const bonus = 30;

  static const _count = {
    'A': 7, 'B': 2, 'C': 2, 'D': 3, 'E': 8, 'F': 2, 'G': 2, 'H': 2, 'I': 6, //
    'J': 1, 'K': 2, 'L': 3, 'M': 2, 'N': 4, 'O': 6, 'P': 2, 'Q': 1, 'R': 4,
    'S': 3, 'T': 4, 'U': 3, 'V': 1, 'W': 2, 'X': 1, 'Y': 2, 'Z': 1, '?': 2,
  };

  static const _worth = {
    'A': 1, 'B': 3, 'C': 3, 'D': 2, 'E': 1, 'F': 4, 'G': 2, 'H': 3, 'I': 1, //
    'J': 7, 'K': 3, 'L': 1, 'M': 3, 'N': 1, 'O': 1, 'P': 3, 'Q': 9, 'R': 1,
    'S': 1, 'T': 1, 'U': 2, 'V': 5, 'W': 4, 'X': 7, 'Y': 4, 'Z': 6,
  };

  static const _tripleWord = [2, 8, 22, 32, 88, 98, 112, 118];
  static const _doubleWord = [12, 20, 36, 40, middle, 80, 84, 100, 108];
  static const _tripleLetter = [16, 56, 64, 104];
  static const _doubleLetter = [
    26, 28, 46, 48, 50, 52, 68, 70, 72, 74, 92, 94, //
  ];

  /// "3W" for a word that counts three times, "2L" for a letter that counts
  /// twice, or nothing.
  static String extra(int at) => _tripleWord.contains(at)
      ? '3W'
      : _doubleWord.contains(at)
          ? '2W'
          : _tripleLetter.contains(at)
              ? '3L'
              : _doubleLetter.contains(at)
                  ? '2L'
                  : '';

  /// A blank, or a blank that became a letter, is worth nothing.
  static int worth(String letter) => _worth[letter] ?? 0;

  static String board(Match m) => m.state['board'] as String? ?? '';

  /// Which letter is on a square, or nothing.
  static String at(Match m, int square) {
    final all = board(m);
    return all.isEmpty || all[square] == '.' ? '' : all[square];
  }

  static String rack(Match m, String userId) =>
      (m.state['racks'] as Map?)?[userId] as String? ?? '';
  static int points(Match m, String userId) =>
      ((m.state['points'] as Map?)?[userId] as num?)?.toInt() ?? 0;
  static String _bag(Match m) => m.state['bag'] as String? ?? '';
  static int left(Match m) => _bag(m).length;

  /// The squares of the last word.
  static List<int> last(Match m) => [
        for (final v in m.state['last'] as List? ?? const []) (v as num).toInt()
      ];

  static (String, String) news(Match m) => (
        m.state['newsBy'] as String? ?? '',
        m.state['news'] as String? ?? '',
      );

  static Match begin(Match m, Random random) {
    final tiles = [
      for (final e in _count.entries)
        for (var i = 0; i < e.value; i++) e.key,
    ]..shuffle(random);
    var bag = tiles.join();
    final racks = <String, dynamic>{};
    for (final id in m.players) {
      racks[id] = bag.substring(0, each);
      bag = bag.substring(each);
    }
    return m.copyWith(turn: m.players.first, state: {
      'board': '.' * (size * size),
      'bag': bag,
      'racks': racks,
      'points': {for (final id in m.players) id: 0},
      'last': <int>[],
      'quiet': 0,
      'newsBy': '',
      'news': 'The first word goes over the star.',
    });
  }

  /// Takes tiles off a rack. A small letter uses a blank.
  static String _without(String rack, Iterable<String> letters) {
    var rest = rack;
    for (final letter in letters) {
      final tile = _worth.containsKey(letter) ? letter : '?';
      if (!rest.contains(tile)) {
        throw const NotAllowed('You don’t have those letters.');
      }
      rest = rest.replaceFirst(tile, '');
    }
    return rest;
  }

  /// What these letters would make, or [NotAllowed] with the reason why they
  /// can't go there.
  static WordMove check(
      Match m, Map<int, String> placed, bool Function(String) isWord) {
    if (placed.isEmpty) throw const NotAllowed('Put some letters down first.');
    final all = board(m);
    if (placed.keys.any((i) => all[i] != '.')) {
      throw const NotAllowed('There is a letter there already.');
    }
    String on(int square) =>
        placed[square] ?? (all[square] == '.' ? '' : all[square]);
    final squares = placed.keys.toList()..sort();
    final first = squares.first;
    final inRow = squares.every((i) => i ~/ size == first ~/ size);
    final inColumn = squares.every((i) => i % size == first % size);
    if (!inRow && !inColumn) {
      throw const NotAllowed('Letters go in one line.');
    }
    final step = inRow ? 1 : size;
    for (var i = first; i <= squares.last; i += step) {
      if (on(i).isEmpty) throw const NotAllowed('There is a gap in the word.');
    }
    if (all.contains(RegExp('[a-zA-Z]'))) {
      final touches = squares.any((i) => [
            if (i % size > 0) i - 1,
            if (i % size < size - 1) i + 1,
            if (i >= size) i - size,
            if (i < size * (size - 1)) i + size,
          ].any((j) => all[j] != '.'));
      if (!touches) {
        throw const NotAllowed('It has to touch a word on the board.');
      }
    } else {
      if (!placed.containsKey(middle)) {
        throw const NotAllowed('The first word goes over the star.');
      }
      if (placed.length < 2) {
        throw const NotAllowed('Use two letters or more.');
      }
    }

    final words = <String>[];
    var points = 0;
    void count(int from, int step) {
      var start = from;
      bool canGoBack(int i) => step == 1 ? i % size > 0 : i >= size;
      while (canGoBack(start) && on(start - step).isNotEmpty) {
        start -= step;
      }
      final word = StringBuffer();
      var sum = 0;
      var times = 1;
      for (var i = start;; i += step) {
        final letter = on(i);
        word.write(letter);
        var value = worth(letter);
        if (placed.containsKey(i)) {
          switch (extra(i)) {
            case '3W':
              times *= 3;
            case '2W':
              times *= 2;
            case '3L':
              value *= 3;
            case '2L':
              value *= 2;
          }
        }
        sum += value;
        final isEnd = step == 1 ? i % size == size - 1 : i >= size * (size - 1);
        if (isEnd || on(i + step).isEmpty) break;
      }
      if (word.length < 2) return;
      words.add(word.toString().toUpperCase());
      points += sum * times;
    }

    // The word itself, and every word that a new letter makes across it.
    if (squares.length == 1) {
      count(first, 1);
      count(first, size);
    } else {
      count(first, step);
      for (final i in squares) {
        count(i, step == 1 ? size : 1);
      }
    }
    for (final word in words) {
      if (!isWord(word)) throw NotAllowed('$word is not in our word list.');
    }
    return WordMove(words, points + (placed.length == each ? bonus : 0));
  }

  static Match play(Match m, String userId, Map<int, String> placed,
      bool Function(String) isWord) {
    m.needTurn(userId);
    final rest = _without(rack(m, userId), placed.values);
    final move = check(m, placed, isWord);
    final board = Words.board(m).split('');
    placed.forEach((square, letter) => board[square] = letter);
    var bag = _bag(m);
    final take = min(each - rest.length, bag.length);
    final mine = rest + bag.substring(0, take);
    bag = bag.substring(take);
    final next = m.copyWith(turn: m.after(userId), state: {
      ...m.state,
      'board': board.join(),
      'bag': bag,
      'racks': {...m.state['racks'] as Map<String, dynamic>, userId: mine},
      'points': {
        ...m.state['points'] as Map<String, dynamic>,
        userId: points(m, userId) + move.points,
      },
      'last': placed.keys.toList()..sort(),
      'quiet': 0,
      'newsBy': userId,
      'news': 'played ${move.best} for ${move.points}',
    });
    return mine.isEmpty ? _end(next, out: userId) : next;
  }

  /// New letters for some of yours, for the price of a turn.
  static Match swap(
      Match m, String userId, List<String> letters, Random random) {
    m.needTurn(userId);
    if (letters.isEmpty) throw const NotAllowed('Choose letters to swap.');
    final bag = _bag(m);
    if (bag.length < letters.length) {
      throw const NotAllowed('There are not enough letters in the bag.');
    }
    final rest = _without(rack(m, userId), letters);
    final back = (bag.substring(letters.length) + letters.join()).split('')
      ..shuffle(random);
    return _quiet(
        m,
        userId,
        {
          'bag': back.join(),
          'racks': {
            ...m.state['racks'] as Map<String, dynamic>,
            userId: rest + bag.substring(0, letters.length),
          },
        },
        letters.length == 1
            ? 'swapped a letter'
            : 'swapped ${letters.length} letters');
  }

  static Match pass(Match m, String userId) {
    m.needTurn(userId);
    return _quiet(m, userId, const {}, 'passed');
  }

  /// It ends when everybody passed or swapped twice in a row.
  static Match _quiet(
      Match m, String userId, Map<String, dynamic> change, String news) {
    final quiet = ((m.state['quiet'] as num?)?.toInt() ?? 0) + 1;
    final next = m.copyWith(turn: m.after(userId), state: {
      ...m.state,
      ...change,
      'last': <int>[],
      'quiet': quiet,
      'newsBy': userId,
      'news': news,
    });
    return quiet >= m.players.length * 2 ? _end(next) : next;
  }

  /// Letters you still hold cost points, and go to whoever finished first.
  static Match _end(Match m, {String? out}) {
    final sums = {for (final id in m.players) id: points(m, id)};
    var extra = 0;
    for (final id in m.players) {
      final held =
          rack(m, id).split('').fold(0, (sum, letter) => sum + worth(letter));
      sums[id] = sums[id]! - held;
      extra += held;
    }
    if (out != null) sums[out] = sums[out]! + extra;
    final top = sums.values.reduce(max);
    return m.copyWith(state: {...m.state, 'points': sums}).finish([
      for (final e in sums.entries)
        if (e.value == top) e.key,
    ]);
  }

  /// Their letters go back into the bag.
  static Match leave(Match m, String userId) {
    final racks = {...m.state['racks'] as Map<String, dynamic>};
    final letters = racks.remove(userId) as String? ?? '';
    return m.copyWith(state: {
      ...m.state,
      'racks': racks,
      'bag': _bag(m) + letters,
      'quiet': 0,
    });
  }

  static const hints = 5;

  static int hintsLeft(Match m, String userId) =>
      hints - (((m.state['hints'] as Map?)?[userId] as num?)?.toInt() ?? 0);

  /// Counts a hint. It is still your turn.
  static Match useHint(Match m, String userId) {
    m.needTurn(userId);
    if (hintsLeft(m, userId) <= 0) {
      throw const NotAllowed('You have used all your hints.');
    }
    return m.copyWith(state: {
      ...m.state,
      'hints': {
        ...?m.state['hints'] as Map<String, dynamic>?,
        userId: hints - hintsLeft(m, userId) + 1,
      },
    });
  }

  /// The best word that fits, or null. Looks through all words that your
  /// letters and one on the board can make, for as long as [limit].
  static Map<int, String>? find(Match m, String userId, WordBook book,
      {Duration limit = const Duration(milliseconds: 900), Random? random}) {
    final mine = rack(m, userId);
    final all = board(m);
    final time = Stopwatch()..start();
    final squares = [
      for (var i = 0; i < all.length; i++)
        if (all[i] != '.') i,
    ];
    final isFirst = squares.isEmpty;
    final have = List.filled(26, 0);
    var blanks = 0;
    for (final unit in mine.codeUnits) {
      unit == 63 ? blanks++ : have[unit - 65]++;
    }
    final spare = blanks + (isFirst ? 0 : 1);
    Map<int, String>? best;
    var most = 0;
    final text = book.text;
    // From somewhere else each time, in case the time runs out.
    final from = text.lastIndexOf(
            '\n', (random ?? Random()).nextInt(max(1, text.length))) +
        1;
    var at = from;
    var seen = 0;
    final need = List.filled(26, 0);
    while (seen < text.length) {
      if (time.elapsed > limit && best != null) break;
      var end = text.indexOf('\n', at);
      if (end < 0) end = text.length;
      final length = end - at;
      var missing = length > mine.length + 1 ? 99 : 0;
      if (missing == 0) {
        need.fillRange(0, 26, 0);
        for (var i = at; i < end && missing <= spare; i++) {
          final letter = text.codeUnitAt(i) - 97;
          if (++need[letter] > have[letter]) missing++;
        }
      }
      if (missing <= spare) {
        final word = text.substring(at, end).toUpperCase();
        for (final step in const [1, size]) {
          for (final anchor in isFirst ? const [middle] : squares) {
            final on = isFirst ? '' : all[anchor].toUpperCase();
            for (var offset = 0; offset < length; offset++) {
              if (!isFirst && word[offset] != on) continue;
              final placed = _lay(all, mine, word, anchor - offset * step, step,
                  (step == 1 ? anchor % size : anchor ~/ size) - offset);
              if (placed == null) continue;
              try {
                final move = check(m, placed, book.has);
                if (move.points > most) {
                  most = move.points;
                  best = placed;
                }
              } on NotAllowed {
                continue;
              }
            }
          }
        }
      }
      seen += length + 1;
      at = end + 1 >= text.length ? 0 : end + 1;
    }
    return best;
  }

  /// The letters of yours that a word needs there, or null if it can't be.
  static Map<int, String>? _lay(
      String all, String mine, String word, int start, int step, int along) {
    if (along < 0 || along + word.length > size) return null;
    var rest = mine;
    final placed = <int, String>{};
    for (var i = 0; i < word.length; i++) {
      final square = start + i * step;
      if (all[square] != '.') {
        if (all[square].toUpperCase() != word[i]) return null;
      } else if (rest.contains(word[i])) {
        rest = rest.replaceFirst(word[i], '');
        placed[square] = word[i];
      } else if (rest.contains('?')) {
        rest = rest.replaceFirst('?', '');
        placed[square] = word[i].toLowerCase();
      } else {
        return null;
      }
    }
    return placed.isEmpty ? null : placed;
  }

  /// What a sample person does: the best of some short words.
  static Match bot(Match m, String userId, Random random, WordBook book,
      {int tries = 9000}) {
    final mine = rack(m, userId);
    final all = board(m);
    final isFirst = !all.contains(RegExp('[a-zA-Z]'));
    Map<int, String>? best;
    var most = 0;
    for (var t = 0; t < tries && book.text.isNotEmpty; t++) {
      final from = random.nextInt(book.text.length);
      final start = book.text.lastIndexOf('\n', from) + 1;
      final end = book.text.indexOf('\n', start);
      if (end < 0 || end - start > 6) continue;
      final word = book.text.substring(start, end).toUpperCase();
      final step = random.nextBool() ? 1 : size;
      // Through the star, or through a letter that is there already.
      final anchors = isFirst
          ? const [middle]
          : [
              for (var i = 0; i < all.length; i++)
                if (all[i] != '.' && word.contains(all[i].toUpperCase())) i,
            ];
      for (final anchor in anchors) {
        final offset = isFirst ? 0 : word.indexOf(all[anchor].toUpperCase());
        final along = step == 1 ? anchor % size : anchor ~/ size;
        if (along < offset || along - offset + word.length > size) continue;
        final placed = <int, String>{};
        var fits = true;
        for (var i = 0; i < word.length && fits; i++) {
          final square = anchor + (i - offset) * step;
          if (all[square] == '.') {
            placed[square] = word[i];
          } else {
            fits = all[square].toUpperCase() == word[i];
          }
        }
        if (!fits || placed.isEmpty) continue;
        try {
          _without(mine, placed.values);
          final move = check(m, placed, book.has);
          if (move.points > most) {
            most = move.points;
            best = placed;
          }
        } on NotAllowed {
          continue;
        }
      }
    }
    return best == null ? pass(m, userId) : play(m, userId, best, book.has);
  }
}
