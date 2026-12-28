import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../people.dart';
import 'emoji_text.dart';

class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.name,
    this.size = 48,
    this.isGroup = false,
    this.userId,
    this.photo,
    this.group,
  });

  /// The right picture for a chat: the other person, or the group.
  Avatar.chat(Conversation chat, String myId, {super.key, this.size = 48})
      : name = chat.titleFor(myId),
        isGroup = chat.isGroup,
        group = chat.isGroup ? chat : null,
        userId = chat.isGroup || chat.members.length < 2
            ? null
            : chat.othersThan(myId).first,
        photo = null;

  final String name;
  final double size;
  final bool isGroup;

  /// Whose photo to show. Without one, or until it loads, you see initials.
  final String? userId;

  /// A photo to show right away, such as one that is not saved yet.
  final Uint8List? photo;
  final Conversation? group;

  static const _colors = [
    Color(0xFF7A5AF8),
    Color(0xFF0E9384),
    Color(0xFFDD6B20),
    Color(0xFFD6336C),
    Color(0xFF2E7D32),
    Color(0xFF3B6FB6),
  ];

  @override
  Widget build(BuildContext context) {
    final id = userId;
    final chat = group;
    if (id == null && chat == null) return _circle(photo);
    return ListenableBuilder(
      listenable: People.instance,
      builder: (_, __) => _circle(chat != null
          ? People.instance.groupPhoto(chat)
          : People.instance.find(id!)?.photo),
    );
  }

  Widget _circle(Uint8List? picture) {
    if (picture != null) {
      return ClipOval(
        child: Image.memory(
          picture,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (_, __, ___) => _initials(),
        ),
      );
    }
    return _initials();
  }

  Widget _initials() {
    final words = name.trim().split(RegExp(r'\s+'));
    final initials = words
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => String.fromCharCode(w.runes.first).toUpperCase())
        .join();
    final seed = name.codeUnits.fold<int>(0, (sum, c) => sum + c);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _colors[seed % _colors.length],
        shape: BoxShape.circle,
      ),
      child: isGroup
          ? Icon(CupertinoIcons.person_2_fill,
              color: Colors.white, size: size * 0.48)
          : EmojiText(
              initials,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.38,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}
