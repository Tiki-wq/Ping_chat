import 'package:flutter/material.dart';

import '../../games/match.dart';
import '../../games/quiz.dart';
import '../../games_open.dart';
import '../emoji_text.dart';
import '../motion.dart';
import 'game_art.dart';

/// A game inside a chat. It follows the game, so it always says how it stands.
class PlayCard extends StatefulWidget {
  const PlayCard({
    super.key,
    required this.play,
    required this.watch,
    required this.myId,
    required this.nameOf,
    required this.onOpen,
  });

  final PlayInfo play;
  final Stream<Match?> Function() watch;
  final String myId;
  final String Function(String userId) nameOf;
  final VoidCallback onOpen;

  @override
  State<PlayCard> createState() => _PlayCardState();
}

class _PlayCardState extends State<PlayCard> {
  late final Stream<Match?> _stream =
      gamesAreOpen ? widget.watch() : const Stream.empty();

  (String, String) _words(Match? m) {
    if (!gamesAreOpen) return (widget.play.kind.about, 'Coming soon');
    if (m == null) return (widget.play.kind.about, 'Open');
    final isIn = m.players.contains(widget.myId);
    if (m.isDone) {
      if (m.winners.isEmpty) return ('Game over', 'See the result');
      final names = m.winners.map(widget.nameOf).join(', ');
      return (
        m.winners.length == 1 && m.winners.first == widget.myId
            ? '🏆 You won'
            : '🏆 $names won',
        'See the result'
      );
    }
    if (m.status == MatchStatus.waiting) {
      return (
        m.players.length == 1
            ? '${widget.nameOf(m.players.first)} '
                '${m.players.first == widget.myId ? 'are' : 'is'} waiting for '
                'players'
            : '${m.players.length} people have joined',
        isIn ? 'Open' : 'Join'
      );
    }
    if (m.kind == PlayKind.trivia || m.kind == PlayKind.song) {
      final done = Quiz.isFinished(m, widget.myId);
      return (
        done
            ? 'You got ${m.scores[widget.myId] ?? 0} of '
                '${Quiz.questions(m).length}'
            : m.kind.about,
        done ? 'See the scores' : 'Play'
      );
    }
    if (m.kind == PlayKind.debate) return (m.state['topic'] as String, 'Open');
    if (m.turn == widget.myId) return ('It’s your turn', 'Play');
    return ('${widget.nameOf(m.turn)}’s turn', isIn ? 'Open' : 'Watch');
  }

  /// [isCall] when it waits for you.
  Widget _pieces(GameLook look, String text, String action,
      {required bool isCall}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 236,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
      decoration: BoxDecoration(
          color: look.ground, borderRadius: BorderRadius.circular(26)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: GameArt(widget.play.kind)),
          Text(widget.play.kind.title,
              style: TextStyle(
                  fontSize: 19, fontWeight: FontWeight.w800, color: look.ink)),
          const SizedBox(height: 2),
          EmojiText(text,
              style: TextStyle(fontSize: 15, height: 1.3, color: look.ink)),
          const SizedBox(height: 12),
          Pressable(
            onTap: gamesAreOpen ? widget.onOpen : null,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: isCall
                      ? look.button
                      : isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.white,
                  borderRadius: BorderRadius.circular(15)),
              child: Text(action,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: isCall ? Colors.white : look.ink)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Match?>(
      stream: _stream,
      builder: (context, snapshot) {
        final m = snapshot.data;
        final (text, action) = _words(m);
        return _pieces(GameLook.of(context, widget.play.kind), text, action,
            isCall: m?.turn == widget.myId ||
                action == 'Join' ||
                action == 'Play' ||
                (m?.kind == PlayKind.debate && !m!.isDone));
      },
    );
  }
}
