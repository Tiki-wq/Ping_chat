import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../games/match.dart';
import '../games_open.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../widgets/games/play_parts.dart' show ScoreList;
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/settings_list.dart';
import 'play_screen.dart';

void openGames(BuildContext context, ChatService service, Conversation chat) {
  Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => GamesScreen(service: service, conversation: chat)));
}

/// All the games of a chat, with the points of this week.
class GamesScreen extends StatefulWidget {
  const GamesScreen(
      {super.key, required this.service, required this.conversation});

  final ChatService service;
  final Conversation conversation;

  @override
  State<GamesScreen> createState() => _GamesScreenState();
}

class _GamesScreenState extends State<GamesScreen> {
  late final Stream<List<Match>> _week = gamesAreOpen
      ? widget.service.games
          .since(widget.conversation.id, weekStart(DateTime.now()))
      : const Stream.empty();
  late final String _myId = widget.service.me!.id;
  PlayKind? _starting;

  static const _looks = {
    PlayKind.whot: [Color(0xFF9B2743), Color(0xFF6B1529)],
    PlayKind.ludo: [Color(0xFF2F6BFF), Color(0xFF1B47B8)],
    PlayKind.trivia: [Color(0xFF17803F), Color(0xFF0D5A2A)],
    PlayKind.song: [Color(0xFFB52A78), Color(0xFF7C1A60)],
    PlayKind.charades: [Color(0xFF7A4DF3), Color(0xFF4E2BB5)],
    PlayKind.debate: [Color(0xFFC2500F), Color(0xFF8E3507)],
  };

  String _nameOf(String id) =>
      id == _myId ? 'You' : widget.conversation.nameOf(id);

  Future<void> _start(PlayKind kind) async {
    if (_starting != null) return;
    setState(() => _starting = kind);
    final play =
        await startPlay(context, widget.service, widget.conversation, kind);
    if (!mounted) return;
    setState(() => _starting = null);
    if (play != null) {
      openPlay(context, widget.service, widget.conversation, play);
    }
  }

  Widget _card(PlayKind kind) => gamesAreOpen
      ? Pressable(onTap: () => _start(kind), child: _face(kind))
      : Semantics(
          label: '${kind.title}, coming soon',
          excludeSemantics: true,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Opacity(opacity: 0.45, child: _face(kind)),
              Positioned(
                top: 14,
                right: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10)),
                  child: const Text('Coming soon',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111318))),
                ),
              ),
            ],
          ),
        );

  Widget _face(PlayKind kind) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: _looks[kind]!),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 40,
              child: _starting == kind
                  ? const CupertinoActivityIndicator(color: Colors.white)
                  : EmojiText(kind.emoji, style: const TextStyle(fontSize: 32)),
            ),
            const SizedBox(height: 8),
            Text(kind.title,
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
            const SizedBox(height: 3),
            Text(kind.about,
                style: const TextStyle(
                    fontSize: 13.5, height: 1.3, color: Colors.white)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
          child: Text(text,
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: colors.text)),
        );
    final columns = MediaQuery.sizeOf(context).width >= 700 ? 3 : 2;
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
        title: Text('Games',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: StreamBuilder<List<Match>>(
        stream: _week,
        builder: (context, snapshot) {
          final matches = snapshot.data ?? const <Match>[];
          final open = matches.where((m) => !m.isDone).take(5).toList();
          final board = leaderboard(matches);
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              if (open.isNotEmpty) ...[
                heading('Going on now'),
                for (final m in open)
                  InkWell(
                    onTap: () => openPlay(context, widget.service,
                        widget.conversation, PlayInfo(id: m.id, kind: m.kind)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 10),
                      child: Row(
                        children: [
                          EmojiText(m.kind.emoji,
                              style: const TextStyle(fontSize: 26)),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.kind.title,
                                    style: TextStyle(
                                        fontSize: 17, color: colors.text)),
                                Text(
                                    m.turn == _myId
                                        ? 'Your turn'
                                        : m.startedBy == _myId
                                            ? 'Started by you'
                                            : 'Started by ${_nameOf(m.startedBy)}',
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: m.turn == _myId
                                            ? colors.tint
                                            : colors.secondary)),
                              ],
                            ),
                          ),
                          Icon(CupertinoIcons.chevron_right,
                              size: 16, color: colors.secondary),
                        ],
                      ),
                    ),
                  ),
              ],
              heading(gamesAreOpen ? 'Start a game' : 'Coming soon'),
              if (!gamesAreOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: Text('We are still getting the games ready.',
                      style: TextStyle(fontSize: 16, color: colors.secondary)),
                ),
              for (var i = 0; i < PlayKind.values.length; i += columns)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var j = i; j < i + columns; j++) ...[
                          if (j > i) const SizedBox(width: 12),
                          Expanded(child: _card(PlayKind.values[j])),
                        ],
                      ],
                    ),
                  ),
                ),
              if (gamesAreOpen) ...[
                heading('This week'),
                if (board.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                        'No points yet. The board starts again every Monday.',
                        style:
                            TextStyle(fontSize: 16, color: colors.secondary)),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: ScoreList(
                        scores: board,
                        name: _nameOf,
                        fullName: widget.conversation.nameOf),
                  ),
                SettingsGroup(
                  note: 'Your questions are mixed into the next games of this '
                      'chat.',
                  rows: [
                    SettingsRow(
                      icon: CupertinoIcons.pencil,
                      color: const Color(0xFF7A4DF3),
                      label: 'Your own questions',
                      onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute<void>(
                              builder: (_) => QuestionsScreen(
                                  service: widget.service,
                                  conversation: widget.conversation))),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Questions, words and topics that people in this chat added.
class QuestionsScreen extends StatefulWidget {
  const QuestionsScreen(
      {super.key, required this.service, required this.conversation});

  final ChatService service;
  final Conversation conversation;

  @override
  State<QuestionsScreen> createState() => _QuestionsScreenState();
}

class _QuestionsScreenState extends State<QuestionsScreen> {
  late final Stream<List<OwnQuestion>> _stream =
      widget.service.games.ownQuestions(widget.conversation.id);

  Future<void> _try(Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await work();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Future<void> _add() async {
    final kind = await showPingMenu<
        PlayKind>(context, title: 'What do you want to add?', items: const [
      MenuItem(
          PlayKind.trivia, 'Trivia question', CupertinoIcons.question_circle),
      MenuItem(PlayKind.charades, 'Charades word', CupertinoIcons.textformat),
      MenuItem(PlayKind.debate, 'Debate topic',
          CupertinoIcons.bubble_left_bubble_right),
    ]);
    if (kind == null || !mounted) return;
    final question = await showPingSheet<OwnQuestion>(context,
        title: switch (kind) {
          PlayKind.trivia => 'New question',
          PlayKind.charades => 'New word',
          _ => 'New topic',
        },
        builder: (_) => _QuestionForm(kind));
    if (question != null) {
      await _try(() =>
          widget.service.games.addQuestion(widget.conversation.id, question));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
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
        title: Text('Your own questions',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
        actions: [
          IconButton(
            tooltip: 'Add',
            onPressed: _add,
            icon: Icon(CupertinoIcons.add, color: colors.tint),
          ),
        ],
      ),
      body: StreamBuilder<List<OwnQuestion>>(
        stream: _stream,
        builder: (context, snapshot) {
          final all = snapshot.data ?? const <OwnQuestion>[];
          if (all.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                        'Add trivia about your group, words for charades or '
                        'topics to argue about.',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(fontSize: 16, color: colors.secondary)),
                    const SizedBox(height: 20),
                    SizedBox(width: 220, child: BigButton('Add', onTap: _add)),
                  ],
                ),
              ),
            );
          }
          return ListView(
            children: [
              for (final q in all)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                  child: Row(
                    children: [
                      EmojiText(q.kind.emoji,
                          style: const TextStyle(fontSize: 24)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // A trivia answer would spoil it for the rest.
                            EmojiText(q.text,
                                style: TextStyle(
                                    fontSize: 16.5, color: colors.text)),
                            Text(
                                q.by == widget.service.me?.id
                                    ? 'Added by you'
                                    : 'Added by '
                                        '${widget.conversation.nameOf(q.by)}',
                                style: TextStyle(
                                    fontSize: 13.5, color: colors.secondary)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        onPressed: () => _try(() => widget.service.games
                            .removeQuestion(widget.conversation.id, q)),
                        icon: Icon(CupertinoIcons.trash,
                            size: 20, color: colors.secondary),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _QuestionForm extends StatefulWidget {
  const _QuestionForm(this.kind);

  final PlayKind kind;

  @override
  State<_QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends State<_QuestionForm> {
  final _text = EmojiTextController();
  late final _options = [
    for (var i = 0; i < _hints.length; i++) EmojiTextController(),
  ];

  List<String> get _hints => switch (widget.kind) {
        PlayKind.trivia => const [
            'The right answer',
            'A wrong answer',
            'Another wrong answer (optional)',
            'Another wrong answer (optional)',
          ],
        PlayKind.debate => const ['One side', 'The other side'],
        _ => const [],
      };

  List<String> get _answers => [
        for (final o in _options)
          if (o.text.trim().isNotEmpty) o.text.trim(),
      ];

  bool get _isReady =>
      _text.text.trim().isNotEmpty &&
      (_hints.isEmpty ||
          (_options[0].text.trim().isNotEmpty &&
              _options[1].text.trim().isNotEmpty &&
              _answers.toSet().length == _answers.length));

  @override
  void dispose() {
    _text.dispose();
    for (final o in _options) {
      o.dispose();
    }
    super.dispose();
  }

  Widget _field(
          AppColors colors, TextEditingController text, String hint, int max,
          {bool first = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: text,
          autofocus: first,
          maxLength: max,
          onChanged: (_) => setState(() {}),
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
          _field(
              colors,
              _text,
              switch (widget.kind) {
                PlayKind.trivia => 'Ask a question',
                PlayKind.charades => 'A word or a short phrase',
                _ => 'What do people argue about?',
              },
              widget.kind == PlayKind.charades ? 40 : 90,
              first: true),
          for (final (i, hint) in _hints.indexed)
            _field(colors, _options[i], hint, 45),
          BigButton('Add',
              onTap: _isReady
                  ? () => Navigator.pop(
                      context,
                      OwnQuestion(
                          kind: widget.kind,
                          text: _text.text.trim(),
                          options: _answers))
                  : null),
        ],
      ),
    );
  }
}
