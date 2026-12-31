import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../games/match.dart';
import '../../games/word_book.dart';
import '../../games/words.dart';
import '../../theme.dart';
import '../menu.dart';
import '../motion.dart';
import 'game_art.dart';
import 'play_parts.dart';

const _ink = Color(0xFF0A3F47);

/// A letter of yours. Two of the same are still two.
class _Tile {
  _Tile(this.letter);

  final String letter;

  /// The letter a blank stands for, small.
  String as = '';

  bool get isBlank => letter == '?';
  String get placed => isBlank ? as : letter;
}

class WordsView extends StatefulWidget {
  const WordsView(this.table, {super.key});

  final GameTable table;

  @override
  State<WordsView> createState() => _WordsViewState();
}

class _WordsViewState extends State<WordsView> {
  static final _random = Random();

  /// Your letters in the order you like, and the ones on the board for now.
  List<_Tile> _mine = [];
  final _down = <int, _Tile>{};
  _Tile? _picked;
  WordBook? _book;
  bool _noBook = false;

  /// Set while you choose letters to swap.
  Set<_Tile>? _swapping;
  bool _busy = false;

  Match get _m => widget.table.match;
  String get _myId => widget.table.myId;

  @override
  void initState() {
    super.initState();
    _deal();
    _open();
    _firstTime();
  }

  /// Explains the game once.
  Future<void> _firstTime() async {
    const key = 'word_tiles_explained';
    try {
      final saved = await SharedPreferences.getInstance();
      if (saved.getBool(key) ?? false) return;
      await saved.setBool(key, true);
    } catch (_) {
      return;
    }
    if (mounted && widget.table.isPlaying) await showWordsHelp(context);
  }

  /// Puts a good word on the board. You still decide whether to play it.
  Future<void> _hint() async {
    final book = _book;
    if (book == null || _busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _down.clear();
      _picked = null;
    });
    // Shows that it is looking.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (!mounted) return;
    final found = Words.find(_m, _myId, book);
    if (found == null) {
      setState(() => _busy = false);
      messenger.showSnackBar(const SnackBar(
          content: Text('No word found. Try swapping some letters.')));
      return;
    }
    final isCounted = await widget.table.move((m) => Words.useHint(m, _myId));
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!isCounted || !widget.table.isMyTurn) return;
      _down.clear();
      final free = [..._mine];
      found.forEach((square, letter) {
        final isBlank = letter == letter.toLowerCase();
        final i =
            free.indexWhere((t) => isBlank ? t.isBlank : t.letter == letter);
        if (i < 0) return;
        final tile = free.removeAt(i);
        if (isBlank) tile.as = letter;
        _down[square] = tile;
      });
    });
  }

  Future<void> _open() async {
    setState(() => _noBook = false);
    try {
      final book = await loadWordBook();
      if (mounted) setState(() => _book = book);
    } catch (_) {
      if (mounted) setState(() => _noBook = true);
    }
  }

  @override
  void didUpdateWidget(WordsView old) {
    super.didUpdateWidget(old);
    final before = old.table.match;
    if (Words.rack(before, _myId) != Words.rack(_m, _myId)) _deal();
    if (Words.board(before) != Words.board(_m)) {
      _down.removeWhere((square, _) => Words.at(_m, square).isNotEmpty);
    }
    if (!widget.table.isMyTurn) {
      _down.clear();
      _picked = null;
      _swapping = null;
    }
  }

  /// Keeps the order of the letters that stay.
  void _deal() {
    final rack = Words.rack(_m, _myId).split('');
    final kept = <_Tile>[];
    for (final tile in _mine) {
      if (rack.remove(tile.letter)) kept.add(tile);
    }
    _mine = [...kept, for (final letter in rack) _Tile(letter)];
    _down.removeWhere((_, tile) => !_mine.contains(tile));
    if (!_mine.contains(_picked)) _picked = null;
    _swapping = null;
  }

  Future<void> _put(int square, _Tile tile) async {
    if (!widget.table.isMyTurn || Words.at(_m, square).isNotEmpty) return;
    if (_down[square] != null && _down[square] != tile) return;
    if (tile.isBlank && !_down.containsValue(tile)) {
      final letter = await _chooseLetter();
      if (letter == null || !mounted || !_mine.contains(tile)) return;
      tile.as = letter.toLowerCase();
    }
    setState(() {
      _down.removeWhere((_, t) => t == tile);
      _down[square] = tile;
      _picked = null;
    });
  }

  Future<String?> _chooseLetter() => showPingSheet<String>(
        context,
        title: 'Which letter should it be?',
        builder: (sheet) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < 26; i++)
                Pressable(
                  label: String.fromCharCode(65 + i),
                  onTap: () =>
                      Navigator.pop(sheet, String.fromCharCode(65 + i)),
                  child: LetterTile(String.fromCharCode(97 + i), size: 44),
                ),
            ],
          ),
        ),
      );

  void _tapSquare(int square) {
    final there = _down[square];
    if (there != null) {
      setState(() => _down.remove(square));
    } else if (_picked case final tile?) {
      _put(square, tile);
    }
  }

  void _tapMine(_Tile tile) => setState(() {
        final swapping = _swapping;
        if (swapping != null) {
          swapping.contains(tile) ? swapping.remove(tile) : swapping.add(tile);
        } else {
          _picked = _picked == tile ? null : tile;
        }
      });

  Future<void> _do(Match Function(Match) move) async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.table.move(move);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _play() {
    final letters = {for (final e in _down.entries) e.key: e.value.placed};
    final book = _book!;
    return _do((m) => Words.play(m, _myId, letters, book.has));
  }

  Future<void> _pass() async {
    final sure = await confirm(context,
        title: 'Pass your turn?',
        text: 'The game ends when everybody passes twice in a row.',
        action: 'Pass',
        danger: false);
    if (sure) await _do((m) => Words.pass(m, _myId));
  }

  /// What the button says, and whether it works.
  (String, bool, String) _state() {
    if (_down.isEmpty) return ('Play', false, '');
    final book = _book;
    if (book == null) return ('Play', false, '');
    try {
      final move = Words.check(
          _m, {for (final e in _down.entries) e.key: e.value.placed}, book.has);
      return (
        move.points == 1
            ? 'Play for 1 point'
            : 'Play for ${move.points} points',
        true,
        ''
      );
    } on NotAllowed catch (e) {
      return ('Play', false, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final table = widget.table;
    final m = _m;
    final look = GameLook.of(context, PlayKind.words);
    final (label, isGood, why) = _state();
    final swapping = _swapping;
    return Column(
      children: [
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          children: [
            for (final id in m.players)
              Seat(
                  table: table,
                  userId: id,
                  color: look.button,
                  detail: '${Words.points(m, id)} points'),
          ],
        ),
        News(why.isNotEmpty ? why : table.tell(Words.news(m))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: AspectRatio(aspectRatio: 1, child: _board(look)),
        ),
        const SizedBox(height: 14),
        if (table.isPlaying && !m.isDone) ...[
          Text(
              swapping != null
                  ? 'Tap the letters you want to swap.'
                  : table.isMyTurn
                      ? _picked == null
                          ? 'Your turn. Tap a letter, or drag it.'
                          : 'Now tap a square.'
                      : 'Wait for ${table.name(m.turn)}…',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: table.isMyTurn ? colors.tint : colors.text)),
          const SizedBox(height: 10),
          _rack(),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: swapping != null
                ? Row(children: [
                    Expanded(
                        child: BigButton('Cancel',
                            quiet: true,
                            onTap: () => setState(() => _swapping = null))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: BigButton(
                            swapping.isEmpty
                                ? 'Swap'
                                : 'Swap ${swapping.length}',
                            color: look.button,
                            onTap: swapping.isEmpty || _busy
                                ? null
                                : () {
                                    final letters = [
                                      for (final t in swapping) t.letter
                                    ];
                                    _do((m) =>
                                        Words.swap(m, _myId, letters, _random));
                                  })),
                  ])
                : Row(children: [
                    SizedBox(
                      width: 118,
                      child: BigButton('Hint  ${Words.hintsLeft(m, _myId)}',
                          quiet: true,
                          onTap: table.isMyTurn &&
                                  !_busy &&
                                  _book != null &&
                                  Words.hintsLeft(m, _myId) > 0
                              ? _hint
                              : null),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: BigButton(_busy ? 'One moment…' : label,
                          color: look.button,
                          onTap: isGood && table.isMyTurn && !_busy
                              ? _play
                              : null),
                    ),
                  ]),
          ),
          if (_noBook)
            TextButton(
                onPressed: _open,
                child: const Text('The word list did not load. Try again')),
          if (swapping != null)
            const SizedBox(height: 14)
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 4,
              children: [
                _small(
                    _down.isEmpty ? 'Shuffle' : 'Take back',
                    () => setState(() {
                          _down.isEmpty
                              ? _mine.shuffle(_random)
                              : _down.clear();
                          _picked = null;
                        })),
                _small(
                    'Swap letters',
                    table.isMyTurn && Words.left(m) > 0
                        ? () => setState(() {
                              _down.clear();
                              _picked = null;
                              _swapping = {};
                            })
                        : null),
                _small('Pass', table.isMyTurn && !_busy ? _pass : null),
              ],
            ),
        ],
        Text(
            Words.left(m) == 1
                ? '1 letter left in the bag'
                : '${Words.left(m)} letters left in the bag',
            style: TextStyle(fontSize: 13.5, color: colors.secondary)),
        _small('How to play', () => showWordsHelp(context)),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _small(String text, VoidCallback? onTap) => TextButton(
      onPressed: onTap,
      child: Text(text,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)));

  Widget _rack() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: LayoutBuilder(builder: (context, box) {
          final size = min(50.0, (box.maxWidth - 6 * 5) / 7);
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (i, tile) in _mine.indexed) ...[
                if (i > 0) const SizedBox(width: 5),
                _down.containsValue(tile)
                    ? Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                            color: AppColors.of(context).soft,
                            borderRadius: BorderRadius.circular(size * 0.2)),
                      )
                    : _draggable(
                        tile,
                        size,
                        Pressable(
                          label: tile.isBlank
                              ? 'Blank letter'
                              : '${tile.letter}, ${Words.worth(tile.letter)} '
                                  'points',
                          selected: _picked == tile ||
                              (_swapping?.contains(tile) ?? false),
                          onTap: widget.table.isMyTurn
                              ? () => _tapMine(tile)
                              : null,
                          child: LetterTile(tile.letter,
                              size: size,
                              isOn: _picked == tile ||
                                  (_swapping?.contains(tile) ?? false)),
                        )),
              ],
            ],
          );
        }),
      );

  Widget _draggable(_Tile tile, double size, Widget child) =>
      !widget.table.isMyTurn || _swapping != null
          ? child
          : Draggable<_Tile>(
              data: tile,
              onDragStarted: () => setState(() => _picked = null),
              // Above the finger, so you can see where it goes.
              dragAnchorStrategy: (_, __, ___) => Offset(size / 2, size + 8),
              feedbackOffset: Offset(0, -size / 2 - 8),
              feedback: LetterTile(
                  tile.isBlank && tile.as.isNotEmpty ? tile.as : tile.letter,
                  size: size),
              childWhenDragging: Opacity(opacity: 0.25, child: child),
              child: child,
            );

  Widget _board(GameLook look) {
    final m = _m;
    final last = Words.last(m).toSet();
    return LayoutBuilder(builder: (context, box) {
      const gap = 2.0;
      final size = (box.maxWidth - 8 - gap * (Words.size - 1)) / Words.size;
      return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: look.ground, borderRadius: BorderRadius.circular(16)),
        child: Column(
          children: [
            for (var y = 0; y < Words.size; y++) ...[
              if (y > 0) const SizedBox(height: gap),
              Row(
                children: [
                  for (var x = 0; x < Words.size; x++) ...[
                    if (x > 0) const SizedBox(width: gap),
                    _square(y * Words.size + x, size,
                        last.contains(y * Words.size + x)),
                  ],
                ],
              ),
            ],
          ],
        ),
      );
    });
  }

  Widget _square(int at, double size, bool isLast) {
    final letter = Words.at(_m, at);
    if (letter.isNotEmpty)
      return LetterTile(letter, size: size, isLast: isLast);
    final mine = _down[at];
    if (mine != null) {
      return _draggable(
          mine,
          size * 1.4,
          Pressable(
              label: '${mine.placed.toUpperCase()}, take back',
              onTap: () => _tapSquare(at),
              child: LetterTile(mine.placed, size: size, isOn: true)));
    }
    final extra = Words.extra(at);
    return DragTarget<_Tile>(
      onAcceptWithDetails: (d) => _put(at, d.data),
      builder: (context, over, _) => Semantics(
        button: true,
        label: 'Row ${at ~/ Words.size + 1}, column ${at % Words.size + 1}'
            '${extra.isEmpty ? '' : ', $extra'}',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _tapSquare(at),
          child: _Empty(
              size: size,
              extra: extra,
              isMiddle: at == Words.middle,
              isOver: over.isNotEmpty),
        ),
      ),
    );
  }
}

Future<void> showWordsHelp(BuildContext context) => showPingSheet<void>(
      context,
      title: 'How to play',
      builder: (sheet) {
        final colors = AppColors.of(sheet);
        Widget step(Widget picture, String text) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  SizedBox(width: 92, child: Center(child: picture)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(text,
                        style: TextStyle(
                            fontSize: 15.5, height: 1.35, color: colors.text)),
                  ),
                ],
              ),
            );
        Widget tiles(String letters, {int fresh = 0}) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < letters.length; i++)
                  Padding(
                    padding: const EdgeInsets.all(1),
                    child: LetterTile(letters[i],
                        size: min(28, 90 / letters.length - 2),
                        isOn: i >= letters.length - fresh),
                  ),
              ],
            );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              step(
                  tiles('CAT', fresh: 3),
                  'Make a word with your letters. The first one goes over the '
                  'star.'),
              step(
                  tiles('CATS', fresh: 1),
                  'After that, every word has to join one on the board. Here '
                  'an S makes a new word.'),
              step(
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _Empty(
                          size: 30,
                          extra: '2L',
                          isMiddle: false,
                          isOver: false),
                      SizedBox(width: 4),
                      _Empty(
                          size: 30,
                          extra: '3W',
                          isMiddle: false,
                          isOver: false),
                    ],
                  ),
                  'Coloured squares give more: 2L doubles a letter, 3W counts '
                  'the word three times.'),
              step(const LetterTile('?', size: 30),
                  'An empty tile can be any letter you like.'),
              step(
                  Text('Hint',
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: colors.tint)),
                  'Stuck? Hint finds a word and puts it down for you. You have '
                  '${Words.hints} in every game.'),
              const SizedBox(height: 12),
              BigButton('Got it', onTap: () => Navigator.pop(sheet)),
            ],
          ),
        );
      },
    );

class _Empty extends StatelessWidget {
  const _Empty({
    required this.size,
    required this.extra,
    required this.isMiddle,
    required this.isOver,
  });

  final double size;
  final String extra;
  final bool isMiddle;
  final bool isOver;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (light, dark, ink) = switch (extra) {
      '3W' => (0xFFF0803C, 0xFFB5521A, 0xFF3D1600),
      '2W' => (0xFFFFD3B0, 0xFF6B3A1C, 0xFF6B2C00),
      '3L' => (0xFF7C9CF5, 0xFF3553B0, 0xFF0B1F5C),
      '2L' => (0xFFC9D8FF, 0xFF2A3A6B, 0xFF1F3A8A),
      _ => (0xFFF4FBFC, 0xFF15474E, 0xFF0A3F47),
    };
    final color = isDark ? Colors.white : Color(ink);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color(isDark ? dark : light),
        borderRadius: BorderRadius.circular(size * 0.18),
        border: isOver
            ? Border.all(color: isDark ? Colors.white : _ink, width: 2)
            : null,
      ),
      child: isMiddle
          ? Icon(CupertinoIcons.star_fill, size: size * 0.55, color: color)
          : extra.isEmpty
              ? null
              : Text(extra,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                      fontSize: size * 0.4,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: color)),
    );
  }
}

/// One letter with what it is worth. A small letter is a blank.
class LetterTile extends StatelessWidget {
  const LetterTile(this.letter,
      {super.key, required this.size, this.isOn = false, this.isLast = false});

  final String letter;
  final double size;

  /// Chosen, or not played yet.
  final bool isOn;

  /// Part of the last word.
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final worth = Words.worth(letter);
    final color = isOn ? Colors.white : _ink;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isOn
            ? const Color(0xFF0B7F8C)
            : isLast
                ? const Color(0xFFFFE59A)
                : Colors.white,
        borderRadius: BorderRadius.circular(size * 0.2),
        boxShadow: const [
          BoxShadow(
              color: Color(0x38000000), blurRadius: 2, offset: Offset(0, 1)),
        ],
      ),
      child: DefaultTextStyle(
        style: TextStyle(fontFamily: appFont, color: color, height: 1),
        child: MediaQuery.withNoTextScaling(
          child: Stack(
            children: [
              Center(
                child: Text(letter == '?' ? '' : letter.toUpperCase(),
                    style: TextStyle(
                        fontSize: size * 0.58, fontWeight: FontWeight.w800)),
              ),
              if (worth > 0)
                Positioned(
                  right: size * 0.09,
                  bottom: size * 0.08,
                  child: Text('$worth',
                      style: TextStyle(
                          fontSize: max(size * 0.23, 7),
                          fontWeight: FontWeight.w700)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
