import 'dart:math';
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../theme.dart';
import 'emoji_text.dart';

const reactionChoices = ['❤️', '👍', '👎', '😂', '😮', '🙏'];

/// Shown when a message is held down: everything blurs except that message,
/// with reactions above it and actions below.
///
/// [bubble] is a copy of the message, and [place] is where the real one is on
/// the screen.
Future<void> showMessageActions(
  BuildContext context, {
  required Message message,
  required String myId,
  required Rect place,
  required Widget bubble,
  required ValueChanged<String?> onReact,
  required VoidCallback onReply,
  required VoidCallback onUnsend,
  VoidCallback? onEdit,
  VoidCallback? onForward,
  VoidCallback? onReport,
  VoidCallback? onSave,
  VoidCallback? onTranslate,
  VoidCallback? onKeepSticker,
}) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 220),
    // The page animates itself.
    transitionBuilder: (_, __, ___, child) => child,
    pageBuilder: (page, animation, _) => _HeldMessage(
      animation: CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeIn),
      message: message,
      isMine: message.senderId == myId,
      current: message.reactions[myId],
      place: place,
      bubble: bubble,
      onReact: onReact,
      actions: [
        (CupertinoIcons.reply, 'Reply', onReply, false),
        if (message.text.isNotEmpty)
          (
            CupertinoIcons.doc_on_doc,
            'Copy',
            () => Clipboard.setData(ClipboardData(text: message.text)),
            false
          ),
        if (onTranslate != null)
          (CupertinoIcons.globe, 'Say it in English', onTranslate, false),
        if (onKeepSticker != null)
          (CupertinoIcons.smiley, 'Add to my stickers', onKeepSticker, false),
        if (onSave != null) (CupertinoIcons.bookmark, 'Save', onSave, false),
        if (onForward != null)
          (
            CupertinoIcons.arrowshape_turn_up_right,
            'Forward',
            onForward,
            false
          ),
        if (onEdit != null) (CupertinoIcons.pencil, 'Edit', onEdit, false),
        if (onReport != null) (CupertinoIcons.flag, 'Report', onReport, true),
        if (message.senderId == myId)
          (CupertinoIcons.trash, 'Unsend', onUnsend, true),
      ],
    ),
  );
}

class _HeldMessage extends StatelessWidget {
  const _HeldMessage({
    required this.animation,
    required this.message,
    required this.isMine,
    required this.current,
    required this.place,
    required this.bubble,
    required this.onReact,
    required this.actions,
  });

  final Animation<double> animation;
  final Message message;
  final bool isMine;
  final String? current;
  final Rect place;
  final Widget bubble;
  final ValueChanged<String?> onReact;
  final List<(IconData, String, VoidCallback, bool)> actions;

  static const _reactionsHeight = 58.0;
  static const _menuWidth = 236.0;
  static const _gap = 9.0;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final screen = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final row = 24 + MediaQuery.textScalerOf(context).scale(17) * 1.3;
    final menuHeight = row * actions.length;

    // Move the message only as far as needed to fit everything, and make a
    // very tall one smaller.
    final top = safe.top + 8 + _reactionsHeight + _gap;
    final bottom = screen.height - safe.bottom - 12 - menuHeight - _gap;
    final room = max(80.0, bottom - top);
    final size = place.height > room ? room / place.height : 1.0;
    final height = place.height * size;
    final y = place.top.clamp(top, max(top, bottom - height)).toDouble();
    // The side that stays in place while a tall message shrinks.
    final corner = isMine ? Alignment.topRight : Alignment.topLeft;

    Widget pop(Widget child, Alignment from) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
              scale: Tween(begin: 0.6, end: 1.0).animate(animation),
              alignment: from,
              child: child),
        );

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(context),
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, _) => BackdropFilter(
                filter: ImageFilter.blur(
                    sigmaX: 14 * animation.value, sigmaY: 14 * animation.value),
                child: ColoredBox(
                  color: colors.background
                      .withAlpha((90 * animation.value).round()),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
        AnimatedBuilder(
          animation: animation,
          builder: (context, child) => Positioned(
            left: place.left,
            top: lerpDouble(place.top, y, animation.value),
            width: place.width,
            height: place.height,
            child: Transform.scale(
              scale: lerpDouble(1, size, animation.value),
              alignment: corner,
              child: child,
            ),
          ),
          // Only a picture of the message, so taps on it do nothing.
          child: IgnorePointer(
            child: Material(type: MaterialType.transparency, child: bubble),
          ),
        ),
        Positioned(
          top: y - _gap - _reactionsHeight,
          left: isMine ? null : 12,
          right: isMine ? 12 : null,
          child: pop(_reactions(context, colors, screen.width - 24),
              isMine ? Alignment.bottomRight : Alignment.bottomLeft),
        ),
        Positioned(
          top: y + height + _gap,
          left: isMine ? null : 14,
          right: isMine ? 14 : null,
          width: _menuWidth,
          child: pop(_menu(context, colors),
              isMine ? Alignment.topRight : Alignment.topLeft),
        ),
      ],
    );
  }

  Widget _reactions(BuildContext context, AppColors colors, double width) =>
      Material(
        color: colors.field,
        borderRadius: BorderRadius.circular(32),
        elevation: 6,
        shadowColor: Colors.black38,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final emoji in reactionChoices)
                  Flexible(
                    child: GestureDetector(
                      onTap: () {
                        Navigator.pop(context);
                        onReact(emoji == current ? null : emoji);
                      },
                      child: Container(
                        width: 50,
                        height: _reactionsHeight - 12,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: emoji == current
                              ? AppColors.accent
                              : Colors.transparent,
                        ),
                        child: MediaQuery.withNoTextScaling(
                          child: EmojiText(emoji,
                              style: const TextStyle(fontSize: 26)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );

  Widget _menu(BuildContext context, AppColors colors) => Material(
        color: colors.field,
        borderRadius: BorderRadius.circular(16),
        elevation: 6,
        shadowColor: Colors.black38,
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (icon, label, onTap, isRed) in actions)
              InkWell(
                onTap: () {
                  Navigator.pop(context);
                  onTap();
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 17,
                                height: 1.3,
                                color: isRed ? AppColors.danger : colors.text)),
                      ),
                      Icon(icon,
                          size: 20,
                          color: isRed ? AppColors.danger : colors.text),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
}
