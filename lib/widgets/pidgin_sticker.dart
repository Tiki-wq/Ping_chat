import 'package:flutter/material.dart';

import 'emoji_text.dart';

/// Stickers that Ping draws itself: Pidgin words with a face. They are sent by
/// name, so adding one here is all it takes.
const pidginStickers = <String, (String words, String emoji, int look)>{
  'pidgin_wahala': ('Wahala dey!', '😬', 0),
  'pidgin_nowahala': ('No wahala', '😎', 1),
  'pidgin_howfar': ('How far?', '👋', 2),
  'pidgin_abeg': ('Abeg na', '🙏', 3),
  'pidgin_oya': ('Oya, come!', '🏃', 4),
  'pidgin_nasoo': ('Na so!', '🫡', 5),
  'pidgin_goodmorning': ('You don wake?', '🌞', 0),
  'pidgin_chop': ('Come chop', '🍛', 3),
  'pidgin_sapa': ('Sapa catch me', '💸', 5),
  'pidgin_novex': ('No vex', '🥺', 4),
  'pidgin_gbam': ('Gbam!', '💥', 0),
  'pidgin_idey': ('I dey come', '🚶', 2),
  'pidgin_carrygo': ('Carry go!', '🚀', 1),
  'pidgin_lie': ('Na lie!', '🤥', 4),
  'pidgin_sleep': ('Sleep don catch me', '😴', 2),
  'pidgin_tenks': ('Tenks well well', '💚', 1),
};

const _looks = [
  [Color(0xFFD4303A), Color(0xFF8E1240)],
  [Color(0xFF17803F), Color(0xFF0B5530)],
  [Color(0xFF2F6BFF), Color(0xFF1B3FA8)],
  [Color(0xFFC2500F), Color(0xFF8A2E08)],
  [Color(0xFF7A4DF3), Color(0xFF4A25AD)],
  [Color(0xFF0B7F8C), Color(0xFF084D63)],
];

class PidginSticker extends StatelessWidget {
  const PidginSticker(this.id, {super.key, this.size});

  final String id;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final (words, emoji, look) = pidginStickers[id]!;
    return Semantics(
      label: 'Sticker: $words',
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        // Drawn at one size and then scaled, so it looks the same anywhere.
        child: FittedBox(
          child: MediaQuery.withNoTextScaling(
            child: SizedBox.square(
              dimension: 200,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    top: 8,
                    child:
                        EmojiText(emoji, style: const TextStyle(fontSize: 92)),
                  ),
                  Positioned(
                    left: 6,
                    right: 6,
                    bottom: 16,
                    child: Transform.rotate(
                      angle: look.isEven ? -0.07 : 0.06,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 9, 10, 11),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: _looks[look]),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: Colors.white, width: 5),
                          boxShadow: const [
                            BoxShadow(
                                color: Color(0x40000000),
                                blurRadius: 7,
                                offset: Offset(0, 3)),
                          ],
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(words,
                              maxLines: 1,
                              style: const TextStyle(
                                  fontSize: 31,
                                  height: 1.15,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
