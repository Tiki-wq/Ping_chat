import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// Flutter draws emojis in browsers with Google's font. Apple devices have
/// Apple's own font, so there the browser draws them instead.
final bool drawsAppleEmoji = defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

const _size = 160;
const _font = '"Apple Color Emoji"';

/// A square PNG of one emoji, or null if this device doesn't have it.
Uint8List? drawEmoji(String emoji) {
  final canvas = web.HTMLCanvasElement()
    ..width = _size
    ..height = _size;
  final context = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
  if (context == null) return null;

  context.font = '100px $_font';
  final normal = context.measureText('😀').width;
  final width = context.measureText(emoji).width;
  // An emoji that is too new for the device comes out as several pictures.
  if (width == 0 || width > normal * 1.5) return null;

  context
    ..font = '${100 * (_size - 8) / normal}px $_font'
    ..textAlign = 'center'
    ..textBaseline = 'alphabetic';
  final box = context.measureText(emoji);
  final y =
      (_size + box.actualBoundingBoxAscent - box.actualBoundingBoxDescent) / 2;
  context.fillText(emoji, _size / 2, y);
  return base64Decode(canvas.toDataURL('image/png').split(',').last);
}
