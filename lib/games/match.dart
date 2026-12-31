import 'dart:math';

import 'charades.dart';
import 'ludo.dart';
import 'quiz.dart';
import 'whot.dart';
import 'words.dart';

/// The games you can play in a chat.
enum PlayKind {
  whot('Whot', '🃏', 'Match the shape or the number. First to finish wins.', 2,
      5),
  ludo('Ludo', '🎲', 'Race your four pieces home.', 2, 4),
  trivia('Naija trivia', '🇳🇬', 'Ten questions about home.', 1, 50),
  song('Guess the song', '🎧', 'Afrobeats hits, told in emojis.', 1, 50),
  charades('Pidgin charades', '🎭', 'Describe it. They guess it.', 2, 12),
  words(
      'Word tiles', '🔤', 'Cross words on the board. Most points wins.', 2, 4);

  const PlayKind(this.title, this.emoji, this.about, this.min, this.max);

  final String title;
  final String emoji;
  final String about;
  final int min;
  final int max;

  /// People sit down before these start. The others are open to everyone in
  /// the chat from the start, each at their own pace.
  bool get hasLobby =>
      this == whot || this == ludo || this == charades || this == words;

  /// Takes your own questions.
  bool get hasQuestions => this == trivia || this == charades;

  static PlayKind? byName(Object? name) =>
      values.where((k) => k.name == name).firstOrNull;
}

enum MatchStatus { waiting, playing, done }

/// What a message knows about its game. The game itself is saved apart.
class PlayInfo {
  const PlayInfo({required this.id, required this.kind});

  final String id;
  final PlayKind kind;
}

/// A question, word or topic that people added themselves.
class OwnQuestion {
  const OwnQuestion({
    required this.kind,
    required this.text,
    this.options = const [],
    this.by = '',
    this.id = '',
  });

  final String id;
  final PlayKind kind;
  final String text;

  /// The answers. The first one is right.
  final List<String> options;
  final String by;
}

/// A move that is not allowed, with a reason the player can read.
class NotAllowed implements Exception {
  const NotAllowed(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One game: who plays, whose turn it is and everything on the table. It never
/// changes; a move makes a new one.
class Match {
  const Match({
    required this.id,
    required this.kind,
    required this.startedBy,
    required this.createdAt,
    this.players = const [],
    this.status = MatchStatus.waiting,
    this.turn = '',
    this.state = const {},
    this.scores = const {},
    this.winners = const [],
    this.movedAt,
  });

  final String id;
  final PlayKind kind;
  final String startedBy;
  final DateTime createdAt;
  final List<String> players;
  final MatchStatus status;

  /// Whose turn it is, or nobody's.
  final String turn;

  /// Only words, numbers, and lists and maps of them, to save it as it is.
  final Map<String, dynamic> state;

  /// Points for the leaderboard of the week.
  final Map<String, int> scores;
  final List<String> winners;

  /// When the last move was.
  final DateTime? movedAt;

  /// Words take longer to think about.
  static Duration patienceOf(PlayKind kind) => kind == PlayKind.words
      ? const Duration(minutes: 5)
      : const Duration(seconds: 60);

  /// Where one person moves at a time.
  static bool hasTurns(PlayKind kind) =>
      kind == PlayKind.whot || kind == PlayKind.ludo || kind == PlayKind.words;

  /// True if the player whose turn it is has been away for a while, so
  /// somebody else may pass their turn.
  bool get isStuck =>
      status == MatchStatus.playing &&
      hasTurns(kind) &&
      movedAt != null &&
      DateTime.now().difference(movedAt!) > patienceOf(kind);

  /// Goes to market for them, or lets them miss their roll.
  Match passTurn() => !isStuck
      ? this
      : switch (kind) {
          PlayKind.whot => Whot.pick(this, turn),
          PlayKind.words => Words.pass(this, turn),
          _ => Ludo.miss(this),
        };

  bool get isDone => status == MatchStatus.done;

  Match copyWith({
    List<String>? players,
    MatchStatus? status,
    String? turn,
    Map<String, dynamic>? state,
    Map<String, int>? scores,
    List<String>? winners,
  }) =>
      Match(
        id: id,
        kind: kind,
        startedBy: startedBy,
        createdAt: createdAt,
        players: players ?? this.players,
        status: status ?? this.status,
        turn: turn ?? this.turn,
        state: state ?? this.state,
        scores: scores ?? this.scores,
        winners: winners ?? this.winners,
        movedAt: DateTime.now(),
      );

  /// A new game, before anybody else joined.
  static Match create({
    required String id,
    required PlayKind kind,
    required String startedBy,
    required Random random,
    List<OwnQuestion> own = const [],
  }) {
    final match = Match(
      id: id,
      kind: kind,
      startedBy: startedBy,
      createdAt: DateTime.now(),
      players: [startedBy],
      status: kind.hasLobby ? MatchStatus.waiting : MatchStatus.playing,
    );
    final mine = own.where((q) => q.kind == kind).toList();
    return switch (kind) {
      PlayKind.trivia || PlayKind.song => Quiz.setUp(match, random, mine),
      PlayKind.charades => Charades.setUp(match, random, mine),
      _ => match,
    };
  }

  Match join(String userId) {
    if (players.contains(userId)) return this;
    if (status != MatchStatus.waiting) {
      throw const NotAllowed('This game has started already.');
    }
    if (players.length >= kind.max) {
      throw const NotAllowed('This game is full.');
    }
    return copyWith(players: [...players, userId]);
  }

  Match begin(Random random) {
    if (status != MatchStatus.waiting) return this;
    if (players.length < kind.min) {
      throw const NotAllowed('Somebody else has to join first.');
    }
    final started = copyWith(status: MatchStatus.playing);
    return switch (kind) {
      PlayKind.whot => Whot.begin(started, random),
      PlayKind.ludo => Ludo.begin(started),
      PlayKind.charades => Charades.begin(started),
      PlayKind.words => Words.begin(started, random),
      _ => started,
    };
  }

  /// Somebody gives up their seat.
  Match leave(String userId) {
    if (!players.contains(userId) || isDone) return this;
    final left = players.where((id) => id != userId).toList();
    if (status == MatchStatus.waiting) {
      return copyWith(
          players: left, status: left.isEmpty ? MatchStatus.done : status);
    }
    if (left.length < 2) return copyWith(players: left).finish(left);
    final next = turn == userId ? after(userId) : turn;
    final rest = copyWith(players: left, turn: next);
    return switch (kind) {
      PlayKind.whot => Whot.left(rest, userId),
      PlayKind.words => Words.leave(rest, userId),
      PlayKind.ludo => Ludo.left(rest, userId, wasTurn: turn == userId),
      PlayKind.charades => Charades.left(rest, userId, wasTurn: turn == userId),
      _ => rest,
    };
  }

  /// Who comes after somebody, some steps on.
  String after(String userId, [int steps = 1]) =>
      players[(players.indexOf(userId) + steps) % players.length];

  /// Ends it. Winning a game with turns is worth 10 points, playing it 2.
  Match finish(List<String> winners) => copyWith(
        status: MatchStatus.done,
        turn: '',
        winners: winners,
        scores: hasTurns(kind)
            ? {
                for (final id in {...players, ...winners})
                  id: winners.contains(id) ? 10 : 2,
              }
            : null,
      );

  /// Everyone with the most points, if anybody has any.
  static List<String> best(Map<String, int> scores) {
    final top = scores.values.fold(0, max);
    return top == 0
        ? const []
        : [
            for (final e in scores.entries)
              if (e.value == top) e.key,
          ];
  }

  void needTurn(String userId) {
    if (status != MatchStatus.playing) {
      throw const NotAllowed('This game is over.');
    }
    if (turn != userId) throw const NotAllowed('It is not your turn.');
  }
}

/// Everyone's points from some games, most first.
List<(String userId, int points)> leaderboard(Iterable<Match> matches) {
  final points = <String, int>{};
  for (final match in matches) {
    for (final entry in match.scores.entries) {
      if (entry.value > 0) {
        points[entry.key] = (points[entry.key] ?? 0) + entry.value;
      }
    }
  }
  return [for (final e in points.entries) (e.key, e.value)]
    ..sort((a, b) => b.$2.compareTo(a.$2));
}

/// Monday morning.
DateTime weekStart(DateTime now) =>
    DateTime(now.year, now.month, now.day - (now.weekday - 1));
