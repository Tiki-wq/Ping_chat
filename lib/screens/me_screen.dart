import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../alerts.dart';
import '../appearance.dart';
import '../models.dart';
import '../ongoing_call.dart';
import '../services/chat_service.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/menu.dart';
import '../widgets/person_tile.dart';
import '../widgets/settings_list.dart';
import 'appearance_screen.dart';
import 'edit_profile_screen.dart';
import 'privacy_screen.dart';
import 'profile_screen.dart';

/// Your own profile, with all the settings below it.
class MeScreen extends StatefulWidget {
  const MeScreen({
    super.key,
    required this.service,
    required this.chats,
    required this.onFriends,
  });

  final ChatService service;
  final ValueNotifier<List<Conversation>> chats;
  final VoidCallback onFriends;

  @override
  State<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends State<MeScreen> {
  /// Kept through signing out, while this screen is on its way off.
  late AppUser _lastMe = widget.service.me!;
  AppUser get _me => _lastMe = widget.service.me ?? _lastMe;

  Future<void> _push(Widget screen, {bool full = false}) async {
    await Navigator.of(context).push(CupertinoPageRoute<void>(
        fullscreenDialog: full, builder: (_) => screen));
    if (mounted) setState(() {});
  }

  Future<void> _setAlerts(bool value) async {
    final messenger = ScaffoldMessenger.of(context);
    final worked = await Alerts.instance.setOn(value);
    if (mounted) setState(() {});
    if (!worked) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Your browser blocks notifications from Ping. Allow '
              'them in the site settings next to the address.')));
    }
  }

  Future<void> _signOut() async {
    final sure = await confirm(context,
        title: 'Sign out?',
        text: 'Your chats stay safe. Sign in again to see them.',
        action: 'Sign out');
    if (!sure) return;
    OngoingCall.instance.end();
    await widget.service.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          ProfileTop(
            user: _me,
            onPhoto: () =>
                _push(EditProfileScreen(service: widget.service), full: true),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              PillButton('Edit profile',
                  icon: CupertinoIcons.pencil,
                  onTap: () => _push(EditProfileScreen(service: widget.service),
                      full: true)),
              PillButton('Share',
                  quiet: true,
                  icon: CupertinoIcons.link,
                  onTap: () => copyProfileLink(context, _me.username)),
            ],
          ),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable:
                Listenable.merge([widget.service.friends, widget.chats]),
            builder: (context, _) {
              final chats = widget.chats.value;
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _count(colors, widget.service.friends.value.ids.length,
                      'Friends', widget.onFriends),
                  _count(colors, chats.where((c) => !c.isGroup).length, 'Chats',
                      null),
                  _count(colors, chats.where((c) => c.isGroup).length, 'Groups',
                      null),
                ],
              );
            },
          ),
          SettingsGroup(
              title: 'Look and sound',
              rows: [
                SettingsRow(
                  icon: CupertinoIcons.paintbrush_fill,
                  color: const Color(0xFF7A4DF3),
                  label: 'Appearance',
                  value: Appearance.instance.look == Look.system
                      ? 'Automatic'
                      : Appearance.instance.look.label,
                  onTap: () => _push(const AppearanceScreen()),
                ),
                SettingsRow(
                  icon: CupertinoIcons.speaker_2_fill,
                  color: const Color(0xFFD6296B),
                  label: 'Sounds',
                  isOn: Sounds.instance.isOn,
                  onChanged: (value) {
                    Sounds.instance.setOn(value);
                    setState(() {});
                  },
                ),
                if (Alerts.instance.isAvailable)
                  SettingsRow(
                    icon: CupertinoIcons.bell_fill,
                    color: const Color(0xFFD4303A),
                    label: 'Notifications',
                    isOn: Alerts.instance.isOn,
                    onChanged: _setAlerts,
                  ),
              ],
              note: Alerts.instance.isAvailable
                  ? 'Notifications come in while Ping is open in another tab or '
                      'window.'
                  : null),
          SettingsGroup(title: 'Account', rows: [
            SettingsRow(
              icon: CupertinoIcons.lock_fill,
              color: const Color(0xFF1B8549),
              label: 'Privacy and account',
              onTap: () => _push(PrivacyScreen(service: widget.service)),
            ),
            SettingsRow(
              icon: CupertinoIcons.square_arrow_right,
              color: AppColors.danger,
              label: 'Sign out',
              danger: true,
              onTap: _signOut,
            ),
          ]),
        ],
      ),
    );
  }

  Widget _count(
          AppColors colors, int count, String label, VoidCallback? onTap) =>
      Flexible(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              child: Column(
                children: [
                  Text('$count',
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: colors.text)),
                  Text(label,
                      style: TextStyle(fontSize: 14, color: colors.secondary)),
                ],
              ),
            ),
          ),
        ),
      );
}
