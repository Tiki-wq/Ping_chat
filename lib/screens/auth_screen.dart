import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../password_strength.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/photo_picker.dart';

/// What is known about the username being typed.
enum _NameState { unknown, checking, free, taken }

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
  Uint8List? _photo;
  bool _showsPassword = false;

  /// Every name is looked up once, and only after a pause in typing.
  final Map<String, bool> _taken = {};
  Timer? _nameTimer;
  _NameState _nameState = _NameState.unknown;

  static final _validName = RegExp(r'^[a-z0-9_]{3,20}$');

  String get _wanted => _username.text.trim().toLowerCase();

  void _nameChanged(String _) {
    _nameTimer?.cancel();
    final name = _wanted;
    final known = _taken[name];
    if (!_validName.hasMatch(name) || known != null) {
      setState(() => _nameState = known == null
          ? _NameState.unknown
          : known
              ? _NameState.taken
              : _NameState.free);
      return;
    }
    setState(() => _nameState = _NameState.checking);
    _nameTimer = Timer(const Duration(milliseconds: 600), () => _look(name));
  }

  Future<void> _look(String name) async {
    var state = _NameState.unknown;
    try {
      final taken = await widget.service
          .isUsernameTaken(name)
          .timeout(const Duration(seconds: 8));
      _taken[name] = taken;
      state = taken ? _NameState.taken : _NameState.free;
    } catch (_) {
      // Creating the account checks it again, so nothing is lost.
    }
    if (mounted && name == _wanted) setState(() => _nameState = state);
  }

  Widget? _nameSign(AppColors colors) => switch (_nameState) {
        _NameState.unknown => null,
        _NameState.checking => const CupertinoActivityIndicator(radius: 9),
        _NameState.free => Icon(CupertinoIcons.checkmark_circle_fill,
            color: _good(colors), size: 22),
        _NameState.taken => const Icon(CupertinoIcons.xmark_circle_fill,
            color: AppColors.danger, size: 22),
      };

  Color _good(AppColors colors) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF4CC97E)
          : const Color(0xFF1B8549);

  Widget _strength(AppColors colors) {
    if (_password.text.isEmpty) return const SizedBox.shrink();
    final strength = strengthOf(_password.text,
        own: [..._name.text.split(' '), _wanted, _email.text.split('@').first]);
    final color = switch (strength) {
      PasswordStrength.weak => AppColors.danger,
      PasswordStrength.okay => const Color(0xFFD98200),
      PasswordStrength.strong => _good(colors),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (final step in PasswordStrength.values)
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 5,
                    margin: EdgeInsets.only(
                        right: step == PasswordStrength.strong ? 0 : 6),
                    decoration: BoxDecoration(
                      color:
                          step.index <= strength.index ? color : colors.field,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text('Password: ${strength.label}',
                style: TextStyle(fontSize: 13, color: colors.secondary)),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _nameTimer?.cancel();
    _name.dispose();
    _username.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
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
        // The account is there, so a photo that fails can be added later.
        if (_photo != null) {
          await widget.service
              .updateProfile(name: _name.text.trim(), bio: '', photo: _photo)
              .catchError((Object _) {
            messenger.showSnackBar(const SnackBar(
                content: Text('Your photo was not saved. You can add it in '
                    'the Me tab.')));
          });
        }
      } else {
        await widget.service
            .signIn(email: _email.text.trim(), password: _password.text);
      }
    } on ChatException catch (e) {
      _error = e.message;
      // Somebody may have taken the name just now.
      _taken.clear();
      _nameState = _NameState.unknown;
    } catch (_) {
      _error = 'Something went wrong. Please try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickPhoto() async {
    final picked = await pickSmallPhoto(context, hasPhoto: _photo != null);
    if (picked != null && mounted) setState(() => _photo = picked.bytes);
  }

  Widget _photoButton(AppColors colors) => Center(
        child: Pressable(
          label: _photo == null
              ? 'Add a profile picture'
              : 'Change your profile picture',
          onTap: _busy ? null : _pickPhoto,
          child: Column(
            children: [
              Container(
                width: 92,
                height: 92,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: colors.field),
                child: _photo == null
                    ? Icon(CupertinoIcons.camera_fill,
                        color: colors.secondary, size: 30)
                    : Avatar(name: '', size: 92, photo: _photo),
              ),
              const SizedBox(height: 8),
              Text(_photo == null ? 'Add a profile picture' : 'Change photo',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.tint)),
              const SizedBox(height: 18),
            ],
          ),
        ),
      );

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
      await showPingSheet<void>(
        context,
        title: 'Check your email',
        message: 'If $email has a Ping account, we sent a link to choose a '
            'new password. Look in your spam folder too.',
        builder: (sheet) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: BigButton('OK', onTap: () => Navigator.pop(sheet)),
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
    ValueChanged<String>? onChanged,
    Widget? suffix,
    String? helper,
  }) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: helper == null ? 12 : 20),
      child: TextFormField(
        controller: controller,
        obscureText: secret && !_showsPassword,
        enableSuggestions: !secret,
        onChanged: onChanged,
        keyboardType: keyboard,
        autofillHints: autofill,
        autocorrect: false,
        textInputAction: secret ? TextInputAction.done : TextInputAction.next,
        validator: (value) => check(value ?? ''),
        onFieldSubmitted: secret ? (_) => _submit() : null,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          suffixIcon: suffix,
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

  /// Everybody had to sign in again after the move to Supabase. The note about
  /// it goes away by itself.
  static final _noteUntil = DateTime(2027, 1, 15);

  Widget _movedNote(AppColors colors) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.field,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Used Ping before?',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colors.text)),
            const SizedBox(height: 4),
            Text(
              'Ping got an upgrade, so everyone signs in again. Use the same '
              'email and password as before. Your chats and friends are still '
              'here.',
              style: TextStyle(
                  fontSize: 15, height: 1.35, color: colors.secondary),
            ),
          ],
        ),
      );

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
                      if (!_creating &&
                          !widget.service.isDemo &&
                          DateTime.now().isBefore(_noteUntil)) ...[
                        const SizedBox(height: 20),
                        _movedNote(colors),
                      ],
                      const SizedBox(height: 28),
                      if (_creating) ...[
                        _photoButton(colors),
                        _input(_name, 'Your name',
                            autofill: const [AutofillHints.name],
                            check: (v) =>
                                v.trim().isEmpty || v.trim().length > 40
                                    ? 'Enter a name of up to 40 characters'
                                    : null),
                        _input(_username, 'Username',
                            autofill: const [AutofillHints.newUsername],
                            onChanged: _nameChanged,
                            suffix: _nameSign(colors) == null
                                ? null
                                : SizedBox(
                                    width: 48,
                                    child: Center(child: _nameSign(colors))),
                            helper: switch (_nameState) {
                              _NameState.free => '@$_wanted is available',
                              _NameState.taken =>
                                '@$_wanted is taken. Try another one.',
                              _ => null,
                            },
                            check: (v) => !_validName
                                    .hasMatch(v.trim().toLowerCase())
                                ? '3 to 20 letters, numbers or underscores'
                                : _taken[_wanted] ?? false
                                    ? 'That username is taken. Try another one.'
                                    : null),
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
                          onChanged: _creating ? (_) => setState(() {}) : null,
                          suffix: IconButton(
                            tooltip: _showsPassword
                                ? 'Hide password'
                                : 'Show password',
                            onPressed: () => setState(
                                () => _showsPassword = !_showsPassword),
                            icon: Icon(
                                _showsPassword
                                    ? CupertinoIcons.eye_slash
                                    : CupertinoIcons.eye,
                                size: 22,
                                color: colors.secondary),
                          ),
                          check: (v) => !_creating
                              ? null
                              : v.length < 8
                                  ? 'Use at least 8 characters'
                                  : isTooCommon(v)
                                      ? 'Too easy to guess. Try a few words.'
                                      : null),
                      if (_creating) _strength(colors),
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
                                  _showsPassword = false;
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
