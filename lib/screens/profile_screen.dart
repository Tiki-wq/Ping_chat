import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/banner.dart';
import '../widgets/emoji_text.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/person_tile.dart';
import '../widgets/safety.dart';
import 'chat_screen.dart';

/// Where Ping lives on the web. A link with ?add=username opens a profile.
const _home = 'https://ping-e0ae9.web.app/';

String profileLink(String username) => '$_home?add=$username';

Future<void> copyProfileLink(BuildContext context, String username) async {
  final messenger = ScaffoldMessenger.of(context);
  await Clipboard.setData(ClipboardData(text: profileLink(username)));
  messenger
    ..clearSnackBars()
    ..showSnackBar(const SnackBar(content: Text('Link copied.')));
}

/// Opens the chat with one person, and makes it first if there is none.
Future<void> openChatWith(
    BuildContext context, ChatService service, AppUser user) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final id = await service.openConversation([user]);
    await navigator.push(CupertinoPageRoute<void>(
        builder: (_) => ChatScreen(service: service, conversationId: id)));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Could not open the chat. Please try again.')));
  }
}

void openProfile(BuildContext context, ChatService service, AppUser user) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (_) => ProfileScreen(service: service, user: user)));

/// Somebody else's profile.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.service, required this.user});

  final ChatService service;
  final AppUser user;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  List<String> _mutuals = [];

  ChatService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    People.instance.refresh(widget.user.id);
    _loadMutuals();
  }

  Future<void> _loadMutuals() async {
    try {
      final found = await _service.mutualsWith(widget.user.id);
      if (mounted) setState(() => _mutuals = found);
    } catch (_) {
      // An extra, so the profile works without it.
    }
  }

  Future<void> _menu(AppUser user) async {
    final isBlocked = _service.blocked.value.containsKey(user.id);
    final choice = await showPingMenu<String>(
      context,
      title: user.name,
      items: [
        const MenuItem('link', 'Copy profile link', CupertinoIcons.link),
        MenuItem('block', isBlocked ? 'Unblock' : 'Block',
            CupertinoIcons.hand_raised,
            danger: !isBlocked),
        const MenuItem('report', 'Report', CupertinoIcons.flag, danger: true),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'link':
        await copyProfileLink(context, user.username);
      case 'block':
        isBlocked
            ? await _unblock(user.id)
            : await askToBlock(context, _service, user);
      case 'report':
        await askToReport(context, _service, user: user, conversationId: '');
    }
  }

  Future<void> _unblock(String id) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _service.unblock(id);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([People.instance, _service.blocked]),
        builder: (context, _) {
          final user = People.instance.find(widget.user.id) ?? widget.user;
          final isBlocked = _service.blocked.value.containsKey(user.id);
          return ListView(
            padding: EdgeInsets.zero,
            children: [
              ProfileTop(
                user: user,
                leading: BannerButton(CupertinoIcons.back, 'Back',
                    () => Navigator.of(context).pop()),
                trailing: BannerButton(
                    CupertinoIcons.ellipsis, 'More', () => _menu(user)),
              ),
              if (_mutuals.isNotEmpty) _friendsInCommon(colors),
              const SizedBox(height: 20),
              if (isBlocked)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: BigButton('Unblock',
                      quiet: true, onTap: () => _unblock(user.id)),
                )
              else if (user.id != _service.me?.id)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FriendButton(service: _service, user: user),
                      PillButton('Message',
                          icon: CupertinoIcons.chat_bubble_fill,
                          quiet: true,
                          onTap: () => openChatWith(context, _service, user)),
                    ],
                  ),
                ),
              const SizedBox(height: 40),
            ],
          );
        },
      ),
    );
  }

  Widget _friendsInCommon(AppColors colors) {
    final names = [
      for (final id in _mutuals)
        People.instance.find(id)?.name.split(' ').first,
    ].nonNulls.toList();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final id in _mutuals.take(5))
                Align(
                  widthFactor: 0.72,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: colors.background),
                    child: Avatar(
                        name: People.instance.find(id)?.name ?? '?',
                        size: 34,
                        userId: id),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          EmojiText(mutualLabel(names, _mutuals.length),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.secondary)),
        ],
      ),
    );
  }
}

/// "Friends with Amina", "Friends with Amina and Yusuf" or "Friends with
/// Amina and 3 others".
String mutualLabel(List<String> names, int count) {
  if (names.isEmpty) {
    return count == 1 ? '1 friend in common' : '$count friends in common';
  }
  if (count == 1) return 'Friends with ${names.first}';
  if (count == 2 && names.length >= 2) {
    return 'Friends with ${names[0]} and ${names[1]}';
  }
  return 'Friends with ${names.first} and ${count - 1} '
      'other${count == 2 ? '' : 's'}';
}

/// The banner, photo, name and bio at the top of a profile.
class ProfileTop extends StatelessWidget {
  const ProfileTop({
    super.key,
    required this.user,
    this.leading,
    this.trailing,
    this.onPhoto,
  });

  final AppUser user;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onPhoto;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return Column(
      children: [
        SizedBox(
          height: top + 186,
          child: Stack(
            children: [
              Positioned.fill(bottom: 56, child: ProfileBanner(user.banner)),
              if (leading != null)
                Positioned(left: 12, top: top + 10, child: leading!),
              if (trailing != null)
                Positioned(right: 12, top: top + 10, child: trailing!),
              Align(
                alignment: Alignment.bottomCenter,
                child: Pressable(
                  label:
                      onPhoto == null ? '${user.name}’s photo' : 'Edit profile',
                  onTap: onPhoto,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: colors.background),
                    child: Avatar(name: user.name, size: 104, userId: user.id),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: EmojiText(user.name,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: colors.text)),
        ),
        if (user.username.isNotEmpty)
          Text('@${user.username}',
              style: TextStyle(fontSize: 16, color: colors.secondary)),
        if (user.bio.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 10, 32, 0),
            child: EmojiText(user.bio,
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: 16, height: 1.35, color: colors.text)),
          ),
      ],
    );
  }
}

/// A round, see-through button on top of a banner.
class BannerButton extends StatelessWidget {
  const BannerButton(this.icon, this.label, this.onTap, {super.key});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: Pressable(
          label: label,
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
                shape: BoxShape.circle, color: Color(0x59000000)),
            child: Icon(icon, color: Colors.white, size: 21),
          ),
        ),
      );
}
