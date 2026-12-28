import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/chat_service.dart';
import '../theme.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_creating) {
        await widget.service.signUp(
          name: _name.text.trim(),
          username: _username.text.trim().toLowerCase(),
          email: _email.text.trim(),
          password: _password.text,
        );
      } else {
        await widget.service
            .signIn(email: _email.text.trim(), password: _password.text);
      }
    } on ChatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Something went wrong. Please try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Type your email first, then tap again.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.resetPassword(email);
      if (!mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => CupertinoAlertDialog(
          title: const Text('Check your email'),
          content: Text('If $email has a Ping account, we sent a link to '
              'choose a new password. Look in your spam folder too.'),
          actions: [
            CupertinoDialogAction(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('OK')),
          ],
        ),
      );
    } on ChatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Could not send the email. Please try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _input(
    TextEditingController controller,
    String label, {
    required String? Function(String) check,
    TextInputType? keyboard,
    bool secret = false,
    Iterable<String>? autofill,
  }) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        obscureText: secret,
        keyboardType: keyboard,
        autofillHints: autofill,
        autocorrect: false,
        textInputAction: TextInputAction.next,
        validator: (value) => check(value ?? ''),
        onFieldSubmitted: secret ? (_) => _submit() : null,
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: colors.field,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Image.asset('assets/logo.png',
                            width: 84, height: 84, excludeFromSemantics: true),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _creating ? 'Create your account' : 'Sign in to Ping',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: colors.text),
                      ),
                      if (widget.service.isDemo) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Demo mode: any details will work.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.secondary),
                        ),
                      ],
                      const SizedBox(height: 28),
                      if (_creating) ...[
                        _input(_name, 'Your name',
                            autofill: const [AutofillHints.name],
                            check: (v) =>
                                v.trim().isEmpty || v.trim().length > 40
                                    ? 'Enter a name of up to 40 characters'
                                    : null),
                        _input(_username, 'Username',
                            autofill: const [AutofillHints.newUsername],
                            check: (v) => RegExp(r'^[a-z0-9_]{3,20}$')
                                    .hasMatch(v.trim().toLowerCase())
                                ? null
                                : '3 to 20 letters, numbers or underscores'),
                      ],
                      _input(_email, 'Email',
                          keyboard: TextInputType.emailAddress,
                          autofill: const [AutofillHints.email],
                          check: (v) =>
                              v.contains('@') ? null : 'Enter your email'),
                      _input(_password, 'Password',
                          secret: true,
                          autofill: [
                            _creating
                                ? AutofillHints.newPassword
                                : AutofillHints.password
                          ],
                          check: (v) => v.length >= 8 || !_creating
                              ? null
                              : 'Use at least 8 characters'),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(_error!,
                              style: const TextStyle(color: AppColors.danger)),
                        ),
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: _busy ? null : _submit,
                          child: _busy
                              ? const CupertinoActivityIndicator()
                              : Text(_creating ? 'Create account' : 'Sign in',
                                  style: const TextStyle(fontSize: 17)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (!_creating)
                        TextButton(
                          onPressed: _busy ? null : _forgot,
                          child: const Text('Forgot password?'),
                        ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _creating = !_creating;
                                  _error = null;
                                }),
                        child: Text(_creating
                            ? 'I already have an account'
                            : 'Create a new account'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
