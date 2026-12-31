import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../games/match.dart';
import '../games/quiz.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/emoji_text.dart';
import '../widgets/games/game_art.dart';
import '../widgets/games/ludo_view.dart';
import '../widgets/games/play_parts.dart';
import '../widgets/games/quiz_view.dart';
import '../widgets/games/talk_views.dart';
import '../widgets/games/whot_view.dart';
import '../widgets/games/words_view.dart';
import '../widgets/menu.dart';
import 'story_screens.dart';

void openPlay(BuildContext context, ChatService service, Conversation chat,
    PlayInfo play) {
  Navigator.of(context).push(CupertinoPageRoute<void>(
    builder: (_) =>
        PlayScreen(service: service, conversation: chat, play: play),
  ));
}

/// Starts a game, tells the chat about it and returns it. Shows why if it
/// can't.
Future<PlayInfo?> startPlay(BuildContext context, ChatService service,
    Conversation chat, PlayKind kind) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final match = await service.games.start(chat, kind);
    final play = PlayInfo(id: match.id, kind: kind);
    await service
        .sendMessage(chat, Draft(play: play))
        // Without a connection it is sent later.
        .timeout(const Duration(seconds: 8), onTimeout: () {});
    return play;
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('The game could not start. Please try again.')));
    return null;
  }
}

/// One game, from the first seat to the last point.
class PlayScreen extends StatefulWidget {
  const PlayScreen({
    super.key,
    required this.service,
    required this.conversation,
    required this.play,
  });

  final ChatService service;
  final Conversation conversation;
  final PlayInfo play;

  @override
  State<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends State<PlayScreen> {
  static final _random = Random();

  late final Stream<Match?> _stream =
      widget.service.games.watch(widget.conversation.id, widget.play.id);
  late final String _myId = widget.service.me!.id;
  bool _busy = false;

  /// Shows "pass their turn" once somebody is away too long.
  late final Timer _clock = Timer.periodic(const Duration(seconds: 10), (_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _clock;
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  Conversation get _chat => widget.conversation;
  PlayKind get _kind => widget.play.kind;

  Future<bool> _move(Match Function(Match) move) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.service.games.play(_chat.id, widget.play.id, move);
      return true;
    } catch (e) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
            content: Text(e is NotAllowed
                ? e.message
                : 'That did not go through. Please try again.')));
      return false;
    }
  }

  Future<void> _join() => _move((m) {
        final joined = m.join(_myId);
        // Two people need no more waiting.
        return _chat.isGroup ? joined : joined.begin(_random);
      });

  Future<void> _again() async {
    if (_busy) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final play = await startPlay(context, widget.service, _chat, _kind);
    if (!mounted) return;
    setState(() => _busy = false);
    if (play == null) return;
    navigator.pushReplacement(CupertinoPageRoute<void>(
      builder: (_) =>
          PlayScreen(service: widget.service, conversation: _chat, play: play),
    ));
  }

  Future<void> _leave(Match m) async {
    final navigator = Navigator.of(context);
    final sure = await confirm(context,
        title: 'Leave this game?',
        text: m.players.length == 2 && m.status == MatchStatus.playing
            ? 'The other player wins then.'
            : 'The others can go on without you.',
        action: 'Leave');
    if (sure && await _move((m) => m.leave(_myId))) navigator.pop();
  }

  Future<void> _share(Match m) async {
    final navigator = Navigator.of(context);
    final won = m.winners.contains(_myId);
    final points = m.scores[_myId] ?? 0;
    final text = switch (_kind) {
      PlayKind.trivia ||
      PlayKind.song =>
        '${_kind.emoji} I got $points of ${Quiz.questions(m).length} in '
            '${_kind.title}. Beat that!',
      _ => won
          ? '🏆 I just won ${_kind.title} on Ping. Who wants to play?'
          : '${_kind.emoji} Just played ${_kind.title} on Ping. '
              'Who wants to play?',
    };
    var chats = <Conversation>[_chat];
    try {
      chats = await widget.service
          .conversations()
          .first
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
    navigator.push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) =>
          NewStoryScreen(service: widget.service, chats: chats, text: text),
    ));
  }

  GameTable _table(Match m) => GameTable(
        match: m,
        myId: _myId,
        fullName: _chat.nameOf,
        move: _move,
        everyone: _chat.members,
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return StreamBuilder<Match?>(
      stream: _stream,
      builder: (context, snapshot) {
        final m = snapshot.data;
        final canLeave = m != null &&
            !m.isDone &&
            _kind.hasLobby &&
            m.players.contains(_myId);
        return Scaffold(
          appBar: AppBar(
            backgroundColor: colors.background,
            surfaceTintColor: Colors.transparent,
            centerTitle: true,
            leading: IconButton(
              tooltip: 'Back',
              icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: EmojiText('${_kind.emoji} ${_kind.title}',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: colors.text)),
            actions: [
              if (canLeave)
                TextButton(
                  onPressed: () => _leave(m),
                  child: const Text('Leave',
                      style: TextStyle(fontSize: 16, color: AppColors.danger)),
                ),
              const SizedBox(width: 6),
            ],
          ),
          body: m == null
              ? Center(
                  child: snapshot.connectionState == ConnectionState.waiting
                      ? const CupertinoActivityIndicator()
                      : Text('This game is not available.',
                          style:
                              TextStyle(fontSize: 16, color: colors.secondary)),
                )
              : SafeArea(
                  top: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: ListView(
                        children: m.status == MatchStatus.waiting
                            ? [_lobby(colors, m)]
                            : [
                                if (m.isDone) _end(colors, m),
                                _body(_table(m)),
                                if (m.isStuck && m.turn != _myId) _pass(m),
                                if (!m.isDone &&
                                    m.startedBy == _myId &&
                                    (_kind == PlayKind.trivia ||
                                        _kind == PlayKind.song) &&
                                    Quiz.isFinished(m, _myId))
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 0, 16, 20),
                                    child: BigButton('End the quiz now',
                                        quiet: true,
                                        onTap: () => _move(Quiz.end)),
                                  ),
                              ],
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _pass(Match m) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: BigButton('Pass ${_table(m).name(m.turn)}’s turn',
            quiet: true, onTap: () => _move((m) => m.passTurn())),
      );

  Widget _body(GameTable table) => switch (_kind) {
        PlayKind.whot => WhotView(table),
        PlayKind.ludo => LudoView(table),
        PlayKind.trivia || PlayKind.song => QuizView(table),
        PlayKind.charades => CharadesView(table),
        PlayKind.words => WordsView(table),
      };

  Widget _lobby(AppColors colors, Match m) {
    final table = _table(m);
    final isIn = table.isPlaying;
    final isReady = m.players.length >= _kind.min;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 10),
              decoration: BoxDecoration(
                  color: GameLook.of(context, _kind).ground,
                  borderRadius: BorderRadius.circular(30)),
              child: GameArt(_kind, width: 170),
            ),
          ),
          const SizedBox(height: 16),
          Text(_kind.about,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16.5, color: colors.text)),
          const SizedBox(height: 22),
          for (final id in m.players)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Avatar(name: _chat.nameOf(id), size: 42, userId: id),
                  const SizedBox(width: 12),
                  Expanded(
                    child: EmojiText(table.name(id),
                        style: TextStyle(fontSize: 17, color: colors.text)),
                  ),
                  Icon(CupertinoIcons.checkmark_circle_fill,
                      color: colors.tint, semanticLabel: 'Ready'),
                ],
              ),
            ),
          const SizedBox(height: 10),
          News(isReady
              ? 'Up to ${min(_kind.max, _chat.members.length)} can play.'
              : 'Waiting for somebody to join…'),
          const SizedBox(height: 12),
          if (!isIn)
            BigButton('Join',
                onTap: m.players.length < _kind.max ? _join : null)
          else
            BigButton('Start',
                onTap: isReady ? () => _move((m) => m.begin(_random)) : null),
        ],
      ),
    );
  }

  Widget _end(AppColors colors, Match m) {
    final table = _table(m);
    final names = m.winners.map(table.name).toList();
    final text = names.isEmpty
        ? 'Game over'
        : names.length == 1 && m.winners.first == _myId
            ? 'You win!'
            : names.length == 1
                ? '${names.first} wins!'
                : '${names.sublist(0, names.length - 1).join(', ')} and '
                    '${names.last} win!';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EmojiText(names.isEmpty ? _kind.emoji : '🏆',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 58)),
          EmojiText(text,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: colors.text)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                  child: BigButton('Play again', onTap: _busy ? null : _again)),
              if (m.players.contains(_myId)) ...[
                const SizedBox(width: 10),
                Expanded(
                    child: BigButton('Share to story',
                        quiet: true, onTap: () => _share(m))),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
