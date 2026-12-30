import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../nicknames.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/avatar.dart';
import '../widgets/banner.dart';
import '../widgets/emoji_text.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/person_tile.dart';
import '../widgets/profile_pictures.dart';
import '../widgets/note_bubble.dart';
import '../widgets/safety.dart';
import 'chat_screen.dart';
import 'people_screen.dart';

/// Where Ping lives on the web.
const _home = 'https://ping-chat.masea.com.ng/';

/// The page of one person, such as ping-chat.masea.com.ng/@amina.
String profileLink(String username) => '$_home@$username';

/// Whose profile a link opens, or null. Older links end in ?add=amina.
String? usernameInLink(Uri link) {
  final last = link.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
  final name = last != null && last.startsWith('@')
      ? last.substring(1)
      : link.queryParameters['add'];
  return name == null || name.isEmpty ? null : name.toLowerCase();
}

Future<void> copyProfileLink(BuildContext context, String username) async {
  final messenger = ScaffoldMessenger.of(context);
  await Clipboard.setData(ClipboardData(text: profileLink(username)));
  messenger
    ..clearSnackBars()
    ..showSnackBar(const SnackBar(content: Text('Link copied.')));
}

/// Lets you give somebody a name that only you see. Empty goes back to theirs.
Future<void> editNickname(BuildContext context, ChatService service,
    String userId, String realName) async {
  final messenger = ScaffoldMessenger.of(context);
  final text = await askForText(context,
      title: 'Edit name',
      value: Nicknames.instance.value[userId] ?? realName,
      maxLength: 40,
      message: 'Only you see this name. Leave it empty to use theirs.');
  if (text == null) return;
  final name = text.trim();
  try {
    await service.setNickname(userId, name == realName ? '' : name);
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('That did not go through. Please try again.')));
  }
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
  (int, int)? _counts;

  ChatService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    People.instance.refresh(widget.user.id);
    _loadMutuals();
    _loadCounts();
    _service.follows.addListener(_loadCounts);
  }

  @override
  void dispose() {
    _service.follows.removeListener(_loadCounts);
    super.dispose();
  }

  Future<void> _loadCounts() async {
    try {
      final found = await _service.followCounts(widget.user.id);
      if (mounted) setState(() => _counts = found);
    } catch (_) {
      // Left out until the new rules are published.
    }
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
      title: Nicknames.instance.value[user.id] ?? user.name,
      items: [
        const MenuItem('name', 'Edit name', CupertinoIcons.pencil),
        const MenuItem('link', 'Copy profile link', CupertinoIcons.link),
        MenuItem('block', isBlocked ? 'Unblock' : 'Block',
            CupertinoIcons.hand_raised,
            danger: !isBlocked),
        const MenuItem('report', 'Report', CupertinoIcons.flag, danger: true),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'name':
        await editNickname(context, _service, user.id, user.name);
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
        listenable: Listenable.merge([
          People.instance,
          _service.blocked,
          _service.friends,
          Nicknames.instance,
        ]),
        builder: (context, _) {
          final user = People.instance.find(widget.user.id) ?? widget.user;
          final isBlocked = _service.blocked.value.containsKey(user.id);
          return ListView(
            padding: EdgeInsets.zero,
            children: [
              ProfileTop(
                user: user,
                onPhoto: user.photo == null
                    ? null
                    : () => showPhoto(context, user.photo!),
                photoLabel: 'See ${user.name}’s photo',
                leading: BannerButton(CupertinoIcons.back, 'Back',
                    () => Navigator.of(context).pop()),
                trailing: BannerButton(
                    CupertinoIcons.ellipsis, 'More', () => _menu(user)),
              ),
              if (_counts case (final followers, final following)) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ProfileCount(followers, 'Followers',
                        onTap: () => openPeople(
                            context, _service, user, PeopleList.followers)),
                    ProfileCount(following, 'Following',
                        onTap: () => openPeople(
                            context, _service, user, PeopleList.following)),
                  ],
                ),
              ],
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
                      FollowButton(service: _service, user: user, quiet: true),
                      PillButton('Message',
                          icon: CupertinoIcons.chat_bubble_fill,
                          quiet: true,
                          onTap: () => openChatWith(context, _service, user)),
                    ],
                  ),
                ),
              if (!isBlocked) _pictures(colors, user),
              const SizedBox(height: 40),
            ],
          );
        },
      ),
    );
  }

  Widget _pictures(AppColors colors, AppUser user) {
    final canSee =
        user.isPublic || _service.friends.value.ids.contains(user.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: canSee
          ? ProfilePictures(service: _service, userId: user.id)
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.lock_fill,
                    size: 14, color: colors.secondary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('Only friends see the pictures here.',
                      style: TextStyle(fontSize: 14, color: colors.secondary)),
                ),
              ],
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

/// "1 mutual friend", "2+ mutual friends", "5+", "10+", "15+" and so on.
String mutualCount(int count) => count == 1
    ? '1 mutual friend'
    : '${count < 5 ? 2 : count - count % 5}+ mutual friends';

/// "Friends with Amina", "Friends with Amina and Yusuf" or "Friends with
/// Amina and 3 others".
String mutualLabel(List<String> names, int count) {
  if (names.isEmpty) {
    return mutualCount(count);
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
    this.photoLabel,
    this.canChange = false,
  });

  final AppUser user;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onPhoto;
  final String? photoLabel;

  /// Shows a small camera on the photo.
  final bool canChange;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final given = Nicknames.instance.value[user.id];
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
                  label: photoLabel ?? '${user.name}’s photo',
                  onTap: onPhoto,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: colors.background),
                    child: Stack(
                      children: [
                        Avatar(name: user.name, size: 104, userId: user.id),
                        if (canChange)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.accent,
                                border: Border.all(
                                    color: colors.background, width: 3),
                              ),
                              child: const Icon(CupertinoIcons.camera_fill,
                                  color: Colors.white, size: 15),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: EmojiText(given ?? user.name,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: colors.text)),
        ),
        if (user.username.isNotEmpty)
          Text(
              given == null
                  ? '@${user.username}'
                  : '${user.name}  @${user.username}',
              style: TextStyle(fontSize: 16, color: colors.secondary)),
        if (user.noteNow.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: NoteBubble(user.noteNow, maxWidth: 280),
          ),
        if (user.birthday.length == 5)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: EmojiText(
                '🎂 ${dayMonth(int.parse(user.birthday.substring(0, 2)), int.parse(user.birthday.substring(3)))}',
                style: TextStyle(fontSize: 15, color: colors.secondary)),
          ),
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

/// A number with a word below it, such as your followers.
class ProfileCount extends StatelessWidget {
  const ProfileCount(this.count, this.label, {super.key, this.onTap});

  final int count;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Flexible(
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
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label,
                      style: TextStyle(fontSize: 14, color: colors.secondary)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A photo on the whole screen, to look at closely.
Future<void> showPhoto(BuildContext context, Uint8List bytes) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
        ),
        body: SizedBox.expand(
          child: InteractiveViewer(maxScale: 5, child: Image.memory(bytes)),
        ),
      ),
    ));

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
