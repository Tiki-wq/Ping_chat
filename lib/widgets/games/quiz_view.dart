import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../games/match.dart';
import '../../games/quiz.dart';
import '../../theme.dart';
import '../emoji_text.dart';
import '../motion.dart';
import 'play_parts.dart';

class QuizView extends StatefulWidget {
  const QuizView(this.table, {super.key});

  final GameTable table;

  @override
  State<QuizView> createState() => _QuizViewState();
}

class _QuizViewState extends State<QuizView> {
  /// The question just answered stays a moment, to show what was right.
  (int question, int option)? _answered;
  Timer? _next;

  GameTable get table => widget.table;

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  Future<void> _answer(int question, int option) async {
    if (_answered != null) return;
    setState(() => _answered = (question, option));
    final worked = await table.move((m) =>
        // Tapped twice, or answered on another phone too.
        Quiz.answers(m, table.myId).length != question
            ? m
            : Quiz.answer(m, table.myId, option, table.everyone));
    if (!mounted) return;
    if (!worked) {
      setState(() => _answered = null);
      return;
    }
    _next = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) setState(() => _answered = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = table.match;
    final all = Quiz.questions(m);
    final at = _answered?.$1 ?? Quiz.answers(m, table.myId).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: at < all.length && (!m.isDone || _answered != null)
          ? _question(all[at], at, all.length)
          : _results(all),
    );
  }

  Widget _question(QuizQuestion q, int at, int count) {
    final colors = AppColors.of(context);
    final picked = _answered?.$2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < count; i++)
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 5,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: i <= at ? AppColors.accent : colors.field,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text('Question ${at + 1} of $count',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, color: colors.secondary)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 26, 18, 26),
          decoration: BoxDecoration(
              color: colors.field, borderRadius: BorderRadius.circular(24)),
          child: EmojiText(q.text,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 21,
                  height: 1.45,
                  fontWeight: FontWeight.w700,
                  color: colors.text)),
        ),
        const SizedBox(height: 16),
        for (final (i, option) in q.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Pressable(
              onTap: picked == null ? () => _answer(at, i) : null,
              child: _option(colors, option,
                  isRight: picked != null && i == q.right,
                  isWrong: picked == i && i != q.right),
            ),
          ),
      ],
    );
  }

  Widget _option(AppColors colors, String text,
      {required bool isRight, required bool isWrong}) {
    final color = isRight
        ? const Color(0xFF1B8549)
        : isWrong
            ? const Color(0xFFC62828)
            : null;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: color ?? colors.background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color ?? colors.divider, width: 1.5),
      ),
      child: Row(
        children: [
          Expanded(
            child: EmojiText(text,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: color == null ? colors.text : Colors.white)),
          ),
          if (color != null)
            Icon(
                isRight
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.xmark_circle_fill,
                color: Colors.white,
                semanticLabel: isRight ? 'Right' : 'Wrong'),
        ],
      ),
    );
  }

  Widget _results(List<QuizQuestion> all) {
    final colors = AppColors.of(context);
    final m = table.match;
    final mine = Quiz.answers(m, table.myId);
    final waiting =
        table.everyone.where((id) => !Quiz.isFinished(m, id)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mine.length == all.length) ...[
          Text('You got ${m.scores[table.myId] ?? 0} of ${all.length}',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  color: colors.text)),
          const SizedBox(height: 4),
        ],
        if (!m.isDone && waiting.isNotEmpty)
          News('Still to finish: ${waiting.map(table.name).join(', ')}'),
        ScoreList(
          scores: [
            ...leaderboard([m]),
            // Also those who got none right.
            for (final id in table.everyone)
              if (Quiz.isFinished(m, id) && (m.scores[id] ?? 0) == 0) (id, 0),
          ],
          name: table.name,
          fullName: table.fullName,
          note: (id) =>
              Quiz.isFinished(m, id) ? ' of ${all.length}' : ' so far',
        ),
        if (mine.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
            child: Text('The answers',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: colors.text)),
          ),
          for (final (i, q) in all.indexed)
            if (i < mine.length)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                        mine[i] == q.right
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.xmark_circle_fill,
                        size: 20,
                        color: mine[i] == q.right
                            ? const Color(0xFF1F9A55)
                            : AppColors.danger,
                        semanticLabel: mine[i] == q.right ? 'Right' : 'Wrong'),
                    const SizedBox(width: 10),
                    Expanded(
                      child: EmojiText(
                          '${q.text.replaceAll('\n', ' ')} ${q.options[q.right]}',
                          style: TextStyle(
                              fontSize: 15.5,
                              height: 1.35,
                              color: colors.text)),
                    ),
                  ],
                ),
              ),
        ],
      ],
    );
  }
}
