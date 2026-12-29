import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import '../truth_or_dare.dart';

/// What the players can do with a card right now. Null hides the button.
class GameActions {
  const GameActions({
    this.status = '',
    this.onPick,
    this.onAnswer,
    this.onAskBack,
    this.askBack = '',
  });

  /// Who picked what, or who everyone is waiting for.
  final String status;
  final ValueChanged<GameStep>? onPick;
  final VoidCallback? onAnswer;
  final VoidCallback? onAskBack;
  final String askBack;
}

/// A card of Truth or dare.
class GameBubble extends StatelessWidget {
  const GameBubble({super.key, required this.message, required this.actions});

  final Message message;
  final GameActions actions;

  static const _dare = Color(0xFFC2410C);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final card = message.game!;
    final isAsk = card.step == GameStep.ask;
    final color = card.step == GameStep.dare ? _dare : AppColors.accent;
    return Container(
      width: 270,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.field,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [color, isAsk ? _dare : color]),
            ),
            child: Row(
              children: [
                Icon(
                    isAsk
                        ? CupertinoIcons.game_controller_solid
                        : card.step == GameStep.dare
                            ? CupertinoIcons.flame_fill
                            : CupertinoIcons.chat_bubble_text_fill,
                    size: 19,
                    color: Colors.white),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(isAsk ? 'Truth or dare?' : card.name,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isAsk)
                  Text(message.text,
                      style: TextStyle(
                          fontSize: 17,
                          height: 1.3,
                          fontWeight: FontWeight.w500,
                          color: colors.text)),
                if (actions.status.isNotEmpty)
                  Text(actions.status,
                      style: TextStyle(fontSize: 15, color: colors.secondary)),
                if (actions.onPick != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _button('Truth', AppColors.accent,
                            () => actions.onPick!(GameStep.truth)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _button('Dare', _dare,
                            () => actions.onPick!(GameStep.dare)),
                      ),
                    ],
                  ),
                ],
                if (actions.onAnswer != null) ...[
                  const SizedBox(height: 14),
                  _button('Answer', color, actions.onAnswer!),
                ],
                if (actions.onAskBack != null)
                  TextButton(
                    onPressed: actions.onAskBack,
                    child: Text(actions.askBack,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _button(String text, Color color, VoidCallback onTap) => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 44),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
        onPressed: onTap,
        child: Text(text,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      );
}
