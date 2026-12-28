import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../emoji_image.dart';

final _emoji = RegExp(r'\p{Emoji_Presentation}|\ufe0f|^\u2764$', unicode: true);

/// Splits text so that emojis can be drawn in Apple's style in browsers on
/// Apple devices. Everywhere else the text is left as it is.
List<InlineSpan> emojiSpans(String text, double fontSize,
    {bool keepLength = false}) {
  if (!drawsAppleEmoji || !_emoji.hasMatch(text)) return [TextSpan(text: text)];
  final spans = <InlineSpan>[];
  final plain = StringBuffer();
  void flush() {
    if (plain.isEmpty) return;
    spans.add(TextSpan(text: plain.toString()));
    plain.clear();
  }

  for (final character in text.characters) {
    if (!_emoji.hasMatch(character)) {
      plain.write(character);
      continue;
    }
    // A picture counts as one letter, but most emojis count as more. In a
    // text box, invisible letters make up the difference so the cursor stays
    // in the right place.
    if (keepLength) plain.write('\u200b' * (character.length - 1));
    flush();
    spans.add(WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      style: TextStyle(fontSize: fontSize),
      child: _EmojiPicture(character, fontSize, key: ValueKey(character)),
    ));
  }
  flush();
  return spans;
}

/// Works like [Text], with Apple's emojis where possible.
class EmojiText extends StatelessWidget {
  const EmojiText(this.text,
      {super.key,
      this.style,
      this.textAlign,
      this.maxLines,
      this.overflow,
      this.textScaler});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextScaler? textScaler;

  @override
  Widget build(BuildContext context) {
    final size =
        style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 14;
    return Text.rich(
      TextSpan(children: emojiSpans(text, size)),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      textScaler: textScaler,
    );
  }
}

/// Shows Apple's emojis while you type.
class EmojiTextController extends TextEditingController {
  EmojiTextController({super.text});

  @override
  TextSpan buildTextSpan(
      {required BuildContext context,
      TextStyle? style,
      required bool withComposing}) {
    if (!drawsAppleEmoji || !_emoji.hasMatch(text)) {
      return super.buildTextSpan(
          context: context, style: style, withComposing: withComposing);
    }
    final size = style?.fontSize ?? 14;
    List<InlineSpan> spans(String part) =>
        emojiSpans(part, size, keepLength: true);
    final range = value.composing;
    if (!withComposing || !value.isComposingRangeValid || range.isCollapsed) {
      return TextSpan(style: style, children: spans(text));
    }
    return TextSpan(style: style, children: [
      ...spans(range.textBefore(text)),
      TextSpan(
          style: const TextStyle(decoration: TextDecoration.underline),
          children: spans(range.textInside(text))),
      ...spans(range.textAfter(text)),
    ]);
  }
}

class _EmojiPicture extends StatefulWidget {
  const _EmojiPicture(this.emoji, this.fontSize, {super.key});

  final String emoji;
  final double fontSize;

  @override
  State<_EmojiPicture> createState() => _EmojiPictureState();
}

class _EmojiPictureState extends State<_EmojiPicture> {
  // Each emoji is drawn once, then reused. Null means it could not be drawn.
  static final _ready = <String, ui.Image?>{};
  static final _loading = <String, Future<void>>{};

  static Future<void> _load(String emoji) async {
    ui.Image? image;
    try {
      final bytes = drawEmoji(emoji);
      if (bytes != null) {
        final codec = await ui.instantiateImageCodec(bytes);
        image = (await codec.getNextFrame()).image;
        codec.dispose();
      }
    } catch (_) {
      // Falls back to the normal emoji below.
    }
    _ready[emoji] = image;
    _loading.remove(emoji);
  }

  @override
  void initState() {
    super.initState();
    if (_ready.containsKey(widget.emoji)) return;
    (_loading[widget.emoji] ??= _load(widget.emoji)).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final emoji = widget.emoji;
    if (_ready.containsKey(emoji) && _ready[emoji] == null) {
      return Text(emoji, style: TextStyle(fontSize: widget.fontSize));
    }
    return Semantics(
      label: emoji,
      child: SizedBox.square(
        dimension: widget.fontSize * 1.2,
        child: RawImage(
            image: _ready[emoji],
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium),
      ),
    );
  }
}
