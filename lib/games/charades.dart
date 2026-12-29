import 'dart:math';

import 'match.dart';
import 'questions.dart';

/// Pidgin charades. One person gets a word and describes it, the others
/// guess. Both get points when somebody has it.
abstract final class Charades {
  static const _roundsEach = 2;
  static const _maxLines = 40;

  static Match setUp(Match m, Random random, List<OwnQuestion> own) {
    final words = [
      ...(own.toList()..shuffle(random)).map((q) => q.text),
      ...(charadesBank.keys.toList()..shuffle(random)),
    ].take(PlayKind.charades.max * _roundsEach).toList();
    return m.copyWith(state: {
      'words': words,
      'round': 0,
      'lines': <Object>[],
    });
  }

  static Match begin(Match m) => m.copyWith(
        turn: m.players.first,
        state: {...m.state, 'rounds': m.players.length * _roundsEach},
        scores: {for (final id in m.players) id: 0},
      );

  static int round(Match m) => m.state['round'] as int? ?? 0;
  static int rounds(Match m) =>
      m.state['rounds'] as int? ?? m.players.length * _roundsEach;

  static String word(Match m) {
    final words = (m.state['words'] as List? ?? const []).cast<String>();
    return words.isEmpty ? '' : words[round(m) % words.length];
  }

  /// What was said in this round, oldest first. Kinds are clue, guess and
  /// news.
  static List<({String by, String kind, String text})> lines(Match m) => [
        for (final l in m.state['lines'] as List? ?? const [])
          (
            by: (l as Map)['by'] as String,
            kind: l['kind'] as String,
            text: l['text'] as String
          ),
      ];

  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z0-9\s]"), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// One wrong or missing letter is fine in longer words.
  static bool isRight(String guess, String word) {
    final a = _plain(guess).replaceAll(' ', '');
    final b = _plain(word).replaceAll(' ', '');
    if (b.isEmpty) return guess.trim() == word.trim();
    return a == b || (b.length >= 5 && _isClose(a, b));
  }

  static bool _isClose(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0;
    while (i < a.length && i < b.length && a[i] == b[i]) {
      i++;
    }
    final (x, y) = (a.substring(i), b.substring(i));
    if (x.length == y.length)
      return x.isEmpty || x.substring(1) == y.substring(1);
    return x.length > y.length ? x.substring(1) == y : y.substring(1) == x;
  }

  static Match say(Match m, String userId, String text) {
    if (m.status != MatchStatus.playing) {
      throw const NotAllowed('This game is over.');
    }
    if (!m.players.contains(userId)) {
      throw const NotAllowed('You are not in this game.');
    }
    final isClue = userId == m.turn;
    final said = _plain(text);
    if (isClue &&
        _plain(word(m))
            .split(' ')
            .any((w) => w.length > 2 && said.split(' ').contains(w))) {
      throw const NotAllowed('You can’t use the word itself.');
    }
    if (!isClue && isRight(text, word(m))) {
      return _next(
        m.copyWith(scores: {
          ...m.scores,
          userId: (m.scores[userId] ?? 0) + 2,
          m.turn: (m.scores[m.turn] ?? 0) + 1,
        }),
        userId,
        'got it: ${word(m)}',
      );
    }
    return _add(m, userId, isClue ? 'clue' : 'guess', text);
  }

  static Match skip(Match m, String userId) {
    m.needTurn(userId);
    return _next(m, userId, 'skipped: ${word(m)}');
  }

  static Match _add(Match m, String by, String kind, String text) {
    final lines = [
      ...m.state['lines'] as List,
      {'by': by, 'kind': kind, 'text': text},
    ];
    return m.copyWith(state: {
      ...m.state,
      'lines': lines.length > _maxLines
          ? lines.sublist(lines.length - _maxLines)
          : lines,
    });
  }

  static Match _next(Match m, String by, String news) {
    final next = round(m) + 1;
    final moved = _add(
        m.copyWith(
          turn: m.after(m.turn),
          state: {...m.state, 'lines': <Object>[], 'round': next},
        ),
        by,
        'news',
        news);
    return next >= rounds(m) ? moved.finish(Match.best(moved.scores)) : moved;
  }

  static Match left(Match m, String userId, {required bool wasTurn}) => wasTurn
      ? _add(
          m.copyWith(state: {
            ...m.state,
            'lines': <Object>[],
            'round': round(m) + 1,
          }),
          userId,
          'news',
          'left')
      : m;

  /// Null if a sample person has nothing to say now.
  static Match? bot(Match m, String userId, Random random) {
    final said = lines(m);
    final clues = said.where((l) => l.kind == 'clue').length;
    if (userId == m.turn) {
      final hints = charadesBank[word(m)] ?? const ['I no fit talk am'];
      if (clues < hints.length) return say(m, userId, hints[clues]);
      return said.last.kind == 'guess' && said.length > 6
          ? skip(m, userId)
          : null;
    }
    if (said.lastOrNull?.kind != 'clue') return null;
    if (clues >= 2) return say(m, userId, word(m));
    final wrong = charadesBank.keys.where((w) => w != word(m)).toList();
    return say(m, userId, wrong[random.nextInt(wrong.length)]);
  }
}
