import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../chat_themes.dart';
import '../data_saver.dart';
import '../mentions.dart';
import '../models.dart';
import '../theme.dart';
import 'emoji_text.dart';
import 'game_bubble.dart';
import 'event.dart';
import 'poll.dart';
import 'pop_in.dart';
import 'sticker_sheet.dart';
import 'voice_bubble.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.showTail,
    required this.theme,
    required this.loadVoice,
    this.replyName,
    this.onLongPress,
    this.onDoubleTap,
    this.onImageTap,
    this.myId = '',
    this.onVote,
    this.onOpenOnce,
    this.isGroup = false,
    this.game = const GameActions(),
    this.playCard,
    this.names = const {},
  });

  final Message message;
  final bool isMine;

  /// The tail is drawn only on the last bubble of a run.
  final bool showTail;
  final ChatTheme theme;
  final Future<Uint8List> Function() loadVoice;
  final String? replyName;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onImageTap;
  final String myId;

  /// Null takes your vote in a poll back.
  final ValueChanged<int?>? onVote;

  /// Opens a view once photo. Null if you can't.
  final VoidCallback? onOpenOnce;
  final bool isGroup;
  final GameActions game;

  bool get openedByMe => message.openedBy.contains(myId);

  /// Shown for a game.
  final Widget? playCard;

  /// First names of the people in a group, to show who is mentioned.
  final Set<String> names;

  static final _onlyEmoji =
      RegExp(r'^[\p{Extended_Pictographic}\u200d\ufe0f\s]+$', unicode: true);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reactions = message.reactions.values.toList();

    return GestureDetector(
      onLongPress: onLongPress,
      onDoubleTap: onDoubleTap,
      child: Padding(
        padding: EdgeInsets.only(top: reactions.isEmpty ? 0 : 16),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _content(colors),
            if (reactions.isNotEmpty)
              Positioned(
                top: -16,
                left: isMine ? -8 : null,
                right: isMine ? null : -8,
                child: PopIn(
                  key: ValueKey(reactions.join()),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: colors.field,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.background, width: 2),
                    ),
                    child: EmojiText(
                      reactions.toSet().join() +
                          (reactions.length > 1 ? ' ${reactions.length}' : ''),
                      style: TextStyle(fontSize: 13, color: colors.text),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(AppColors colors) {
    if (message.unsent) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: colors.background,
          border: Border.all(color: colors.divider),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text('Message unsent',
            style: TextStyle(color: colors.secondary, fontSize: 15)),
      );
    }

    final hasText = message.text.isNotEmpty;
    final bigEmoji = message.image == null &&
        message.replyText == null &&
        message.text.runes.length <= 6 &&
        _onlyEmoji.hasMatch(message.text);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (message.replyText != null) _quote(colors),
        if (message.image != null)
          Padding(
            padding: EdgeInsets.fromLTRB(6, 0, 6, hasText ? 3 : 0),
            child: GestureDetector(
              onTap: onImageTap,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 240, maxHeight: 320),
                  child: Image.memory(
                    message.image!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    semanticLabel: 'Photo',
                  ),
                ),
              ),
            ),
          ),
        if (message.sticker != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: StickerImage(message.sticker!, size: 148),
          ),
        if (message.gif != null) _gif(colors, message.gif!),
        if (message.voice != null)
          _bubble(
            colors,
            VoiceBubble(
              id: message.id,
              note: message.voice!,
              color: isMine ? Colors.white : colors.text,
              load: loadVoice,
            ),
          ),
        if (message.poll != null)
          _bubble(
            colors,
            PollView(
              poll: message.poll!,
              votes: message.votes,
              myId: myId,
              color: isMine ? Colors.white : colors.text,
              onVote: onVote,
            ),
          ),
        if (message.event != null)
          _bubble(
            colors,
            EventView(
              event: message.event!,
              votes: message.votes,
              myId: myId,
              color: isMine ? Colors.white : colors.text,
              onVote: onVote,
            ),
          ),
        if (message.play != null && playCard != null) playCard!,
        if (message.isOnce) _once(colors),
        if (message.game != null)
          GameBubble(message: message, actions: game)
        else if (hasText && bigEmoji)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child:
                EmojiText(message.text, style: const TextStyle(fontSize: 46)),
          )
        else if (hasText)
          _bubble(
            colors,
            Text.rich(
              TextSpan(
                children: [
                  ..._words(colors),
                  if (message.isEdited)
                    const TextSpan(
                        text: '  Edited', style: TextStyle(fontSize: 12)),
                ],
              ),
              style: TextStyle(
                color: isMine ? Colors.white : colors.text,
                fontSize: 16.5,
                height: 1.25,
              ),
            ),
          ),
      ],
    );
  }

  List<InlineSpan> _words(AppColors colors) {
    final text = message.text;
    final found =
        names.isEmpty ? const <(int, int)>[] : mentionsIn(text, names);
    if (found.isEmpty) return emojiSpans(text, 16.5);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final (start, end) in found) {
      spans
        ..addAll(emojiSpans(text.substring(at, start), 16.5))
        ..add(TextSpan(
            text: text.substring(start, end),
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isMine ? Colors.white : colors.tint)));
      at = end;
    }
    return spans..addAll(emojiSpans(text.substring(at), 16.5));
  }

  Widget _bubble(AppColors colors, Widget child) => CustomPaint(
        painter: _BubblePainter(
          isMine: isMine,
          showTail: showTail,
          theme: theme,
          color: colors.incoming,
          isDark: colors.isDark,
        ),
        child: Padding(
          padding:
              EdgeInsets.fromLTRB(isMine ? 14 : 20, 9, isMine ? 20 : 14, 10),
          child: child,
        ),
      );

  Widget _once(AppColors colors) {
    final opened = message.openedBy.length;
    final isOver = isMine ? opened > 0 : openedByMe;
    final color = isMine ? Colors.white : colors.text;
    final text = isMine
        ? opened == 0
            ? 'View once photo'
            : isGroup
                ? 'Opened by $opened'
                : 'Opened'
        : openedByMe
            ? 'Opened'
            : 'Tap to view photo';
    return Semantics(
      button: onOpenOnce != null,
      child: GestureDetector(
        onTap: onOpenOnce,
        child: _bubble(
          colors,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(isOver ? CupertinoIcons.eye_slash : Icons.looks_one_outlined,
                  size: 22,
                  color: onOpenOnce == null ? color : AppColors.accent),
              const SizedBox(width: 9),
              Flexible(
                child: Text(text,
                    style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: onOpenOnce == null
                            ? FontWeight.w400
                            : FontWeight.w600,
                        color: color)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _gif(AppColors colors, Gif gif) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            width: 210,
            child: AspectRatio(
              aspectRatio: (gif.width / gif.height).clamp(0.6, 2.4).toDouble(),
              child: ColoredBox(
                color: colors.field,
                child: _WhenWanted(
                  child: Image.network(
                    gif.url,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    semanticLabel: 'GIF',
                    errorBuilder: (_, __, ___) => Center(
                      child: Text('GIF not available',
                          style: TextStyle(color: colors.secondary)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _quote(AppColors colors) {
    return Container(
      margin: const EdgeInsets.fromLTRB(6, 0, 6, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: colors.background,
        border: Border.all(color: colors.divider, width: 1.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.reply, size: 12, color: colors.secondary),
              const SizedBox(width: 4),
              Flexible(
                child: EmojiText(
                  replyName ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.secondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 1),
          EmojiText(
            message.replyText!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: colors.secondary),
          ),
        ],
      ),
    );
  }
}

/// With the data saver on, a GIF waits for a tap before it is downloaded.
class _WhenWanted extends StatefulWidget {
  const _WhenWanted({required this.child});

  final Widget child;

  @override
  State<_WhenWanted> createState() => _WhenWantedState();
}

class _WhenWantedState extends State<_WhenWanted> {
  bool _wanted = !DataSaver.instance.isOn;

  @override
  Widget build(BuildContext context) => _wanted
      ? widget.child
      : Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _wanted = true),
            child: Center(
              child: Text('Tap to load GIF',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.of(context).text)),
            ),
          ),
        );
}

/// Draws the rounded bubble with its curved tail. It is always drawn as a
/// right-hand bubble, then mirrored for incoming messages.
class _BubblePainter extends CustomPainter {
  const _BubblePainter({
    required this.isMine,
    required this.showTail,
    required this.theme,
    required this.color,
    required this.isDark,
  });

  final bool isMine;
  final bool showTail;
  final ChatTheme theme;
  final Color color;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    if (isMine) {
      paint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [theme.top, theme.bottom],
      ).createShader(Offset.zero & size);
    } else {
      paint.color = color;
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }

    final right = size.width - 6;
    final h = size.height;
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, right, h, const Radius.circular(19)),
      paint,
    );
    if (showTail) {
      canvas.drawPath(
        Path()
          ..moveTo(right, h - 18)
          ..quadraticBezierTo(right, h - 4, size.width, h)
          ..quadraticBezierTo(right - 6, h + 1, right - 14, h - 5)
          ..close(),
        paint,
      );
    }
    _drawGloss(canvas, right, h);
  }

  /// A soft light along the top and a thin bright edge, like glass.
  void _drawGloss(Canvas canvas, double right, double h) {
    final strength = isMine ? 88 : (isDark ? 46 : 210);
    final shine = Rect.fromLTRB(4, 2.5, right - 4, 2.5 + min(h * 0.5, 24));
    canvas.drawRRect(
      RRect.fromRectAndRadius(shine, const Radius.circular(16)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withAlpha(strength),
            Colors.white.withAlpha(strength ~/ 10),
          ],
        ).createShader(shine),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(
          0.6, 0.6, right - 0.6, h - 0.6, const Radius.circular(18.4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withAlpha(isMine ? 60 : (isDark ? 26 : 150)),
    );
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.isMine != isMine ||
      old.showTail != showTail ||
      old.color != color ||
      old.theme != theme;
}
