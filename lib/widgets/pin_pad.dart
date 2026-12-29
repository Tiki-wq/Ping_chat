import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chat_locks.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import 'emoji_text.dart';
import 'menu.dart';
import 'motion.dart';

/// Asks for the PIN, or lets you choose one the first time. True if it is
/// right.
Future<bool> askForPin(BuildContext context, ChatService service,
    {String title = 'Enter your chat PIN'}) async {
  final locks = ChatLocks.instance;
  if (!locks.hasPin) return choosePin(context);
  final result = await showPingSheet<String>(
    context,
    title: title,
    builder: (sheet) => PinPad(
      check: (pin) => locks.check(pin)
          ? null
          : locks.waitLeft > Duration.zero
              ? _waitText()
              : 'That PIN is not right.',
      onForgot: () => Navigator.pop(sheet, 'forgot'),
    ),
  );
  if (result != 'forgot' || !context.mounted) return result != null;
  return _forgot(context, service);
}

String _waitText() {
  final seconds = ChatLocks.instance.waitLeft.inSeconds + 1;
  return 'Too many tries. Wait $seconds seconds.';
}

/// Asks for a new PIN twice.
Future<bool> choosePin(BuildContext context) async {
  final first = await showPingSheet<String>(
    context,
    title: 'Choose a chat PIN',
    message: 'It opens your hidden and locked chats on all your devices. Use '
        'one that is not your phone’s.',
    builder: (_) => PinPad(check: (_) => null),
  );
  if (first == null || !context.mounted) return false;
  final again = await showPingSheet<String>(
    context,
    title: 'Type it again',
    builder: (_) => PinPad(
        check: (pin) => pin == first ? null : 'That is not the same PIN.'),
  );
  if (again == null) return false;
  try {
    await ChatLocks.instance.setPin(again).timeout(const Duration(seconds: 12));
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not save your PIN. Please try again.')));
    }
    return false;
  }
}

Future<bool> _forgot(BuildContext context, ChatService service) async {
  final messenger = ScaffoldMessenger.of(context);
  final password = await askForText(context,
      title: 'Forgot your PIN?',
      message: 'Type the password of your Ping account to choose a new one.',
      value: '',
      maxLength: 200,
      isSecret: true,
      action: 'Continue');
  if (password == null || password.isEmpty) return false;
  try {
    await service.checkPassword(password);
  } catch (e) {
    messenger.showSnackBar(SnackBar(
        content: Text(e is ChatException
            ? e.message
            : 'Could not check your password. Please try again.')));
    return false;
  }
  return context.mounted && await choosePin(context);
}

/// Hides a chat, or brings it back. Notifications about a hidden chat never
/// say who it is or what they wrote.
Future<void> toggleHidden(
    BuildContext context, ChatService service, Conversation chat,
    {bool stayOpen = false}) async {
  final locks = ChatLocks.instance;
  final messenger = ScaffoldMessenger.of(context);
  if (locks.isHidden(chat.id)) {
    if (locks.needsPin(chat.id) && !await askForPin(context, service)) return;
    await locks.setHidden(chat.id, false);
    return;
  }
  if (!locks.hasPin && !await choosePin(context)) return;
  await locks.setHidden(chat.id, true, stayOpen: stayOpen);
  messenger
    ..clearSnackBars()
    ..showSnackBar(const SnackBar(
        content: Text('Chat hidden. Find it in Me, under Hidden chats.')));
}

Future<void> toggleLocked(
    BuildContext context, ChatService service, Conversation chat,
    {bool stayOpen = false}) async {
  final locks = ChatLocks.instance;
  if (locks.isLocked(chat.id)) {
    if (await askForPin(context, service)) {
      await locks.setLocked(chat.id, false);
    }
    return;
  }
  if (!locks.hasPin && !await choosePin(context)) return;
  await locks.setLocked(chat.id, true, stayOpen: stayOpen);
}

/// Four dots and the numbers. Closes with the PIN once [check] finds nothing
/// wrong with it.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.check, this.onForgot});

  /// What is wrong, or null.
  final String? Function(String pin) check;
  final VoidCallback? onForgot;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  String? _error;

  Future<void> _add(String digit) async {
    if (_pin.length >= ChatLocks.pinLength) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += digit;
      _error = null;
    });
    if (_pin.length < ChatLocks.pinLength) return;
    // Shows the last dot first.
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!mounted) return;
    final error = widget.check(_pin);
    if (error == null) {
      Navigator.pop(context, _pin);
      return;
    }
    HapticFeedback.heavyImpact();
    setState(() {
      _pin = '';
      _error = error;
    });
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final typed = event.character ?? '';
    if (RegExp(r'^[0-9]$').hasMatch(typed)) {
      _add(typed);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _button(AppColors colors, String label, VoidCallback onTap,
          {IconData? icon}) =>
      Pressable(
        label: label,
        onTap: onTap,
        child: Container(
          width: 68,
          height: 68,
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: icon == null ? colors.field : Colors.transparent),
          child: icon == null
              ? Text(label, style: TextStyle(fontSize: 27, color: colors.text))
              : Icon(icon, size: 26, color: colors.text),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
        child: Column(
          children: [
            Semantics(
              label: '${_pin.length} of ${ChatLocks.pinLength} numbers typed',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < ChatLocks.pinLength; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 15,
                      height: 15,
                      margin: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < _pin.length
                            ? AppColors.accent
                            : Colors.transparent,
                        border: Border.all(
                            color: i < _pin.length
                                ? AppColors.accent
                                : colors.secondary,
                            width: 1.6),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 28,
              child: Text(_error ?? '',
                  style:
                      const TextStyle(fontSize: 15, color: AppColors.danger)),
            ),
            for (final row in const ['123', '456', '789'])
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final digit in row.characters)
                    _button(colors, digit, () => _add(digit)),
                ],
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(width: 92),
                _button(colors, '0', () => _add('0')),
                _button(colors, 'Delete', _back,
                    icon: CupertinoIcons.delete_left),
              ],
            ),
            if (widget.onForgot != null)
              TextButton(
                onPressed: widget.onForgot,
                child: Text('Forgot PIN?',
                    style: TextStyle(fontSize: 16, color: colors.tint)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Covers a chat until the PIN is typed.
class LockedCover extends StatefulWidget {
  const LockedCover({super.key, required this.service, required this.chatId});

  final ChatService service;
  final String chatId;

  @override
  State<LockedCover> createState() => _LockedCoverState();
}

class _LockedCoverState extends State<LockedCover> {
  @override
  void initState() {
    super.initState();
    // After the page has slid in.
    Timer(const Duration(milliseconds: 450), () {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) _ask();
    });
  }

  Future<void> _ask() async {
    if (await askForPin(context, widget.service)) {
      ChatLocks.instance.open(widget.chatId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ColoredBox(
      color: colors.background,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: colors.field),
                child: Icon(CupertinoIcons.lock_fill,
                    size: 38, color: colors.tint),
              ),
              const SizedBox(height: 18),
              EmojiText('This chat is locked',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: colors.text)),
              const SizedBox(height: 22),
              SizedBox(width: 220, child: BigButton('Unlock', onTap: _ask)),
            ],
          ),
        ),
      ),
    );
  }
}
