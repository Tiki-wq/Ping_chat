import 'dart:ui' as ui;

/// Installed apps already use the emojis of the phone.
const bool drawsOwnEmojis = false;

Future<EmojiPicture?> emojiPicture(String emoji, int pixels) async => null;

class EmojiPicture {
  const EmojiPicture(this.image, this.widthPerSize);

  final ui.Image image;
  final double widthPerSize;
}
