import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import 'emoji_text.dart';
import 'menu.dart';

/// Asks for a question and its answers. Returns null if it is closed.
Future<Poll?> askForPoll(BuildContext context) => showPingSheet<Poll>(
      context,
      title: 'New poll',
      builder: (_) => const _PollForm(),
    );

class _PollForm extends StatefulWidget {
  const _PollForm();

  @override
  State<_PollForm> createState() => _PollFormState();
}

class _PollFormState extends State<_PollForm> {
  final _question = EmojiTextController();
  final _options = [EmojiTextController(), EmojiTextController()];

  @override
  void dispose() {
    _question.dispose();
    for (final option in _options) {
      option.dispose();
    }
    super.dispose();
  }

  List<String> get _answers => [
        for (final option in _options)
          if (option.text.trim().isNotEmpty) option.text.trim(),
      ];

  bool get _isReady =>
      _question.text.trim().isNotEmpty &&
      _answers.length >= 2 &&
      _answers.toSet().length == _answers.length;

  void _changed(String _) => setState(() {
        // There is always one empty line left to type in.
        if (_options.length < Poll.maxOptions &&
            _options.every((o) => o.text.trim().isNotEmpty)) {
          _options.add(EmojiTextController());
        }
      });

  Widget _field(AppColors colors, EmojiTextController text, String hint,
          int maxLength,
          {bool first = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: text,
          autofocus: first,
          maxLength: maxLength,
          onChanged: _changed,
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 17, color: colors.text),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: colors.secondary),
            counterText: '',
            filled: true,
            fillColor: colors.field,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(colors, _question, 'Ask a question', 140, first: true),
          for (final (i, option) in _options.indexed)
            _field(colors, option, 'Answer ${i + 1}', 60),
          const SizedBox(height: 4),
          BigButton('Send poll',
              onTap: _isReady
                  ? () => Navigator.pop(context,
                      Poll(question: _question.text.trim(), options: _answers))
                  : null),
        ],
      ),
    );
  }
}

/// The inside of a message bubble with a poll. Tap an answer to choose it,
/// and again to take it back.
class PollView extends StatelessWidget {
  const PollView({
    super.key,
    required this.poll,
    required this.votes,
    required this.myId,
    required this.color,
    required this.onVote,
  });

  final Poll poll;
  final Map<String, int> votes;
  final String myId;

  /// Of the text, white on your own bubbles.
  final Color color;
  final ValueChanged<int?>? onVote;

  @override
  Widget build(BuildContext context) {
    final total = votes.length;
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EmojiText(poll.question,
              style: TextStyle(
                  color: color, fontSize: 16.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final (i, option) in poll.options.indexed) _option(i, option),
          Text(
              total == 0
                  ? 'No votes yet'
                  : total == 1
                      ? '1 vote'
                      : '$total votes',
              style: TextStyle(color: color.withAlpha(200), fontSize: 13)),
        ],
      ),
    );
  }

  Widget _option(int i, String option) {
    final count = votes.values.where((v) => v == i).length;
    final mine = votes[myId] == i;
    final share = votes.isEmpty ? 0.0 : count / votes.length;
    return Semantics(
      button: true,
      selected: mine,
      label: '$option, $count ${count == 1 ? 'vote' : 'votes'}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onVote == null ? null : () => onVote!(mine ? null : i),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 30),
                child: Row(
                  children: [
                    Icon(
                        mine
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.circle,
                        size: 20,
                        color: color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: EmojiText(option,
                          style: TextStyle(color: color, fontSize: 15.5)),
                    ),
                    const SizedBox(width: 8),
                    Text('$count',
                        style: TextStyle(
                            color: color,
                            fontSize: 14,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: share),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  builder: (_, value, __) => LinearProgressIndicator(
                    value: value,
                    minHeight: 5,
                    color: color,
                    backgroundColor: color.withAlpha(50),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
