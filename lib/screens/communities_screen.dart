import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../services/community_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/avatar.dart';
import '../widgets/card_list.dart';
import '../widgets/emoji_text.dart';
import '../widgets/games/talk_views.dart' show SayBox;
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/person_tile.dart';
import '../widgets/safety.dart';
import 'profile_screen.dart';

const _icons = {
  CommunityKind.state: CupertinoIcons.location_solid,
  CommunityKind.school: CupertinoIcons.book_fill,
  CommunityKind.other: CupertinoIcons.person_3_fill,
};

AppBar _bar(BuildContext context, String title, {List<Widget>? actions}) {
  final colors = AppColors.of(context);
  return AppBar(
    backgroundColor: colors.background,
    surfaceTintColor: Colors.transparent,
    centerTitle: true,
    leading: IconButton(
      tooltip: 'Back',
      icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
      onPressed: () => Navigator.of(context).pop(),
    ),
    title: EmojiText(title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
    actions: actions,
  );
}

/// Finds and joins communities for states, schools and everything else.
class CommunitiesScreen extends StatefulWidget {
  const CommunitiesScreen(
      {super.key, required this.service, this.create = false});

  final ChatService service;

  /// Starts by asking for the name of a new one.
  final bool create;

  @override
  State<CommunitiesScreen> createState() => _CommunitiesScreenState();
}

class _CommunitiesScreenState extends State<CommunitiesScreen> {
  late final Stream<List<Community>> _mine = widget.service.communities.mine();
  CommunityKind _kind = CommunityKind.state;
  String _query = '';
  late Future<List<Community>> _found = _load();

  @override
  void initState() {
    super.initState();
    if (widget.create) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _create();
      });
    }
  }

  Future<List<Community>> _load() => widget.service.communities.find(_kind);

  void _open(Community c) =>
      Navigator.of(context).push(CupertinoPageRoute<void>(
          builder: (_) =>
              CommunityScreen(service: widget.service, community: c)));

  Future<void> _create() async {
    final messenger = ScaffoldMessenger.of(context);
    final kind = _kind == CommunityKind.school ? _kind : CommunityKind.other;
    final name = await askForText(context,
        title:
            kind == CommunityKind.school ? 'Add your school' : 'New community',
        message: 'Everyone on Ping can find it, read it and join. You can '
            'remove posts in it.',
        value: '',
        maxLength: 40,
        action: 'Create');
    final clean = name?.trim() ?? '';
    if (clean.isEmpty) return;
    if (clean.length < 2) {
      messenger.showSnackBar(
          const SnackBar(content: Text('That name is too short.')));
      return;
    }
    try {
      final all = await widget.service.communities.find(kind);
      final same = all
          .where((c) => c.name.toLowerCase() == clean.toLowerCase())
          .firstOrNull;
      final made =
          same ?? await widget.service.communities.create(clean, kind, '');
      if (!mounted) return;
      setState(() => _found = _load());
      _open(made);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Widget _row(AppColors colors, Community c, {bool joined = false}) => InkWell(
        onTap: () => _open(c),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(14)),
                child: Icon(_icons[c.kind], size: 21, color: Colors.white),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText(c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 17, color: colors.text)),
                    if (c.about.isNotEmpty)
                      EmojiText(c.about,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 14, color: colors.secondary)),
                  ],
                ),
              ),
              if (joined)
                Icon(CupertinoIcons.checkmark_circle_fill,
                    size: 20, color: colors.tint, semanticLabel: 'Joined')
              else
                Icon(CupertinoIcons.chevron_right,
                    size: 16, color: colors.secondary),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Text(text,
              style: TextStyle(fontSize: 16, color: colors.secondary)),
        );
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
          child: Text(text,
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: colors.text)),
        );
    return Scaffold(
      appBar: _bar(context, 'Communities', actions: [
        IconButton(
          tooltip: 'New community',
          onPressed: _create,
          icon: Icon(CupertinoIcons.add, color: colors.tint),
        ),
      ]),
      body: StreamBuilder<List<Community>>(
        stream: _mine,
        builder: (context, mine) {
          final joined = mine.data ?? const <Community>[];
          final ids = {for (final c in joined) c.id};
          return FutureBuilder<List<Community>>(
            future: _found,
            builder: (context, found) {
              final q = _query.trim().toLowerCase();
              final shown = [
                for (final c in found.data ?? const <Community>[])
                  if (c.name.toLowerCase().contains(q)) c,
              ];
              return ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.only(bottom: 28),
                children: [
                  if (joined.isNotEmpty) ...[
                    heading('Yours'),
                    for (final c in joined) _row(colors, c, joined: true),
                  ],
                  heading('Find your people'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    child: CupertinoSlidingSegmentedControl<CommunityKind>(
                      groupValue: _kind,
                      children: {
                        for (final k in CommunityKind.values)
                          k: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(k.label,
                                style: TextStyle(
                                    fontSize: 15.5, color: colors.text)),
                          ),
                      },
                      onValueChanged: (value) => setState(() {
                        _kind = value ?? _kind;
                        _found = _load();
                      }),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: CupertinoSearchTextField(
                      onChanged: (value) => setState(() => _query = value),
                      backgroundColor: colors.field,
                      borderRadius: BorderRadius.circular(23),
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                      prefixInsets: const EdgeInsets.only(left: 14),
                      style: TextStyle(
                          color: colors.text,
                          fontSize: 17,
                          fontFamily: appFont),
                    ),
                  ),
                  if (found.connectionState != ConnectionState.done)
                    const Padding(
                        padding: EdgeInsets.all(24),
                        child: CupertinoActivityIndicator())
                  else if (found.hasError)
                    note('Could not load communities. Check your connection.')
                  else if (shown.isEmpty)
                    note(q.isEmpty
                        ? 'Nothing here yet. Tap + to make the first one.'
                        : 'Nothing with that name. Tap + to make it.'),
                  for (final c in shown)
                    _row(colors, c, joined: ids.contains(c.id)),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// The posts of one community.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen(
      {super.key, required this.service, required this.community});

  final ChatService service;
  final Community community;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  CommunityService get _all => widget.service.communities;
  late final Stream<List<CommunityPost>> _posts =
      _all.posts(widget.community.id);
  late final Stream<List<Community>> _mine = _all.mine();
  late final String _myId = widget.service.me!.id;

  /// Who joined, once that has loaded.
  List<String>? _members;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<void> _count() async {
    try {
      final members = await _all.members(widget.community.id);
      if (mounted) setState(() => _members = members);
    } catch (_) {}
  }

  Future<bool> _try(Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await work();
      return true;
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
      return false;
    }
  }

  Future<void> _toggle(bool joined) async {
    if (_busy) return;
    setState(() => _busy = true);
    await _try(() =>
        joined ? _all.leave(widget.community) : _all.join(widget.community));
    await _count();
    if (mounted) setState(() => _busy = false);
  }

  AppUser _user(CommunityPost post) =>
      People.instance.find(post.by) ??
      AppUser(id: post.by, name: post.name, username: '');

  Future<void> _menu(CommunityPost post) async {
    final canRemove = post.by == _myId || widget.community.by == _myId;
    final choice = await showPingMenu<String>(context, items: [
      if (post.by != _myId)
        const MenuItem(
            'profile', 'View profile', CupertinoIcons.person_crop_circle),
      if (post.by != _myId)
        const MenuItem('report', 'Report', CupertinoIcons.flag, danger: true),
      if (canRemove)
        const MenuItem('remove', 'Remove post', CupertinoIcons.trash,
            danger: true),
    ]);
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'profile':
        openProfile(context, widget.service, _user(post));
      case 'report':
        await askToReport(context, widget.service,
            user: AppUser(id: post.by, name: post.name, username: ''),
            conversationId: 'community/${widget.community.id}',
            message: Message(
                id: post.id,
                senderId: post.by,
                sentAt: post.at,
                text: post.text));
      case 'remove':
        final sure = await confirm(context,
            title: 'Remove this post?', action: 'Remove');
        if (sure) {
          await _try(() => _all.removePost(widget.community.id, post));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: _bar(context, widget.community.name),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<Community>>(
          stream: _mine,
          builder: (context, mine) {
            final joined =
                mine.data?.any((c) => c.id == widget.community.id) ?? false;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
                  child: Row(
                    children: [
                      Expanded(child: _memberButton(colors)),
                      const SizedBox(width: 10),
                      if (mine.hasData)
                        PillButton(joined ? 'Joined' : 'Join',
                            quiet: joined,
                            onTap: _busy ? null : () => _toggle(joined)),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.divider),
                Expanded(child: _list(colors)),
                if (joined)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                    child: SayBox(
                      hint: 'Write to everyone',
                      maxLength: 500,
                      lines: 5,
                      onSend: (text) =>
                          _try(() => _all.post(widget.community, text)),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Some faces and how many there are. Opens the whole list.
  Widget _memberButton(AppColors colors) {
    final members = _members;
    if (members == null || members.isEmpty) {
      return Text('Open to everyone on Ping',
          style: TextStyle(fontSize: 15, color: colors.secondary));
    }
    final faces = members.take(4).toList();
    return Align(
      alignment: Alignment.centerLeft,
      child: Pressable(
        label: 'See the members',
        onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
            builder: (_) => _MembersScreen(
                service: widget.service,
                community: widget.community,
                members: members))),
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListenableBuilder(
                listenable: People.instance,
                builder: (context, _) => SizedBox(
                  width: 32 + (faces.length - 1) * 21,
                  height: 32,
                  child: Stack(
                    children: [
                      for (final (i, id) in faces.indexed)
                        Positioned(
                          left: i * 21,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.background),
                            child: Avatar(
                                name: id == _myId
                                    ? widget.service.me!.name
                                    : People.instance.find(id)?.name ?? '',
                                size: 28,
                                userId: id),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                    members.length == 1
                        ? '1 member'
                        : '${members.length} members',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.text)),
              ),
              const SizedBox(width: 4),
              Icon(CupertinoIcons.chevron_right,
                  size: 14, color: colors.secondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(AppColors colors) => StreamBuilder<List<CommunityPost>>(
        stream: _posts,
        builder: (context, snapshot) {
          if (!snapshot.hasData && !snapshot.hasError) {
            return const Center(child: CupertinoActivityIndicator());
          }
          return ValueListenableBuilder<Map<String, String>>(
            valueListenable: widget.service.blocked,
            builder: (context, blocked, _) {
              final posts = [
                for (final p in snapshot.data ?? const <CommunityPost>[])
                  if (!blocked.containsKey(p.by)) p,
              ];
              if (posts.isEmpty) {
                return Center(
                  child: Text(
                      snapshot.hasError
                          ? 'Could not load the posts.'
                          : 'No posts yet. Join and say hello.',
                      style: TextStyle(fontSize: 16, color: colors.secondary)),
                );
              }
              return ListView.separated(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: posts.length,
                separatorBuilder: (_, __) =>
                    Divider(height: 1, indent: 68, color: colors.divider),
                itemBuilder: (_, i) => _post(colors, posts[i]),
              );
            },
          );
        },
      );

  Widget _post(AppColors colors, CommunityPost post) => InkWell(
        onLongPress: () => _menu(post),
        onSecondaryTap: () => _menu(post),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar(name: post.name, size: 40, userId: post.by),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText('${post.name} · ${listTime(post.at)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 14, color: colors.secondary)),
                    const SizedBox(height: 3),
                    EmojiText(post.text,
                        style: TextStyle(
                            fontSize: 16.5, height: 1.35, color: colors.text)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'More',
                onPressed: () => _menu(post),
                icon: Icon(CupertinoIcons.ellipsis,
                    size: 19, color: colors.secondary),
              ),
            ],
          ),
        ),
      );
}

/// Everyone in a community, the newest first.
class _MembersScreen extends StatelessWidget {
  const _MembersScreen(
      {required this.service, required this.community, required this.members});

  final ChatService service;
  final Community community;
  final List<String> members;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _bar(context, 'Members of ${community.name}'),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          service.blocked,
          service.friends,
          People.instance,
        ]),
        builder: (context, _) {
          final shown = [
            for (final id in members)
              if (!service.blocked.value.containsKey(id)) id,
          ];
          return CardList(
            count: shown.length,
            bottom: 24 + MediaQuery.paddingOf(context).bottom,
            builder: (context, i) => _member(context, shown[i]),
          );
        },
      ),
    );
  }

  Widget _member(BuildContext context, String id) {
    final isMe = id == service.me?.id;
    final user = isMe
        ? service.me!
        : People.instance.find(id) ?? AppUser(id: id, name: '…', username: '');
    final username = user.username.isEmpty ? '' : '@${user.username}';
    return PersonTile(
      key: ValueKey(id),
      id: id,
      name: isMe ? 'You' : user.name,
      detail: community.by == id
          ? [username, 'Made this community']
              .where((t) => t.isNotEmpty)
              .join(' · ')
          : username,
      onTap: isMe ? null : () => openProfile(context, service, user),
      trailing: [
        if (!isMe && user.username.isNotEmpty)
          FriendButton(service: service, user: user),
        const SizedBox(width: 6),
      ],
    );
  }
}
