import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/menu.dart';
import '../widgets/profile_pictures.dart';
import 'profile_screen.dart';

/// What everyone sees at ping-chat.masea.com.ng/@username, also without an
/// account.
class PublicProfileScreen extends StatefulWidget {
  const PublicProfileScreen({
    super.key,
    required this.service,
    required this.username,
    this.onEnter,
  });

  final ChatService service;
  final String username;

  /// Goes on to making an account (true) or signing in (false). Null when you
  /// look at your own page.
  final ValueChanged<bool>? onEnter;

  @override
  State<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<PublicProfileScreen> {
  AppUser? _user;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_loading) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final user = await widget.service
          .publicProfile(widget.username)
          .timeout(const Duration(seconds: 12));
      // For the photo at the top. Yours is there already, with more in it.
      if (user != null && user.id != widget.service.me?.id) {
        People.instance.put(user);
      }
      if (mounted) setState(() => _user = user);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final user = _user;
    if (user == null) return _without(colors);
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          ProfileTop(
            user: user,
            onPhoto: user.photo == null
                ? null
                : () => showPhoto(context, user.photo!),
            photoLabel: 'See ${user.name}’s photo',
            leading: widget.onEnter == null
                ? BannerButton(CupertinoIcons.back, 'Back',
                    () => Navigator.of(context).pop())
                : null,
          ),
          const SizedBox(height: 22),
          if (widget.onEnter == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text('This is how others see your page.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: colors.secondary)),
            )
          else
            _buttons(colors, 'Add ${user.name.split(' ').first} on Ping'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 26, 16, 40),
            child: ProfilePictures(service: widget.service, userId: user.id),
          ),
        ],
      ),
    );
  }

  Widget _buttons(AppColors colors, String label) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BigButton(label, onTap: () => widget.onEnter!(true)),
                const SizedBox(height: 10),
                BigButton('I have an account',
                    quiet: true, onTap: () => widget.onEnter!(false)),
              ],
            ),
          ),
        ),
      );

  /// Still loading, failed, or not public. It doesn't say whether somebody
  /// with that name is on Ping.
  Widget _without(AppColors colors) => Scaffold(
        body: SafeArea(
          child: Center(
            child: _loading
                ? const CupertinoActivityIndicator(radius: 14)
                : SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      children: [
                        Image.asset('assets/logo.png',
                            width: 84, height: 84, excludeFromSemantics: true),
                        const SizedBox(height: 18),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Text(
                              _failed
                                  ? 'This page could not load'
                                  : '@${widget.username} has no public page',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 23,
                                  fontWeight: FontWeight.w700,
                                  color: colors.text)),
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Text(
                              _failed
                                  ? 'Check your connection and try again.'
                                  : 'Sign in to look for them on Ping.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 16, color: colors.secondary)),
                        ),
                        const SizedBox(height: 26),
                        if (_failed) ...[
                          TextButton(
                              onPressed: _load, child: const Text('Try again')),
                          const SizedBox(height: 10),
                        ],
                        if (widget.onEnter != null)
                          _buttons(colors, 'Create an account')
                        else
                          TextButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('Back')),
                      ],
                    ),
                  ),
          ),
        ),
      );
}
