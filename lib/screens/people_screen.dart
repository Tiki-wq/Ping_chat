import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/person_tile.dart';
import '../widgets/safety.dart';
import 'profile_screen.dart';

enum PeopleList {
  friends('Friends'),
  followers('Followers'),
  following('Following');

  const PeopleList(this.label);

  final String label;
}

void openPeople(BuildContext context, ChatService service, AppUser user,
        PeopleList list) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (_) =>
            PeopleScreen(service: service, user: user, list: list)));

/// Friends, followers and the people somebody follows. Only you can see your
/// friends here.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen(
      {super.key,
      required this.service,
      required this.user,
      required this.list});

  final ChatService service;
  final AppUser user;
  final PeopleList list;

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  late PeopleList _list = widget.list;

  /// Lists of somebody else. Yours are always up to date already.
  final Map<PeopleList, Future<List<String>>> _loaded = {};

  ChatService get _service => widget.service;
  bool get _isMe => widget.user.id == _service.me?.id;

  Future<List<String>> _load(PeopleList list) => _loaded[list] ??= _service
      .followList(widget.user.id, followers: list == PeopleList.followers);

  List<String> _mine() => switch (_list) {
        PeopleList.friends => _service.friends.value.ids.toList(),
        PeopleList.followers => _service.follows.value.followers.keys.toList(),
        PeopleList.following => _service.follows.value.following.toList(),
      };

  Future<void> _try(Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await work();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Future<void> _menu(AppUser user) async {
    final choice = await showPingMenu<String>(
      context,
      title: user.name,
      items: [
        const MenuItem(
            'profile', 'View profile', CupertinoIcons.person_crop_circle),
        const MenuItem('message', 'Message', CupertinoIcons.chat_bubble),
        if (_list == PeopleList.friends)
          const MenuItem(
              'remove', 'Remove friend', CupertinoIcons.person_badge_minus,
              danger: true),
        if (_list == PeopleList.followers)
          const MenuItem(
              'unfollow', 'Remove follower', CupertinoIcons.person_badge_minus,
              danger: true),
        const MenuItem('block', 'Block', CupertinoIcons.hand_raised,
            danger: true),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'profile':
        openProfile(context, _service, user);
      case 'message':
        await openChatWith(context, _service, user);
      case 'remove':
        await _try(() => _service.removeFriend(user.id));
      case 'unfollow':
        await _try(() => _service.removeFollower(user.id));
      case 'block':
        await askToBlock(context, _service, user);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(_isMe ? 'My people' : widget.user.name,
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                for (final list in PeopleList.values)
                  if (_isMe || list != PeopleList.friends)
                    Expanded(child: _tab(colors, list)),
              ],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                _service.friends,
                _service.follows,
                _service.blocked,
                People.instance,
              ]),
              builder: (context, _) => _isMe
                  ? _people(colors, _mine())
                  : FutureBuilder<List<String>>(
                      key: ValueKey(_list),
                      future: _load(_list),
                      builder: (context, found) {
                        if (found.hasError) {
                          return _note(colors, 'Could not load this list.',
                              retry: true);
                        }
                        if (!found.hasData) {
                          return const Center(
                              child: CupertinoActivityIndicator());
                        }
                        return _people(colors, found.data!);
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tab(AppColors colors, PeopleList list) {
    final selected = list == _list;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Pressable(
        selected: selected,
        onTap: () => setState(() => _list = list),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.accent : colors.field,
            borderRadius: BorderRadius.circular(19),
          ),
          child: Text(list.label,
              maxLines: 1,
              style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : colors.text)),
        ),
      ),
    );
  }

  Widget _people(AppColors colors, List<String> all) {
    final ids = [
      for (final id in all)
        if (!_service.blocked.value.containsKey(id)) id,
    ];
    if (ids.isEmpty) {
      return _note(
          colors,
          switch (_list) {
            PeopleList.friends =>
              'No friends yet. Add people in the Friends tab.',
            PeopleList.followers => 'No followers yet.',
            PeopleList.following => 'Not following anyone yet.',
          });
    }
    String name(String id) => People.instance.find(id)?.name ?? '';
    // Photos are big, so names are only looked up first for shorter lists.
    if (_list == PeopleList.friends && ids.length <= 100) {
      ids.sort(
          (a, b) => name(a).toLowerCase().compareTo(name(b).toLowerCase()));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: ids.length,
      itemBuilder: (_, i) => _tile(colors, ids[i]),
    );
  }

  Widget _tile(AppColors colors, String id) {
    final user =
        People.instance.find(id) ?? AppUser(id: id, name: '…', username: '');
    final isMyself = id == _service.me?.id;
    return PersonTile(
      key: ValueKey(id),
      id: id,
      name: isMyself ? 'You' : user.name,
      detail: '@${user.username}',
      onTap: isMyself ? null : () => openProfile(context, _service, user),
      trailing: [
        if (_isMe && _list == PeopleList.friends)
          IconButton(
            tooltip: 'Message ${user.name}',
            onPressed: () => openChatWith(context, _service, user),
            icon: Icon(CupertinoIcons.chat_bubble_fill,
                color: colors.tint, size: 22),
          )
        else if (!isMyself)
          Padding(
            padding: EdgeInsets.only(right: _isMe ? 0 : 8),
            child: FollowButton(service: _service, user: user),
          ),
        if (_isMe)
          IconButton(
            tooltip: 'More',
            onPressed: () => _menu(user),
            icon: Icon(CupertinoIcons.ellipsis,
                color: colors.secondary, size: 21),
          ),
      ],
    );
  }

  Widget _note(AppColors colors, String text, {bool retry = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: colors.secondary)),
              if (retry) ...[
                const SizedBox(height: 16),
                PillButton('Try again',
                    onTap: () => setState(() => _loaded.remove(_list))),
              ],
            ],
          ),
        ),
      );
}
