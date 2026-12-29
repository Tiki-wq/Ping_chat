import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/games/charades.dart';
import 'package:ping_chat/games/debate.dart';
import 'package:ping_chat/games/ludo.dart';
import 'package:ping_chat/games/match.dart';
import 'package:ping_chat/games/questions.dart';
import 'package:ping_chat/games/quiz.dart';
import 'package:ping_chat/games/whot.dart';

Match started(PlayKind kind, List<String> players, int seed,
    {List<OwnQuestion> own = const []}) {
  final random = Random(seed);
  var m = Match.create(
      id: 'x', kind: kind, startedBy: players.first, random: random, own: own);
  for (final id in players.skip(1)) {
    if (kind.hasLobby) m = m.join(id);
  }
  return m.begin(random);
}

/// Firestore takes no list straight inside another list, and only plain values.
void expectSaves(Object? value, {bool inList = false}) {
  switch (value) {
    case null || int() || String() || bool():
      break;
    case List():
      expect(inList, isFalse, reason: 'a list inside a list: $value');
      for (final v in value) {
        expectSaves(v, inList: true);
      }
    case Map():
      for (final e in value.entries) {
        expect(e.key, isA<String>());
        expect(e.key, isNotEmpty);
        expectSaves(e.value);
      }
    default:
      fail('$value can not be saved');
  }
}

void main() {
  for (final kind in PlayKind.values) {
    test('${kind.title} can be saved at every step', () {
      const people = ['a', 'b', 'c'];
      for (var seed = 0; seed < 5; seed++) {
        final random = Random(seed);
        var m = started(kind, people, seed, own: const [
          OwnQuestion(
              kind: PlayKind.trivia, text: 'Mine?', options: ['Yes', 'No']),
          OwnQuestion(
              kind: PlayKind.debate, text: 'Best?', options: ['This', 'That']),
          OwnQuestion(kind: PlayKind.charades, text: 'Mine'),
        ]);
        for (var i = 0; i < 80 && !m.isDone; i++) {
          expectSaves(m.state);
          final id = m.turn.isEmpty ? people[i % 3] : m.turn;
          m = switch (kind) {
            PlayKind.whot => Whot.bot(m, id, random),
            PlayKind.ludo => Ludo.bot(m, id, random),
            PlayKind.trivia ||
            PlayKind.song =>
              Quiz.isFinished(m, id) ? m : Quiz.bot(m, id, random, people),
            PlayKind.charades => Charades.bot(m, people[i % 3], random) ?? m,
            PlayKind.debate => Debate.bot(m, people[i % 3], random) ?? m,
          };
        }
        expectSaves(m.state);
        // A server document can be 1 MB.
        expect(m.state.toString().length, lessThan(60000));
      }
    });
  }

  test('a Whot deck has 54 cards, five of them Whot', () {
    final deck = Whot.deck();
    expect(deck.length, 54);
    expect(deck.where((c) => c == 'w20').length, 5);
  });

  test('Whot always ends, and never loses or copies a card', () {
    final deck = Whot.deck()..sort();
    for (var seed = 0; seed < 150; seed++) {
      final players = ['a', 'b', 'c', 'd', 'e'].take(2 + seed % 4).toList();
      final random = Random(seed);
      var m = started(PlayKind.whot, players, seed);
      final gone = <String>[];
      var moves = 0;
      while (!m.isDone) {
        final before = Whot.top(m);
        final who = m.turn;
        final held = Whot.hand(m, who).length;
        m = Whot.bot(m, who, random);
        if (Whot.top(m) != before || Whot.hand(m, who).length == held - 1) {
          gone.add(before);
        }
        expect(++moves, lessThan(500));
        final all = [
          for (final id in players) ...Whot.hand(m, id),
          ...(m.state['deck'] as List).cast<String>(),
          ...gone,
          Whot.top(m),
        ]..sort();
        expect(all, deck);
      }
      expect(m.winners, isNotEmpty);
      expect(m.scores[m.winners.first], 10);
      expect(m.scores.length, players.length);
    }
  });

  Match table(Map<String, List<String>> hands, String top,
          {List<String> deck = const ['c3', 'c4', 'c7', 't3', 't4', 't7']}) =>
      Match(
        id: 'x',
        kind: PlayKind.whot,
        startedBy: 'a',
        createdAt: DateTime.now(),
        players: hands.keys.toList(),
        status: MatchStatus.playing,
        turn: 'a',
        state: {
          'hands': hands,
          'deck': deck,
          'top': top,
          'asked': '',
          'owed': 0
        },
      );

  test('the special Whot cards do what they say', () {
    Match three(String card) => table({
          'a': [card, 'c10'],
          'b': ['c2', 's5', 'x3'],
          'c': ['r7', 'r4'],
        }, '${card[0]}11');
    // Hold on: play again.
    expect(Whot.play(three('c1'), 'a', 'c1').turn, 'a');
    // Suspension: the next one is left out.
    expect(Whot.play(three('c8'), 'a', 'c8').turn, 'c');
    // General market: everyone else picks one.
    final market = Whot.play(three('c14'), 'a', 'c14');
    expect(market.turn, 'a');
    expect(Whot.hand(market, 'b').length, 4);
    expect(Whot.hand(market, 'c').length, 3);
    // Pick two, answered with another two, makes four.
    var m = Whot.play(three('t2'), 'a', 't2');
    expect(Whot.owed(m), 2);
    expect(() => Whot.play(m, 'b', 'x3'), throwsA(isA<NotAllowed>()));
    m = Whot.play(m, 'b', 'c2');
    expect(Whot.owed(m), 4);
    m = Whot.pick(m, 'c');
    expect(Whot.hand(m, 'c').length, 6);
    expect(Whot.owed(m), 0);
    expect(m.turn, 'a');
  });

  test('a Whot asks for a shape', () {
    var m = table({
      'a': ['w20', 'c10'],
      'b': ['r3', 'c5'],
    }, 't11');
    expect(() => Whot.play(m, 'a', 'w20'), throwsA(isA<NotAllowed>()));
    m = Whot.play(m, 'a', 'w20', ask: 'r');
    expect(Whot.canPlay(m, 'c5'), isFalse);
    expect(Whot.canPlay(m, 'r3'), isTrue);
    expect(() => Whot.play(m, 'a', 'c10'), throwsA(isA<NotAllowed>()));
  });

  test('an empty market is counted, with stars double', () {
    expect(Whot.worth(['r5', 'c3']), 13);
    final m = Whot.pick(
        table(
            {
              'a': ['r7'],
              'b': ['c10'],
            },
            's11',
            deck: ['c1']),
        'a');
    expect(m.isDone, isTrue);
    expect(m.winners, ['b']); // 10 against 14 + 1.
  });

  test('Ludo always ends with four pieces home', () {
    for (var seed = 0; seed < 60; seed++) {
      final players = ['a', 'b', 'c', 'd'].take(2 + seed % 3).toList();
      final random = Random(seed);
      var m = started(PlayKind.ludo, players, seed);
      var moves = 0;
      while (!m.isDone) {
        m = Ludo.bot(m, m.turn, random);
        expect(++moves, lessThan(8000));
        for (final id in players) {
          expect(Ludo.pieces(m, id).every((p) => p >= -1 && p <= Ludo.home),
              isTrue);
        }
      }
      expect(Ludo.pieces(m, m.winners.single), List.filled(4, Ludo.home));
    }
  });

  test('landing on somebody sends them back, but not on a safe square', () {
    Match at(int mine, int theirs, int dice) {
      final m = started(PlayKind.ludo, ['a', 'b'], 1);
      return m.copyWith(state: {
        ...m.state,
        'dice': dice,
        'pieces': {
          'a': [mine, -1, -1, -1],
          'b': [theirs, -1, -1, -1],
        },
      });
    }

    // b starts on the opposite side, 26 squares on.
    var m = Ludo.move(at(1, 29, 2), 'a', 0);
    expect(Ludo.pieces(m, 'b').first, -1);
    expect(m.turn, 'a', reason: 'another roll for sending somebody back');
    m = Ludo.move(at(6, 34, 2), 'a', 0);
    expect(Ludo.pieces(m, 'b').first, 34);
    expect(m.turn, 'b');
    // Home needs the exact number.
    expect(Ludo.canMove(at(54, -1, 3), 'a', 0), isFalse);
    expect(Ludo.canMove(at(54, -1, 2), 'a', 0), isTrue);
  });

  test('the question banks are sound', () {
    for (final (text, options) in triviaBank) {
      expect(options.length, 4, reason: text);
      expect(options.toSet().length, 4, reason: text);
    }
    expect(triviaBank.map((q) => q.$1).toSet().length, triviaBank.length);
    for (var seed = 0; seed < 40; seed++) {
      for (final q in songQuestions(Random(seed))) {
        expect(q.options.toSet().length, 4, reason: q.text);
      }
    }
    for (final clues in charadesBank.entries) {
      final word = clues.key.toLowerCase();
      for (final clue in clues.value) {
        expect(
            clue.toLowerCase().split(RegExp('[^a-z]+')).contains(word), isFalse,
            reason: '$word gives itself away');
      }
    }
  });

  test('a quiz counts right answers and ends after the last person', () {
    var m = started(PlayKind.trivia, ['a'], 3);
    const everyone = ['a', 'b'];
    final all = Quiz.questions(m);
    expect(all.length, Quiz.length);
    for (final (i, q) in all.indexed) {
      m = Quiz.answer(m, 'a', i < 7 ? q.right : (q.right + 1) % 4, everyone);
    }
    expect(m.scores['a'], 7);
    expect(m.isDone, isFalse);
    for (final q in all) {
      m = Quiz.answer(m, 'b', q.right, everyone);
    }
    expect(m.isDone, isTrue);
    expect(m.winners, ['b']);
  });

  test('your own questions are mixed in', () {
    final m = started(PlayKind.trivia, ['a'], 3,
        own: const [
          OwnQuestion(
              kind: PlayKind.trivia, text: 'Mine?', options: ['Yes', 'No']),
          OwnQuestion(kind: PlayKind.charades, text: 'Not here'),
        ]);
    final mine = Quiz.questions(m).singleWhere((q) => q.text == 'Mine?');
    expect(mine.options[mine.right], 'Yes');
    expect(Quiz.questions(m).length, Quiz.length);
  });

  test('charades gives points to both, and forgives a small slip', () {
    var m = started(PlayKind.charades, ['a', 'b'], 5,
        own: const [
          OwnQuestion(kind: PlayKind.charades, text: 'Pepper soup'),
        ]);
    expect(Charades.word(m), 'Pepper soup');
    expect(() => Charades.say(m, 'a', 'hot soup!'), throwsA(isA<NotAllowed>()));
    m = Charades.say(m, 'a', 'E hot well well');
    m = Charades.say(m, 'b', 'suya');
    expect(m.turn, 'a');
    m = Charades.say(m, 'b', 'peper soup');
    expect(m.scores, {'a': 1, 'b': 2});
    expect(m.turn, 'b');
    for (var i = 0; i < 3; i++) {
      m = Charades.skip(m, m.turn);
    }
    expect(m.isDone, isTrue);
    expect(m.winners, ['b']);
    expect(Charades.isRight('danfo', 'Danfo'), isTrue);
    expect(Charades.isRight('keki', 'Keke'), isFalse);
  });

  test('a debate counts votes, but none for yourself', () {
    var m = started(PlayKind.debate, ['a'], 2);
    m = Debate.argue(m, 'a', 0, 'Because');
    m = Debate.argue(m, 'b', 1, 'No way');
    expect(() => Debate.vote(m, 'a', 'a'), throwsA(isA<NotAllowed>()));
    m = Debate.vote(m, 'a', 'b');
    m = Debate.vote(m, 'c', 'b');
    expect(Debate.count(m), [0, 2]);
    m = Debate.end(m);
    expect(m.winners, ['b']);
    expect(m.scores['b'], 4);
  });

  test('leaving hands the game to the last one, or passes the turn', () {
    final two = started(PlayKind.whot, ['a', 'b'], 1).leave('a');
    expect(two.isDone, isTrue);
    expect(two.winners, ['b']);
    for (final kind in [PlayKind.whot, PlayKind.ludo, PlayKind.charades]) {
      final m = started(kind, ['a', 'b', 'c'], 1);
      final left = m.leave(m.turn);
      expect(left.players.length, 2);
      expect(left.players, contains(left.turn));
      expect(left.isDone, isFalse);
    }
  });

  test('a turn can be passed only after a minute', () {
    final m = started(PlayKind.ludo, ['a', 'b'], 1);
    expect(identical(m.passTurn(), m), isTrue);
    final old = Match(
        id: m.id,
        kind: m.kind,
        startedBy: 'a',
        createdAt: m.createdAt,
        players: m.players,
        status: m.status,
        turn: m.turn,
        state: m.state,
        movedAt: DateTime.now().subtract(const Duration(minutes: 2)));
    expect(old.passTurn().turn, 'b');
  });

  test('the leaderboard adds up a week that starts on Monday', () {
    Match won(String id) => Match(
        id: 'x',
        kind: PlayKind.whot,
        startedBy: 'a',
        createdAt: DateTime.now(),
        scores: {'a': 2, 'b': 2, id: 10});
    expect(leaderboard([won('a'), won('b'), won('b')]), [('b', 22), ('a', 14)]);
    expect(weekStart(DateTime(2026, 12, 31, 15)), DateTime(2026, 12, 28));
    expect(weekStart(DateTime(2027, 1, 3)), DateTime(2026, 12, 28));
  });
}
