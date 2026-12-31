import 'package:flutter/material.dart';

import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/menu.dart';

/// Opens from the link in a "forgot password" email.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _password = TextEditingController();
  bool _shows = false, _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_password.text.length < 8) {
      setState(() => _error = 'Use at least 8 characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.changePassword(_password.text);
    } on ChatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Something went wrong. Please try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const Text('Choose a new password',
                    style:
                        TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text('You use it to sign in from now on.',
                    style: TextStyle(fontSize: 16, color: colors.secondary)),
                const SizedBox(height: 20),
                TextField(
                  controller: _password,
                  obscureText: !_shows,
                  autofocus: true,
                  autofillHints: const [AutofillHints.newPassword],
                  onSubmitted: (_) => _busy ? null : _save(),
                  decoration: InputDecoration(
                    labelText: 'New password',
                    errorText: _error,
                    errorMaxLines: 3,
                    suffixIcon: IconButton(
                      tooltip: _shows ? 'Hide password' : 'Show password',
                      onPressed: () => setState(() => _shows = !_shows),
                      icon: Icon(_shows
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                BigButton(_busy ? 'Saving…' : 'Save',
                    onTap: _busy ? null : _save),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
