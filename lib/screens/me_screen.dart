import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../alerts.dart';
import '../appearance.dart';
import '../chat_locks.dart';
import '../data_saver.dart';
import '../models.dart';
import 'saved_screen.dart';
import '../ongoing_call.dart';
import '../services/chat_service.dart';
import '../services/install.dart';
import '../services/install_way.dart';
import '../services/push.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/add_to_home.dart';
import '../widgets/menu.dart';
import '../widgets/person_tile.dart';
import '../widgets/photo_picker.dart';
import '../widgets/pin_pad.dart';
import '../widgets/profile_pictures.dart';
import '../widgets/settings_list.dart';
import 'appearance_screen.dart';
import 'edit_profile_screen.dart';
import 'admin_screen.dart';
import 'hidden_chats_screen.dart';
import 'invite_screen.dart';
import 'people_screen.dart';
import 'privacy_screen.dart';
import 'profile_screen.dart';
import 'public_profile_screen.dart';

/// Your own profile, with all the settings below it.
class MeScreen extends StatefulWidget {
  const MeScreen({
    super.key,
    required this.service,
  });

  final ChatService service;

  @override
  State<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends State<MeScreen> {
  /// Kept through signing out, while this screen is on its way off.
  late AppUser _lastMe = widget.service.me!;
  AppUser get _me => _lastMe = widget.service.me ?? _lastMe;

  /// Null for everyone but the maker of Ping.
  int? _feedback;

  @override
  void initState() {
    super.initState();
    _countFeedback();
  }

  Future<void> _countFeedback() async {
    try {
      final open = await widget.service.openFeedback();
      if (mounted) setState(() => _feedback = open);
    } catch (_) {
      // Then the row is not there.
    }
  }

  Future<void> _openFeedback() async {
    await _push(AdminScreen(service: widget.service));
    await _countFeedback();
  }

  Future<void> _push(Widget screen, {bool full = false}) async {
    await Navigator.of(context).push(CupertinoPageRoute<void>(
        fullscreenDialog: full, builder: (_) => screen));
    if (mounted) setState(() {});
  }

  Future<void> _changePhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await pickSmallPhoto(context, hasPhoto: _me.photo != null);
    if (picked == null) return;
    try {
      await widget.service.updateProfile(
          name: _me.name,
          bio: _me.bio,
          photo: picked.bytes,
          banner: _me.banner);
      messenger.showSnackBar(SnackBar(
          content: Text(picked.bytes == null
              ? 'Photo removed.'
              : 'Your new profile picture is saved.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
          content: Text(e is ChatException
              ? e.message
              : 'Could not save your photo. Please try again.')));
    }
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

  Future<void> _openHidden() async {
    ChatLocks.instance.start(widget.service);
    if (!await askForPin(context, widget.service) || !mounted) return;
    ChatLocks.instance.openHidden();
    await _push(HiddenChatsScreen(service: widget.service));
    ChatLocks.instance.lock();
  }

  bool _changingPublic = false;

  Future<void> _setPublic(bool value) async {
    if (_changingPublic) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _changingPublic = true);
    try {
      await widget.service.setPublic(value);
    } catch (e) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
            content: Text(e is ChatException
                ? e.message
                : 'That did not go through. Please try again.')));
    }
    if (mounted) setState(() => _changingPublic = false);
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
    return Scaffold(
      body: ListView(
        padding:
            EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 76),
        children: [
          ProfileTop(
            user: _me,
            onPhoto: _changePhoto,
            photoLabel: _me.photo == null
                ? 'Add a profile picture'
                : 'Change your profile picture',
            canChange: true,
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
            listenable: Listenable.merge(
                [widget.service.friends, widget.service.follows]),
            builder: (context, _) {
              final follows = widget.service.follows.value;
              void open(PeopleList list) =>
                  openPeople(context, widget.service, _me, list);
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ProfileCount(
                      widget.service.friends.value.ids.length, 'Friends',
                      onTap: () => open(PeopleList.friends)),
                  ProfileCount(follows.followers.length, 'Followers',
                      onTap: () => open(PeopleList.followers)),
                  ProfileCount(follows.following.length, 'Following',
                      onTap: () => open(PeopleList.following)),
                ],
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: ProfilePictures(
                service: widget.service, userId: _me.id, canEdit: true),
          ),
          SettingsGroup(
            title: 'Public profile',
            note: _me.isPublic
                ? 'Anyone with your link can see your name, photo, bio and '
                    'pictures, even without Ping. Your birthday, note and '
                    'friends are not on that page.'
                : 'Off: only people signed in to Ping see your profile, and '
                    'only friends see your pictures.',
            rows: [
              SettingsRow(
                icon: CupertinoIcons.globe,
                color: const Color(0xFF2F6BFF),
                label: 'Public profile',
                isOn: _me.isPublic,
                onChanged: _setPublic,
              ),
              if (_me.isPublic)
                SettingsRow(
                  icon: CupertinoIcons.eye_fill,
                  color: const Color(0xFF7A4DF3),
                  label: 'See my public page',
                  onTap: () => _push(PublicProfileScreen(
                      service: widget.service, username: _me.username)),
                ),
            ],
          ),
          ListenableBuilder(
            listenable: Listenable.merge([Push.instance, Install.instance]),
            builder: (context, _) => SettingsGroup(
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
                if (Push.instance.state != PushState.unavailable)
                  SettingsRow(
                    icon: CupertinoIcons.bell_fill,
                    color: const Color(0xFFD4303A),
                    label: 'Notifications',
                    isOn: Push.instance.state == PushState.on,
                    onChanged: (_) => changeNotifications(context),
                  )
                else if (Alerts.instance.isAvailable)
                  SettingsRow(
                    icon: CupertinoIcons.bell_fill,
                    color: const Color(0xFFD4303A),
                    label: 'Notifications',
                    isOn: Alerts.instance.isOn,
                    onChanged: _setAlerts,
                  ),
                if (Install.instance.way != InstallWay.none)
                  SettingsRow(
                    icon: CupertinoIcons.plus_app_fill,
                    color: const Color(0xFF2F6BFF),
                    label: 'Add to Home Screen',
                    onTap: () => addToHomeScreen(context),
                  ),
              ],
              note: Push.instance.state == PushState.unavailable &&
                      Alerts.instance.isAvailable
                  ? 'Notifications come in while Ping is open in another tab or '
                      'window.'
                  : null,
            ),
          ),
          SettingsGroup(
            title: 'Chats and data',
            note: 'Data saver sends smaller photos, waits for a tap before it '
                'loads GIFs, and uses less for video calls.',
            rows: [
              SettingsRow(
                icon: CupertinoIcons.bookmark_fill,
                color: const Color(0xFFC2500F),
                label: 'Saved messages',
                onTap: () => _push(SavedScreen(service: widget.service)),
              ),
              SettingsRow(
                icon: CupertinoIcons.antenna_radiowaves_left_right,
                color: const Color(0xFF0B7F8C),
                label: 'Data saver',
                isOn: DataSaver.instance.isOn,
                onChanged: (value) {
                  DataSaver.instance.setOn(value);
                  setState(() {});
                },
              ),
            ],
          ),
          SettingsGroup(
            title: 'Friends',
            rows: [
              SettingsRow(
                icon: CupertinoIcons.gift_fill,
                color: const Color(0xFF2F6BFF),
                label: 'Invite friends',
                onTap: () => openInvite(context, widget.service),
              ),
            ],
          ),
          SettingsGroup(title: 'Account', rows: [
            SettingsRow(
              icon: CupertinoIcons.lock_fill,
              color: const Color(0xFF1B8549),
              label: 'Privacy and account',
              onTap: () => _push(PrivacyScreen(service: widget.service)),
            ),
            SettingsRow(
              icon: CupertinoIcons.eye_slash_fill,
              color: const Color(0xFF5A6072),
              label: 'Hidden chats',
              onTap: _openHidden,
            ),
            if (_feedback != null)
              SettingsRow(
                icon: CupertinoIcons.shield_fill,
                color: const Color(0xFF2F6BFF),
                label: 'Admin',
                value: _feedback == 0 ? null : '$_feedback',
                onTap: _openFeedback,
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
}
