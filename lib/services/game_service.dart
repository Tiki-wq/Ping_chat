import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../daily_limit.dart';
import '../games/charades.dart';
import '../games/debate.dart';
import '../games/ludo.dart';
import '../games/match.dart';
import '../games/quiz.dart';
import '../games/whot.dart';
import '../models.dart';
import 'live_streams.dart';

/// Where the games of a chat are saved.
abstract class GameService {
  /// Starts a game and returns it. The caller sends the message about it.
  Future<Match> start(Conversation chat, PlayKind kind);

  /// Null if it is gone.
  Stream<Match?> watch(String chatId, String gameId);

  /// Games that were started after [since], newest first.
  Stream<List<Match>> since(String chatId, DateTime since);

  /// Does one move on the newest version of the game, so two people playing
  /// at once can't undo each other. Throws [NotAllowed] with a reason.
  Future<void> play(String chatId, String gameId, Match Function(Match) move);

  Stream<List<OwnQuestion>> ownQuestions(String chatId);
  Future<void> addQuestion(String chatId, OwnQuestion question);
  Future<void> removeQuestion(String chatId, OwnQuestion question);
}

class FirebaseGameService implements GameService {
  FirebaseGameService(this._myId, this._live);

  final String _myId;
  final LiveStreams _live;
  final _random = Random();

  DocumentReference<Map<String, dynamic>> _chat(String id) =>
      FirebaseFirestore.instance.collection('conversations').doc(id);

  CollectionReference<Map<String, dynamic>> _games(String chatId) =>
      _chat(chatId).collection('games');

  CollectionReference<Map<String, dynamic>> _questions(String chatId) =>
      _chat(chatId).collection('questions');

  static Match? _from(String id, Map<String, dynamic>? d) {
    final kind = PlayKind.byName(d?['kind']);
    if (d == null || kind == null) return null;
    try {
      return Match(
        id: id,
        kind: kind,
        startedBy: d['startedBy'] as String,
        // Missing for a moment, until the server has set it.
        createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        players: List<String>.from(d['players'] as List),
        status: MatchStatus.values.byName(d['status'] as String),
        turn: d['turn'] as String? ?? '',
        state: Map<String, dynamic>.from(d['state'] as Map),
        scores: {
          for (final e in (d['scores'] as Map).entries)
            e.key as String: (e.value as num).toInt(),
        },
        winners: List<String>.from(d['winners'] as List? ?? const []),
        movedAt: (d['updatedAt'] as Timestamp?)?.toDate(),
      );
    } catch (_) {
      return null; // Saved by something other than Ping.
    }
  }

  static Map<String, dynamic> _changing(Match m) => {
        'players': m.players,
        'status': m.status.name,
        'turn': m.turn,
        'state': m.state,
        'scores': m.scores,
        'winners': m.winners,
        'updatedAt': FieldValue.serverTimestamp(),
      };

  @override
  Future<Match> start(Conversation chat, PlayKind kind) async {
    var own = const <OwnQuestion>[];
    if (kind.hasQuestions) {
      try {
        own = _read(await _questions(chat.id)
            .limit(100)
            .get()
            .timeout(const Duration(seconds: 5)));
      } catch (_) {} // Plays with Ping's own questions.
    }
    final ref = _games(chat.id).doc();
    final match = Match.create(
        id: ref.id, kind: kind, startedBy: _myId, random: _random, own: own);
    await ref.set({
      'kind': kind.name,
      'startedBy': _myId,
      'createdAt': FieldValue.serverTimestamp(),
      ..._changing(match),
    }).timeout(const Duration(seconds: 15));
    return match;
  }

  @override
  Stream<Match?> watch(String chatId, String gameId) => _live
      .follow(() => _games(chatId).doc(gameId).snapshots())
      .map((doc) => _from(doc.id, doc.data()));

  @override
  Stream<List<Match>> since(String chatId, DateTime since) => _live
      .follow(() => _games(chatId)
          .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
          .orderBy('createdAt', descending: true)
          .limit(60)
          .snapshots())
      .map((s) => s.docs.map((d) => _from(d.id, d.data())).nonNulls.toList());

  @override
  Future<void> play(
      String chatId, String gameId, Match Function(Match) move) async {
    final ref = _games(chatId).doc(gameId);
    // Web wraps errors thrown inside a transaction, so this keeps ours.
    NotAllowed? refused;
    try {
      await FirebaseFirestore.instance.runTransaction((t) async {
        refused = null;
        final doc = await DailyLimit.noting(() => t.get(ref));
        final match = _from(doc.id, doc.data());
        if (match == null) {
          throw refused = const NotAllowed('This game is gone.');
        }
        final Match next;
        try {
          next = move(match);
        } on NotAllowed catch (e) {
          refused = e;
          rethrow;
        }
        if (!identical(next, match)) t.update(ref, _changing(next));
      }, timeout: const Duration(seconds: 15));
    } catch (_) {
      if (refused != null) throw refused!;
      throw NotAllowed(DailyLimit.isReached.value
          ? DailyLimit.message
          : 'That did not go through. Check your connection.');
    }
  }

  static List<OwnQuestion> _read(QuerySnapshot<Map<String, dynamic>> s) => [
        for (final doc in s.docs)
          if (PlayKind.byName(doc.data()['kind']) case final kind?)
            OwnQuestion(
              id: doc.id,
              kind: kind,
              text: '${doc.data()['text'] ?? ''}',
              options: [
                for (final o in doc.data()['options'] as List? ?? const [])
                  '$o',
              ],
              by: '${doc.data()['by'] ?? ''}',
            ),
      ];

  @override
  Stream<List<OwnQuestion>> ownQuestions(String chatId) =>
      _live.follow(() => _questions(chatId).limit(100).snapshots()).map(_read);

  @override
  Future<void> addQuestion(String chatId, OwnQuestion question) =>
      _questions(chatId).add({
        'kind': question.kind.name,
        'text': question.text,
        'options': question.options,
        'by': _myId,
        'at': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> removeQuestion(String chatId, OwnQuestion question) =>
      _questions(chatId).doc(question.id).delete();
}

/// Games kept in memory. The sample people play along by themselves.
class DemoGameService implements GameService {
  DemoGameService({int? seed}) : _random = Random(seed);

  static const _think = Duration(milliseconds: 1100);

  final Random _random;
  final _changes = StreamController<void>.broadcast();
  final Map<String, Map<String, Match>> _all = {};
  final Map<String, List<OwnQuestion>> _own = {};
  final Map<String, Conversation> _chats = {};
  final Map<String, Timer> _thinking = {};
  int _next = 0;

  Stream<T> _watch<T>(T Function() read) => Stream<T>.multi((controller) {
        controller.add(read());
        final sub = _changes.stream.listen((_) => controller.add(read()));
        controller.onCancel = sub.cancel;
      });

  @override
  Future<Match> start(Conversation chat, PlayKind kind) async {
    _chats[chat.id] = chat;
    final match = Match.create(
        id: 'g${_next++}',
        kind: kind,
        startedBy: 'me',
        random: _random,
        own: _own[chat.id] ?? const []);
    _put(chat.id, match);
    return match;
  }

  void _put(String chatId, Match match) {
    (_all[chatId] ??= {})[match.id] = match;
    _changes.add(null);
    _thinking[match.id]?.cancel();
    if (match.isDone) return;
    _thinking[match.id] = Timer(_think, () => _others(chatId, match));
  }

  /// One thing one of the others does now, if there is any.
  void _others(String chatId, Match m) {
    final chat = _chats[chatId]!;
    for (final id in chat.othersThan('me')) {
      if (_move(m, id, chat) case final next?) {
        _put(chatId, next);
        return;
      }
    }
  }

  Match? _move(Match m, String id, Conversation chat) {
    if (m.status == MatchStatus.waiting) {
      if (m.players.contains(id) || m.players.length >= m.kind.max) return null;
      final joined = m.join(id);
      return chat.isGroup ? joined : joined.begin(_random);
    }
    switch (m.kind) {
      case PlayKind.whot:
        return m.turn == id ? Whot.bot(m, id, _random) : null;
      case PlayKind.ludo:
        return m.turn == id ? Ludo.bot(m, id, _random) : null;
      case PlayKind.trivia || PlayKind.song:
        return Quiz.isFinished(m, id)
            ? null
            : Quiz.bot(m, id, _random, chat.members);
      case PlayKind.charades:
        return m.players.contains(id) ? Charades.bot(m, id, _random) : null;
      case PlayKind.debate:
        // Lets you go first.
        return Debate.said(m).isEmpty ? null : Debate.bot(m, id, _random);
    }
  }

  @override
  Stream<Match?> watch(String chatId, String gameId) =>
      _watch(() => _all[chatId]?[gameId]);

  @override
  Stream<List<Match>> since(String chatId, DateTime since) =>
      _watch(() => [...?_all[chatId]?.values.toList().reversed]);

  @override
  Future<void> play(
      String chatId, String gameId, Match Function(Match) move) async {
    final match = _all[chatId]?[gameId];
    if (match == null) throw const NotAllowed('This game is gone.');
    final next = move(match);
    if (!identical(next, match)) _put(chatId, next);
  }

  @override
  Stream<List<OwnQuestion>> ownQuestions(String chatId) =>
      _watch(() => [...?_own[chatId]]);

  @override
  Future<void> addQuestion(String chatId, OwnQuestion question) async {
    (_own[chatId] ??= []).add(OwnQuestion(
        id: 'q${_next++}',
        kind: question.kind,
        text: question.text,
        options: question.options,
        by: 'me'));
    _changes.add(null);
  }

  @override
  Future<void> removeQuestion(String chatId, OwnQuestion question) async {
    _own[chatId]?.removeWhere((q) => q.id == question.id);
    _changes.add(null);
  }
}
