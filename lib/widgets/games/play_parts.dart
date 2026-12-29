import 'package:flutter/material.dart';

import '../../games/match.dart';
import '../../theme.dart';
import '../avatar.dart';
import '../emoji_text.dart';

/// Everything the table of a game needs.
class GameTable {
  const GameTable({
    required this.match,
    required this.myId,
    required this.fullName,
    required this.move,
    required this.everyone,
  });

  final Match match;
  final String myId;
  final String Function(String userId) fullName;

  /// Everybody in the chat.
  final List<String> everyone;

  /// Does a move, and says why if it is not allowed. False then.
  final Future<bool> Function(Match Function(Match) move) move;

  bool get isPlaying => match.players.contains(myId);
  bool get isMyTurn => match.turn == myId && !match.isDone;

  String name(String userId) =>
      userId == myId ? 'You' : fullName(userId).split(' ').first;

  /// "Amina said hold on".
  String tell((String, String) news) =>
      news.$1.isEmpty ? news.$2 : '${name(news.$1)} ${news.$2}';
}

/// Somebody at the table, with a ring when it is their turn.
class Seat extends StatelessWidget {
  const Seat({
    super.key,
    required this.table,
    required this.userId,
    required this.detail,
    this.color,
  });

  final GameTable table;
  final String userId;
  final String detail;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isTurn = table.match.turn == userId;
    return Semantics(
      label: '${table.name(userId)}, $detail${isTurn ? ', their turn' : ''}',
      excludeSemantics: true,
      child: SizedBox(
        width: 74,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                    width: 3,
                    color: isTurn
                        ? color ?? AppColors.accent
                        : (color ?? colors.divider).withAlpha(90)),
              ),
              child: Avatar(
                  name: table.fullName(userId), size: 42, userId: userId),
            ),
            const SizedBox(height: 4),
            EmojiText(table.name(userId),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isTurn ? FontWeight.w700 : FontWeight.w500,
                    color: colors.text)),
            Text(detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: colors.secondary)),
          ],
        ),
      ),
    );
  }
}

/// The line that says what just happened.
class News extends StatelessWidget {
  const News(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: EmojiText(text,
              key: ValueKey(text),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15.5, color: colors.secondary)),
        ),
      ),
    );
  }
}

/// Everyone's points, most first.
class ScoreList extends StatelessWidget {
  const ScoreList({
    super.key,
    required this.scores,
    required this.name,
    this.fullName,
    this.note,
  });

  final List<(String, int)> scores;
  final String Function(String userId) name;
  final String Function(String userId)? fullName;

  /// Extra words behind somebody's points.
  final String Function(String userId)? note;

  static const _medals = ['🥇', '🥈', '🥉'];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      children: [
        for (final (i, (id, points)) in scores.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  // The same points share a place.
                  child: _place(colors, i, points),
                ),
                Avatar(name: (fullName ?? name)(id), size: 36, userId: id),
                const SizedBox(width: 12),
                Expanded(
                  child: EmojiText(name(id),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16.5, color: colors.text)),
                ),
                Text('$points${note?.call(id) ?? ''}',
                    style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: colors.text)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _place(AppColors colors, int i, int points) {
    final place = scores.indexWhere((s) => s.$2 == points);
    return place < _medals.length
        ? EmojiText(_medals[place], style: const TextStyle(fontSize: 20))
        : Text('${place + 1}',
            style: TextStyle(fontSize: 15, color: colors.secondary));
  }
}
