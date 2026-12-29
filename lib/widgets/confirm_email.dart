import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/chat_service.dart';
import '../theme.dart';
import 'info_strip.dart';
import 'menu.dart';

/// Asks people to confirm their email, until they have. Shows [child] when
/// there is nothing to confirm, or after closing it.
class ConfirmEmailStrip extends StatefulWidget {
  const ConfirmEmailStrip(
      {super.key, required this.service, required this.child});

  final ChatService service;
  final Widget child;

  @override
  State<ConfirmEmailStrip> createState() => _ConfirmEmailStripState();
}

class _ConfirmEmailStripState extends State<ConfirmEmailStrip>
    with WidgetsBindingObserver {
  /// Closed until Ping is opened again. It stays in the Me tab.
  static String? _closedFor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// You come back from your mail app with the link opened.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  void _check() {
    if (widget.service.unconfirmedEmail.value == null) return;
    widget.service.checkEmailConfirmed().ignore();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: widget.service.unconfirmedEmail,
        builder: (context, email, _) => email == null || email == _closedFor
            ? widget.child
            : InfoStrip(
                leading: Icon(CupertinoIcons.envelope_fill,
                    size: 26, color: AppColors.accent),
                text: 'Please confirm your email',
                button: 'Confirm',
                onTap: () => confirmEmail(context, widget.service),
                onClose: () => setState(() => _closedFor = email),
              ),
      );
}

Future<void> confirmEmail(BuildContext context, ChatService service) =>
    showPingSheet<void>(
      context,
      title: 'Confirm your email',
      builder: (sheet) => _ConfirmEmail(service: service),
    );

class _ConfirmEmail extends StatefulWidget {
  const _ConfirmEmail({required this.service});

  final ChatService service;

  @override
  State<_ConfirmEmail> createState() => _ConfirmEmailState();
}

class _ConfirmEmailState extends State<_ConfirmEmail> {
  late final String _email = widget.service.unconfirmedEmail.value ?? '';
  late bool _sent = widget.service.confirmationSent;
  bool _changing = false;
  bool _busy = false;
  String? _error;
  String? _note;
  final _newEmail = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _newEmail.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      await work();
    } on ChatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'That did not work. Check your connection and try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _send() => _run(() async {
        await widget.service.sendConfirmation();
        if (_sent) _note = 'A new link is on its way.';
        _sent = true;
      });

  Future<void> _check() => _run(() async {
        final navigator = Navigator.of(context);
        final messenger = ScaffoldMessenger.of(context);
        await widget.service.checkEmailConfirmed();
        if (!mounted) return;
        if (widget.service.unconfirmedEmail.value != null) {
          _error = 'It is not confirmed yet. Open the link in the email first.';
          return;
        }
        navigator.pop();
        messenger.showSnackBar(
            const SnackBar(content: Text('Your email is confirmed.')));
      });

  Future<void> _change() async {
    final email = _newEmail.text.trim();
    if (!email.contains('@') || _password.text.isEmpty) {
      setState(() => _error = 'Enter your new email and your password.');
      return;
    }
    await _run(() async {
      await widget.service.changeEmail(email, _password.text);
      _password.clear();
      _changing = false;
      _sent = true;
      _note = 'We sent a link to $email. Your email changes when you open it. '
          'Then sign in to Ping again with the new one.';
    });
  }

  Widget _field(TextEditingController controller, String label,
          {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          obscureText: secret,
          autocorrect: false,
          keyboardType: secret ? null : TextInputType.emailAddress,
          autofillHints: [
            secret ? AutofillHints.password : AutofillHints.email
          ],
          textInputAction: secret ? TextInputAction.done : TextInputAction.next,
          onSubmitted: secret ? (_) => _change() : null,
          decoration: InputDecoration(
            labelText: label,
            filled: true,
            fillColor: AppColors.of(context).field,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final note = _note;
    final error = _error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _changing
                ? 'We send a link to your new email. Nothing changes until you '
                    'open it.'
                : note ??
                    (_sent
                        ? 'Open the link we sent to $_email. Look in your spam '
                            'folder too.'
                        : 'We will send a link to $_email. If you ever forget '
                            'your password, this email is how you get back in.'),
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: 15, height: 1.4, color: colors.secondary),
          ),
          const SizedBox(height: 16),
          if (_changing) ...[
            _field(_newEmail, 'New email'),
            _field(_password, 'Your password', secret: true),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.danger)),
            ),
          if (_changing) ...[
            BigButton('Send the link', onTap: _busy ? null : _change),
            const SizedBox(height: 10),
            BigButton('Back',
                quiet: true,
                onTap: _busy
                    ? null
                    : () => setState(() {
                          _changing = false;
                          _error = null;
                        })),
          ] else ...[
            if (_sent) ...[
              BigButton('I have opened it', onTap: _busy ? null : _check),
              const SizedBox(height: 10),
            ],
            BigButton(_sent ? 'Send it again' : 'Send the link',
                quiet: _sent, onTap: _busy ? null : _send),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _changing = true;
                        _error = null;
                      }),
              child: const Text('Use a different email'),
            ),
          ],
        ],
      ),
    );
  }
}
