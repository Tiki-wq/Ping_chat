import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/own_stickers.dart';

void main() {
  test('a look survives the trip', () {
    const look = StickerLook(
        shape: StickerShape.heart, zoom: 1.5, x: -0.25, y: 1, words: 'Omo | !');
    final back = StickerLook.parse(look.encode())!;
    expect(back.encode(), look.encode());
    expect(back.words, 'Omo | !');
  });

  test('strange looks do no harm', () {
    expect(StickerLook.parse(null), isNull);
    expect(StickerLook.parse('laugh'), isNull);
    expect(StickerLook.parse('own|heart'), isNull);
    final odd = StickerLook.parse('own|star|NaN|900|-Infinity|${'x' * 500}')!;
    expect(odd.shape, StickerShape.round);
    expect(odd.zoom, 1);
    expect(odd.x, 1);
    expect(odd.y, 0);
    expect(odd.words.length, StickerLook.maxWords);
  });
}
