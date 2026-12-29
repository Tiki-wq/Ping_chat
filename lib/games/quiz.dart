import 'dart:math';

import 'match.dart';
import 'questions.dart';

class QuizQuestion {
  const QuizQuestion(this.text, this.options, this.right);

  final String text;
  final List<String> options;
  final int right;
}

/// Naija trivia and Guess the song: the same questions for everyone, each at
/// their own pace.
abstract final class Quiz {
  static const length = 10;

  /// At most this many of your own questions, so that some stay a surprise.
  static const _own = 5;

  static Match setUp(Match m, Random random, List<OwnQuestion> own) {
    final bank = m.kind == PlayKind.song
        ? songQuestions(random)
        : [
            for (final (text, options) in triviaBank)
              OwnQuestion(kind: PlayKind.trivia, text: text, options: options),
          ];
    final chosen = [
      ...(own.where((q) => q.options.length >= 2).toList()..shuffle(random))
          .take(_own),
    ];
    chosen.addAll((bank..shuffle(random)).take(length - chosen.length));
    chosen.shuffle(random);
    return m.copyWith(state: {
      'questions': [
        for (final q in chosen) _mixed(q, random),
      ],
      'answers': <String, dynamic>{},
    });
  }

  static Map<String, dynamic> _mixed(OwnQuestion q, Random random) {
    final options = [...q.options]..shuffle(random);
    return {
      'text': q.text,
      'options': options,
      'right': options.indexOf(q.options.first),
    };
  }

  static List<QuizQuestion> questions(Match m) => [
        for (final q in m.state['questions'] as List? ?? const [])
          QuizQuestion(
              (q as Map)['text'] as String,
              (q['options'] as List).cast<String>(),
              (q['right'] as num).toInt()),
      ];

  static List<int> answers(Match m, String userId) =>
      ((m.state['answers'] as Map?)?[userId] as List? ?? const []).cast<int>();

  static bool isFinished(Match m, String userId) =>
      answers(m, userId).length >= questions(m).length;

  /// [everyone] is all the people in the chat. It ends after the last one.
  static Match answer(
      Match m, String userId, int option, List<String> everyone) {
    if (m.isDone) throw const NotAllowed('This quiz is over.');
    final all = questions(m);
    final mine = [...answers(m, userId), option];
    if (mine.length > all.length) return m;
    final right = [
      for (final (i, a) in mine.indexed)
        if (a == all[i].right) i,
    ].length;
    final next = m.copyWith(
      players: {...m.players, userId}.toList(),
      state: {
        ...m.state,
        'answers': {
          ...m.state['answers'] as Map<String, dynamic>,
          userId: mine
        },
      },
      scores: {...m.scores, userId: right},
    );
    return everyone.every((id) => isFinished(next, id)) ? end(next) : next;
  }

  static Match end(Match m) => m.finish(Match.best(m.scores));

  static Match bot(
      Match m, String userId, Random random, List<String> everyone) {
    final q = questions(m)[answers(m, userId).length];
    return answer(
        m,
        userId,
        random.nextInt(10) < 6 ? q.right : random.nextInt(q.options.length),
        everyone);
  }
}
