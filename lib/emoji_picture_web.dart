import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// Flutter draws its own text on websites, with Google's emojis. iPhones and
/// Macs have Apple's, so there each emoji is drawn by the browser instead.
final bool drawsOwnEmojis = const bool.fromEnvironment('OWN_EMOJIS') ||
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

class EmojiPicture {
  const EmojiPicture(this.image, this.widthPerSize);

  final ui.Image image;

  /// How wide the emoji is, compared to the size of the text.
  final double widthPerSize;
}

final _made = <String, Future<EmojiPicture?>>{};

/// [pixels] is the text size on the real screen.
Future<EmojiPicture?> emojiPicture(String emoji, int pixels) =>
    _made['$pixels $emoji'] ??= _make(emoji, pixels);

Future<EmojiPicture?> _make(String emoji, int pixels) async {
  try {
    final canvas = web.HTMLCanvasElement();
    final font = '${pixels}px "Apple Color Emoji", sans-serif';
    var pen = canvas.getContext('2d')! as web.CanvasRenderingContext2D;
    pen.font = font;
    final width = pen.measureText(emoji).width.ceil().clamp(1, pixels * 3);
    final height = (pixels * 1.25).ceil();
    // Changing the size also forgets the font.
    canvas
      ..width = width
      ..height = height;
    pen = canvas.getContext('2d')! as web.CanvasRenderingContext2D;
    pen
      ..font = font
      ..textBaseline = 'middle'
      ..fillText(emoji, 0, height * 0.53);
    final data =
        pen.getImageData(0, 0, width, height).data.toDart.buffer.asUint8List();
    // Flutter wants colours already multiplied by how solid they are.
    final colors = Uint8List(data.length);
    for (var i = 0; i < data.length; i += 4) {
      final solid = data[i + 3];
      colors[i] = data[i] * solid ~/ 255;
      colors[i + 1] = data[i + 1] * solid ~/ 255;
      colors[i + 2] = data[i + 2] * solid ~/ 255;
      colors[i + 3] = solid;
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
        colors, width, height, ui.PixelFormat.rgba8888, done.complete);
    return EmojiPicture(await done.future, width / pixels);
  } catch (_) {
    return null; // Flutter's own emoji is shown instead.
  }
}
