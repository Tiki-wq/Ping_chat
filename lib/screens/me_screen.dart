import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../appearance.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../services/install.dart';
import '../services/install_way.dart';
import '../services/push.dart';
import '../services/push_state.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/add_to_home.dart';
import '../widgets/avatar.dart';
import '../widgets/emoji_text.dart';
import '../widgets/safety.dart';
import 'edit_profile_screen.dart';
import 'privacy_screen.dart';

/// The Me tab: your profile and settings.
class MeScreen extends StatefulWidget {
  const MeScreen(
      {super.key,
      required this.service,
      required this.me,
      required this.onHidden});

  final ChatService service;
  final AppUser me;
  final VoidCallback onHidden;

  @override
  State<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends State<MeScreen> {
  /// Reads the service, so an edited profile shows straight away.
  AppUser get _me => widget.service.me ?? widget.me;

  Future<void> _edit() async {
    await Navigator.of(context).push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => EditProfileScreen(service: widget.service),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _signOut() async {
    final sure = await confirm(context,
        title: 'Sign out?',
        text: 'You will need your email and password to come back.',
        action: 'Sign out');
    if (sure) await widget.service.signOut();
  }

  Future<void> _chooseAppearance() async {
    const options = {
      ThemeMode.dark: 'On',
      ThemeMode.light: 'Off',
      ThemeMode.system: 'Same as my phone',
    };
    final now = Appearance.instance.value;
    final mode = await showCupertinoModalPopup<ThemeMode>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: const Text('Dark mode'),
        actions: [
          for (final option in options.entries)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(sheet, option.key),
              child: Semantics(
                selected: option.key == now,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(option.value),
                    if (option.key == now) ...[
                      const SizedBox(width: 8),
                      const Icon(CupertinoIcons.checkmark, size: 19),
                    ],
                  ],
                ),
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (mode != null) await Appearance.instance.choose(mode);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final mode = switch (Appearance.instance.value) {
      ThemeMode.dark => 'On',
      ThemeMode.light => 'Off',
      ThemeMode.system => 'Same as my phone',
    };
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text('Me',
                  style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                      color: colors.text)),
            ),
            const SizedBox(height: 14),
            Center(child: Avatar(name: _me.name, size: 104, userId: _me.id)),
            const SizedBox(height: 12),
            Text(_me.name,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    color: colors.text)),
            const SizedBox(height: 2),
            Text('@${_me.username}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: colors.secondary)),
            if (_me.bio.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: EmojiText(_me.bio,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16, height: 1.35, color: colors.text)),
              ),
            const SizedBox(height: 22),
            _group(colors, [
              _row(colors, CupertinoIcons.pencil, 'Edit profile', _edit),
              _row(
                  colors,
                  CupertinoIcons.lock,
                  'Privacy and account',
                  () => Navigator.of(context).push(CupertinoPageRoute<void>(
                      builder: (_) => PrivacyScreen(service: widget.service)))),
              _row(colors, CupertinoIcons.eye_slash, 'Hidden chats',
                  widget.onHidden),
            ]),
            _group(colors, [
              _row(colors, CupertinoIcons.moon, 'Dark mode', _chooseAppearance,
                  value: mode),
              _sounds(colors),
              ListenableBuilder(
                listenable: Push.instance,
                builder: (context, _) =>
                    Push.instance.state == PushState.unavailable
                        ? const SizedBox.shrink()
                        : _row(colors, CupertinoIcons.bell, 'Notifications',
                            () => changeNotifications(context),
                            value: switch (Push.instance.state) {
                              PushState.on => 'On',
                              PushState.denied => 'Blocked',
                              _ => 'Off',
                            }),
              ),
              ListenableBuilder(
                listenable: Install.instance,
                builder: (context, _) => Install.instance.way == InstallWay.none
                    ? const SizedBox.shrink()
                    : _row(colors, CupertinoIcons.plus_app,
                        'Add to Home Screen', () => addToHomeScreen(context)),
              ),
            ]),
            _group(colors, [
              _row(colors, CupertinoIcons.square_arrow_right, 'Sign out',
                  _signOut,
                  color: AppColors.danger),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _group(AppColors colors, List<Widget> rows) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Material(
          color: colors.field,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(children: rows),
        ),
      );

  Widget _row(AppColors colors, IconData icon, String text, VoidCallback onTap,
          {String? value, Color? color}) =>
      InkWell(
        onTap: onTap,
        child: _line(
          colors,
          icon,
          text,
          color: color,
          end: [
            if (value != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(value,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 16, color: colors.secondary)),
              ),
            if (color == null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(CupertinoIcons.chevron_right,
                    size: 16, color: colors.secondary),
              ),
          ],
        ),
      );

  Widget _sounds(AppColors colors) => MergeSemantics(
        child: _line(colors, CupertinoIcons.speaker_2, 'Sounds', end: [
          CupertinoSwitch(
            value: Sounds.instance.isOn,
            activeTrackColor: AppColors.accent,
            onChanged: (on) async {
              await Sounds.instance.setOn(on);
              if (mounted) setState(() {});
            },
          ),
        ]),
      );

  Widget _line(AppColors colors, IconData icon, String text,
          {required List<Widget> end, Color? color}) =>
      Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.fromLTRB(16, 6, 14, 6),
        child: Row(
          children: [
            Icon(icon, size: 23, color: color ?? AppColors.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Text(text,
                  style: TextStyle(fontSize: 17, color: color ?? colors.text)),
            ),
            ...end,
          ],
        ),
      );
}
