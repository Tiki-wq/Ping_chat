import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../games/charades.dart';
import '../../games/debate.dart';
import '../../games/match.dart';
import '../../theme.dart';
import '../avatar.dart';
import '../emoji_text.dart';
import '../menu.dart';
import '../motion.dart';
import '../person_tile.dart';
import 'play_parts.dart';

/// A box to type in with a send button.
class SayBox extends StatefulWidget {
  const SayBox({
    super.key,
    required this.hint,
    required this.onSend,
    this.maxLength = 120,
    this.lines = 1,
  });

  final String hint;
  final int maxLength;
  final int lines;

  /// False keeps the words, to try again.
  final Future<bool> Function(String text) onSend;

  @override
  State<SayBox> createState() => _SayBoxState();
}

class _SayBoxState extends State<SayBox> {
  final _text = EmojiTextController();
  final _focus = FocusNode();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final sent = await widget.onSend(text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (sent) _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
          color: colors.field, borderRadius: BorderRadius.circular(22)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              minLines: 1,
              maxLines: widget.lines,
              maxLength: widget.maxLength,
              textInputAction: widget.lines == 1 ? TextInputAction.send : null,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => _send(),
              style: TextStyle(fontSize: 16.5, color: colors.text),
              decoration: InputDecoration(
                hintText: widget.hint,
                hintStyle: TextStyle(color: colors.secondary),
                border: InputBorder.none,
                counterText: '',
                isDense: true,
                contentPadding: const EdgeInsets.fromLTRB(16, 13, 6, 13),
              ),
            ),
          ),
          Pressable(
            label: 'Send',
            onTap: _sending ? null : _send,
            child: Container(
              width: 36,
              height: 36,
              margin: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                  color: AppColors.accent, shape: BoxShape.circle),
              child: const Icon(CupertinoIcons.arrow_up,
                  size: 20, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class CharadesView extends StatelessWidget {
  const CharadesView(this.table, {super.key});

  final GameTable table;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final m = table.match;
    final lines = Charades.lines(m);
    if (m.isDone) {
      return Column(children: [
        if (lines.isNotEmpty) News(_line(lines.last)),
        ScoreList(
            scores: leaderboard([m]),
            name: table.name,
            fullName: table.fullName),
      ]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 8,
            children: [
              for (final id in m.players)
                Seat(
                    table: table,
                    userId: id,
                    detail: '${m.scores[id] ?? 0} points'),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                  colors: [Color(0xFF7A4DF3), Color(0xFFB52A78)]),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              children: [
                Text('Round ${Charades.round(m) + 1} of ${Charades.rounds(m)}',
                    style:
                        const TextStyle(fontSize: 14.5, color: Colors.white)),
                const SizedBox(height: 6),
                EmojiText(
                    table.isMyTurn
                        ? Charades.word(m)
                        : '${table.name(m.turn)} has a word',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        color: Colors.white)),
                const SizedBox(height: 6),
                Text(
                    table.isMyTurn
                        ? 'Describe it in Pidgin. Don’t use the word!'
                        : 'Read the clues and type your guess.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, color: Colors.white)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final line in lines)
            line.kind == 'news'
                ? News(_line(line))
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Avatar(
                            name: table.fullName(line.by),
                            size: 28,
                            userId: line.by),
                        const SizedBox(width: 9),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 13, vertical: 8),
                            decoration: BoxDecoration(
                              color: line.kind == 'clue'
                                  ? AppColors.accent
                                  : colors.field,
                              borderRadius: BorderRadius.circular(17),
                            ),
                            child: EmojiText(line.text,
                                style: TextStyle(
                                    fontSize: 16,
                                    color: line.kind == 'clue'
                                        ? Colors.white
                                        : colors.text)),
                          ),
                        ),
                      ],
                    ),
                  ),
          const SizedBox(height: 12),
          if (table.isPlaying)
            SayBox(
              // Not the words of somebody else's turn.
              key: ValueKey(m.turn),
              hint: table.isMyTurn ? 'Give a clue' : 'Your guess',
              onSend: (text) =>
                  table.move((m) => Charades.say(m, table.myId, text)),
            ),
          if (table.isMyTurn)
            TextButton(
              onPressed: () => table.move((m) => Charades.skip(m, table.myId)),
              child: Text('Skip this word',
                  style: TextStyle(fontSize: 16, color: colors.tint)),
            ),
        ],
      ),
    );
  }

  String _line(({String by, String kind, String text}) line) =>
      '${table.name(line.by)} ${line.text}';
}

class DebateView extends StatefulWidget {
  const DebateView(this.table, {super.key});

  final GameTable table;

  @override
  State<DebateView> createState() => _DebateViewState();
}

class _DebateViewState extends State<DebateView> {
  static const _sideColors = [Color(0xFF17803F), Color(0xFFC2500F)];

  int? _side;

  GameTable get table => widget.table;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final m = table.match;
    final sides = Debate.sides(m);
    final said = Debate.said(m);
    final chose = Debate.chose(m);
    final count = Debate.count(m);
    final mine = said[table.myId];
    final side = _side ?? chose[table.myId];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EmojiText(Debate.topic(m),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 25,
                  height: 1.25,
                  fontWeight: FontWeight.w800,
                  color: colors.text)),
          const SizedBox(height: 16),
          Row(
            children: [
              for (var i = 0; i < 2; i++) ...[
                if (i == 1) const SizedBox(width: 12),
                Expanded(
                  child: Pressable(
                    selected: side == i,
                    onTap: mine == null && !m.isDone
                        ? () => setState(() => _side = i)
                        : null,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      opacity: side == null || side == i || m.isDone ? 1 : 0.5,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 98),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: _sideColors[i],
                            borderRadius: BorderRadius.circular(22)),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            EmojiText(sides[i],
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white)),
                            const SizedBox(height: 4),
                            Text(count[i] == 1 ? '1 vote' : '${count[i]} votes',
                                style: const TextStyle(
                                    fontSize: 14.5, color: Colors.white)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (mine == null && !m.isDone)
            side == null
                ? const News('Pick a side, then make your case.')
                : SayBox(
                    hint: 'Why ${sides[side]}?',
                    maxLength: Debate.maxLength,
                    lines: 4,
                    onSend: (text) => table
                        .move((m) => Debate.argue(m, table.myId, side, text)),
                  )
          else if (!m.isDone)
            News(said.length < 2
                ? 'Waiting for others to make their case…'
                : 'Vote for the best argument.'),
          const SizedBox(height: 6),
          for (final entry in said.entries)
            _argument(colors, entry.key, entry.value, chose[entry.key] ?? 0),
          if (!m.isDone && m.startedBy == table.myId && said.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: BigButton('Close the debate',
                  quiet: true, onTap: () => table.move(Debate.end)),
            ),
        ],
      ),
    );
  }

  Widget _argument(AppColors colors, String id, String text, int side) {
    final m = table.match;
    final votes = Debate.votes(m).values.where((v) => v == id).length;
    final isMine = Debate.votes(m)[table.myId] == id;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: colors.field,
        borderRadius: BorderRadius.circular(18),
        border: Border(left: BorderSide(color: _sideColors[side], width: 5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText('${table.name(id)} · ${Debate.sides(m)[side]}',
                    style: TextStyle(fontSize: 13.5, color: colors.secondary)),
                const SizedBox(height: 3),
                EmojiText(text,
                    style: TextStyle(
                        fontSize: 16.5, height: 1.3, color: colors.text)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (id == table.myId || m.isDone)
            EmojiText('👏 $votes',
                style: TextStyle(fontSize: 15.5, color: colors.text))
          else
            PillButton(isMine ? 'Voted  $votes' : 'Vote  $votes',
                quiet: isMine,
                onTap: () => table.move((m) => Debate.vote(m, table.myId, id))),
        ],
      ),
    );
  }
}
