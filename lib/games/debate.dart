import 'dart:math';

import 'match.dart';
import 'questions.dart';

/// Jollof-style debates: pick a side, make one argument, vote for the best.
abstract final class Debate {
  static const maxLength = 200;

  static Match setUp(Match m, Random random, List<OwnQuestion> own) {
    final mine = own.where((q) => q.options.length >= 2).toList();
    final OwnQuestion topic;
    if (mine.isNotEmpty && random.nextBool()) {
      topic = mine[random.nextInt(mine.length)];
    } else {
      final (text, a, b) = debateBank[random.nextInt(debateBank.length)];
      topic = OwnQuestion(kind: PlayKind.debate, text: text, options: [a, b]);
    }
    return m.copyWith(state: {
      'topic': topic.text,
      'sides': topic.options.take(2).toList(),
      'chose': <String, dynamic>{},
      'said': <String, dynamic>{},
      'votes': <String, dynamic>{},
    });
  }

  static String topic(Match m) => m.state['topic'] as String? ?? '';
  static List<String> sides(Match m) =>
      (m.state['sides'] as List? ?? const ['', '']).cast<String>();
  static Map<String, int> chose(Match m) =>
      Map<String, int>.from(m.state['chose'] as Map? ?? const {});
  static Map<String, String> said(Match m) =>
      Map<String, String>.from(m.state['said'] as Map? ?? const {});

  /// Whose argument each person voted for.
  static Map<String, String> votes(Match m) =>
      Map<String, String>.from(m.state['votes'] as Map? ?? const {});

  static void _needOpen(Match m) {
    if (m.isDone) throw const NotAllowed('This debate is over.');
  }

  static Match argue(Match m, String userId, int side, String text) {
    _needOpen(m);
    if (votes(m).containsValue(userId)) {
      throw const NotAllowed('People have voted for your argument already.');
    }
    return m.copyWith(
      players: {...m.players, userId}.toList(),
      state: {
        ...m.state,
        'chose': {...chose(m), userId: side},
        'said': {
          ...said(m),
          userId: text.length > maxLength ? text.substring(0, maxLength) : text,
        },
      },
    );
  }

  static Match vote(Match m, String userId, String forUser) {
    _needOpen(m);
    if (userId == forUser) {
      throw const NotAllowed('You can’t vote for yourself.');
    }
    if (!said(m).containsKey(forUser)) return m;
    final all = {...votes(m), userId: forUser};
    return m.copyWith(
      state: {...m.state, 'votes': all},
      scores: {
        for (final id in said(m).keys)
          id: all.values.where((v) => v == id).length * 2,
      },
    );
  }

  /// Votes for each side.
  static List<int> count(Match m) {
    final result = [0, 0];
    for (final id in votes(m).values) {
      result[chose(m)[id] ?? 0]++;
    }
    return result;
  }

  static Match end(Match m) => m.finish(Match.best(m.scores));

  /// Null if a sample person has nothing left to do.
  static Match? bot(Match m, String userId, Random random) {
    if (!said(m).containsKey(userId)) {
      final mine = chose(m)[m.startedBy];
      return argue(m, userId, mine == null ? random.nextInt(2) : 1 - mine,
          debateLines[random.nextInt(debateLines.length)]);
    }
    if (votes(m).containsKey(userId)) return null;
    final others = said(m).keys.where((id) => id != userId).toList();
    return others.isEmpty
        ? null
        : vote(m, userId, others[random.nextInt(others.length)]);
  }
}
