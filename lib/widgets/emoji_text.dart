import 'package:flutter/material.dart';

import '../emoji_picture.dart';

final _emoji = RegExp(
    r'\p{Emoji_Presentation}|\p{Regional_Indicator}|\ufe0f|\u20e3',
    unicode: true);

/// Text whose emojis look like the ones of the phone, on the website too.
class EmojiText extends StatelessWidget {
  const EmojiText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.after,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Follows the text on the same line.
  final InlineSpan? after;

  @override
  Widget build(BuildContext context) {
    final size = (style ?? DefaultTextStyle.of(context).style).fontSize ?? 14.0;
    return Text.rich(
      TextSpan(children: [
        if (drawsOwnEmojis && _emoji.hasMatch(text))
          ..._split(size)
        else
          TextSpan(text: text),
        if (after != null) after!,
      ]),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }

  List<InlineSpan> _split(double size) {
    final spans = <InlineSpan>[];
    final plain = StringBuffer();
    void flush() {
      if (plain.isEmpty) return;
      spans.add(TextSpan(text: plain.toString()));
      plain.clear();
    }

    for (final letter in text.characters) {
      if (_emoji.hasMatch(letter)) {
        flush();
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: _Emoji(letter, size, key: ValueKey('$size $letter')),
        ));
      } else {
        plain.write(letter);
      }
    }
    flush();
    return spans;
  }
}

class _Emoji extends StatefulWidget {
  const _Emoji(this.emoji, this.size, {super.key});

  final String emoji;
  final double size;

  @override
  State<_Emoji> createState() => _EmojiState();
}

class _EmojiState extends State<_Emoji> {
  EmojiPicture? _picture;
  bool _failed = false;
  int _pixels = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pixels = (MediaQuery.textScalerOf(context).scale(widget.size) *
            MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(8, 400);
    if (pixels == _pixels) return;
    _pixels = pixels;
    emojiPicture(widget.emoji, pixels).then((picture) {
      if (!mounted || pixels != _pixels) return;
      setState(() {
        _picture = picture;
        _failed = picture == null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Text(widget.emoji,
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: widget.size));
    }
    return Semantics(
      label: widget.emoji,
      child: SizedBox(
        width: widget.size * (_picture?.widthPerSize ?? 1.2),
        height: widget.size * 1.25,
        child: _picture == null
            ? null
            : RawImage(
                image: _picture!.image,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium),
      ),
    );
  }
}
