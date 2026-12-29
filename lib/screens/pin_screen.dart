import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/chat_service.dart';
import '../theme.dart';

/// Asks for the PIN of your hidden chats. If there is none yet, it asks you
/// to make one. True if the right PIN was given.
Future<bool> unlockHidden(BuildContext context, ChatService service) async =>
    await Navigator.of(context).push(CupertinoPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => PinScreen(service: service),
    )) ??
    false;

class PinScreen extends StatefulWidget {
  const PinScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  static const _length = 4;

  /// Wrong tries, kept while Ping is open so closing this screen is no way
  /// around the wait.
  static int _wrong = 0;
  static DateTime? _waitUntil;

  final _pin = TextEditingController();
  final _focus = FocusNode();
  late bool _making = !widget.service.hidden.value.hasPin;

  /// The new PIN, while you type it for the second time.
  String? _first;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _again(String? error) {
    _pin.clear();
    setState(() {
      _error = error;
      _busy = false;
    });
    _focus.requestFocus();
  }

  Future<void> _changed(String value) async {
    if (value.length < _length || _busy) {
      setState(() => _error = null);
      return;
    }
    if (_making) {
      await _make(value);
    } else {
      _check(value);
    }
  }

  void _check(String pin) {
    final wait = _waitUntil?.difference(DateTime.now()).inSeconds ?? 0;
    if (wait > 0) {
      _again('Too many tries. Wait $wait seconds.');
    } else if (widget.service.hidden.value.matches(pin)) {
      _wrong = 0;
      Navigator.of(context).pop(true);
    } else {
      HapticFeedback.mediumImpact();
      if (++_wrong >= 5) {
        _wrong = 0;
        _waitUntil = DateTime.now().add(const Duration(seconds: 30));
        _again('Too many tries. Wait 30 seconds.');
      } else {
        _again('That is not the right PIN.');
      }
    }
  }

  Future<void> _make(String pin) async {
    final first = _first;
    if (first == null) {
      _first = pin;
      _again(null);
      return;
    }
    if (first != pin) {
      _first = null;
      _again('The two PINs were different. Start again.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.service.setHiddenPin(pin);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      _first = null;
      if (mounted) _again('Could not save your PIN. Please try again.');
    }
  }

  Future<void> _forgot() async {
    final done = await showDialog<bool>(
        context: context,
        builder: (_) => _PasswordDialog(service: widget.service));
    if (done != true || !mounted) return;
    _waitUntil = null;
    _wrong = 0;
    _making = true;
    _first = null;
    _again(null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final title = !_making
        ? 'Enter your PIN'
        : _first == null
            ? 'Make a 4-digit PIN'
            : 'Type it again';
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(CupertinoIcons.xmark, size: 22, color: colors.text),
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 60),
          child: Column(
            children: [
              const Icon(CupertinoIcons.lock_fill,
                  size: 38, color: AppColors.accent),
              const SizedBox(height: 16),
              Text(title,
                  style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      color: colors.text)),
              const SizedBox(height: 8),
              Text(
                  _making
                      ? 'You need it to open your hidden chats.'
                      : 'Your hidden chats are locked.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: colors.secondary)),
              const SizedBox(height: 24),
              SizedBox(
                width: 210,
                child: TextField(
                  controller: _pin,
                  focusNode: _focus,
                  autofocus: true,
                  readOnly: _busy,
                  onChanged: _changed,
                  obscureText: true,
                  autofillHints: null,
                  enableSuggestions: false,
                  autocorrect: false,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(_length),
                  ],
                  style: TextStyle(
                      fontSize: 30, letterSpacing: 14, color: colors.text),
                  decoration: InputDecoration(
                    hintText: '––––',
                    hintStyle: TextStyle(color: colors.secondary),
                    filled: true,
                    fillColor: colors.field,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Text(_error ?? '',
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(fontSize: 15, color: AppColors.danger)),
              ),
              if (!_making)
                TextButton(
                  onPressed: _forgot,
                  child:
                      const Text('Forgot PIN?', style: TextStyle(fontSize: 16)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Your account password is the way back in without the PIN.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.service});

  final ChatService service;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (_password.text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.checkPassword(_password.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ChatException
            ? e.message
            : 'Something went wrong. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Make a new PIN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter the password of your Ping account.'),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              autofocus: true,
              obscureText: true,
              onSubmitted: (_) => _check(),
              decoration: InputDecoration(
                  labelText: 'Password', errorText: _error, errorMaxLines: 3),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: _busy ? null : _check, child: const Text('Continue')),
        ],
      );
}
