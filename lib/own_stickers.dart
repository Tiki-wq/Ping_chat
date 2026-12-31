import 'package:flutter/foundation.dart';

import 'services/chat_service.dart';

enum StickerShape {
  round('Rounded'),
  circle('Circle'),
  heart('Heart'),
  flower('Flower'),

  /// For pictures that are cut out already.
  none('As it is');

  const StickerShape(this.label);

  final String label;
}

/// How a photo becomes a sticker. It travels with the message as a short text,
/// next to the photo, so the photo itself stays small.
class StickerLook {
  const StickerLook({
    this.shape = StickerShape.round,
    this.zoom = 1,
    this.x = 0,
    this.y = 0,
    this.words = '',
  });

  static const maxWords = 20;
  static const maxZoom = 3.0;

  final StickerShape shape;
  final double zoom;

  /// Which part of the photo shows, from -1 to 1.
  final double x;
  final double y;
  final String words;

  StickerLook copyWith(
          {StickerShape? shape,
          double? zoom,
          double? x,
          double? y,
          String? words}) =>
      StickerLook(
          shape: shape ?? this.shape,
          zoom: (zoom ?? this.zoom).clamp(1, maxZoom),
          x: (x ?? this.x).clamp(-1, 1),
          y: (y ?? this.y).clamp(-1, 1),
          words: words ?? this.words);

  String encode() => [
        'own',
        shape.name,
        for (final n in [zoom, x, y]) n.toStringAsFixed(2),
        words,
      ].join('|');

  /// Null if this is one of Ping's own stickers, or nothing that makes sense.
  static StickerLook? parse(String? text) {
    if (text == null || !text.startsWith('own|')) return null;
    final parts = text.split('|');
    if (parts.length < 6) return null;
    double number(int i, double or) {
      final n = double.tryParse(parts[i]) ?? or;
      return n.isFinite ? n : or;
    }

    final words = parts.sublist(5).join('|').replaceAll(RegExp(r'\s+'), ' ');
    return const StickerLook().copyWith(
        shape: StickerShape.values.asNameMap()[parts[1]],
        zoom: number(2, 1),
        x: number(3, 0),
        y: number(4, 0),
        words: String.fromCharCodes(words.runes.take(maxWords)));
  }
}

class OwnSticker {
  const OwnSticker({required this.id, required this.look, required this.photo});

  final String id;
  final StickerLook look;
  final Uint8List photo;
}

/// The stickers you made or kept. They are saved with your account.
class OwnStickers extends ChangeNotifier {
  OwnStickers._();

  static final OwnStickers instance = OwnStickers._();
  static const most = 40;

  /// Bigger photos would make every chat slow to open.
  static const maxBytes = 250 * 1024;

  ChatService? _service;
  String? _userId;
  List<OwnSticker>? _all;
  bool _loading = false;

  /// The newest first. Null while they load.
  List<OwnSticker>? get all => _all;
  bool get isFull => (_all?.length ?? 0) >= most;

  void start(ChatService service) => _service = service;

  Future<void> load() async {
    final service = _service, me = service?.me?.id;
    if (service == null || me == null || _loading) return;
    if (_userId != me) {
      _userId = me;
      _all = null;
    } else if (_all != null) {
      return;
    }
    _loading = true;
    try {
      final found = await service.loadStickers();
      if (me == _userId) _all = found;
    } catch (_) {
      // The rest of the stickers work without them. The next opening tries
      // again.
    }
    _loading = false;
    notifyListeners();
  }

  Future<OwnSticker> add(StickerLook look, Uint8List photo) async {
    await load();
    final sticker = OwnSticker(
        id: '${DateTime.now().millisecondsSinceEpoch}',
        look: look,
        photo: photo);
    await _service!.saveSticker(sticker);
    _all = [sticker, ...?_all];
    notifyListeners();
    return sticker;
  }

  Future<void> remove(OwnSticker sticker) async {
    await _service!.deleteSticker(sticker.id);
    _all = [
      for (final s in _all ?? const <OwnSticker>[])
        if (s.id != sticker.id) s,
    ];
    notifyListeners();
  }
}
