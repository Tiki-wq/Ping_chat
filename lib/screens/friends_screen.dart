import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/person_tile.dart';
import '../widgets/pull_to_refresh.dart';
import '../widgets/safety.dart';
import 'profile_screen.dart';
import 'dart:async';

/// Requests, your friends, and people you may know.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key, required this.service, required this.chats});

  final ChatService service;
  final ValueNotifier<List<Conversation>> chats;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  late final _hiddenKey = 'quick_add_hidden_${widget.service.me?.id}';

  List<Suggestion>? _quickAdd;
  Set<String> _hidden = {};
  bool _loading = false;

  /// Friends the suggestions were made with, to notice when they are old.
  Set<String>? _madeWith;

  String _query = '';
  List<AppUser> _results = [];
  Timer? _debounce;
  int _searchId = 0;
  bool _searchFailed = false;
  bool _searching = false;

  ChatService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    _service.friends.addListener(_friendsChanged);
    _loadHidden().whenComplete(_friendsChanged);
  }

  @override
  void dispose() {
    _service.friends.removeListener(_friendsChanged);
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadHidden() async {
    try {
      final saved = await SharedPreferences.getInstance();
      _hidden = {...?saved.getStringList(_hiddenKey)};
    } catch (_) {}
  }

  void _friendsChanged() {
    if (!mounted) return;
    final now = _service.friends.value;
    if ((now.isReady || now.isRefused) &&
        (_madeWith == null || _madeWith!.length != now.ids.length)) {
      _loadQuickAdd();
    }
  }

  Future<void> _loadQuickAdd() async {
    if (_loading) return;
    _loading = true;
    _madeWith = _service.friends.value.ids;
    try {
      final found = await _service.quickAdd(widget.chats.value);
      if (mounted) setState(() => _quickAdd = found);
    } catch (_) {
      if (mounted) setState(() => _quickAdd ??= const []);
    }
    _loading = false;
  }

  Future<void> _reload() async {
    await _service.refresh();
    await _loadQuickAdd();
  }

  Future<void> _hide(String id) async {
    setState(() => _hidden = {..._hidden, id});
    try {
      final saved = await SharedPreferences.getInstance();
      // The newest 200, so this never grows without end.
      final all = _hidden.toList();
      await saved.setStringList(
          _hiddenKey, all.sublist(all.length > 200 ? all.length - 200 : 0));
    } catch (_) {}
  }

  void _search(String value) {
    setState(() {
      _query = value.trim();
      _searching = true;
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final id = ++_searchId;
      try {
        final found = await _service.searchUsers(_query);
        if (!mounted || id != _searchId) return;
        setState(() {
          _results = found;
          _searchFailed = _searching = false;
        });
      } catch (_) {
        if (!mounted || id != _searchId) return;
        setState(() {
          _searchFailed = true;
          _searching = false;
        });
      }
    });
  }

  Future<void> _try(Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await work();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Future<void> _friendMenu(AppUser user) async {
    final choice = await showPingMenu<String>(
      context,
      title: user.name,
      items: const [
        MenuItem('profile', 'View profile', CupertinoIcons.person_crop_circle),
        MenuItem('message', 'Message', CupertinoIcons.chat_bubble),
        MenuItem('remove', 'Remove friend', CupertinoIcons.person_badge_minus,
            danger: true),
        MenuItem('block', 'Block', CupertinoIcons.hand_raised, danger: true),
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
      case 'block':
        await askToBlock(context, _service, user);
    }
  }

  AppUser _user(String id) =>
      People.instance.find(id) ?? AppUser(id: id, name: '…', username: '');

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 10, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Friends',
                        style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            color: colors.text)),
                  ),
                  IconButton(
                    tooltip: 'Copy my invite link',
                    onPressed: () =>
                        copyProfileLink(context, _service.me?.username ?? ''),
                    icon: Icon(CupertinoIcons.link,
                        color: iconTint(colors), size: 25),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: CupertinoSearchTextField(
                placeholder: 'Find people by username',
                onChanged: _search,
                backgroundColor: colors.field,
                style: TextStyle(color: colors.text, fontSize: 17),
              ),
            ),
            Expanded(
              child: PullToRefresh(
                onRefresh: _reload,
                child: ListenableBuilder(
                  listenable: Listenable.merge(
                      [_service.friends, People.instance, _service.blocked]),
                  builder: (context, _) =>
                      _query.isEmpty ? _lists(colors) : _found(colors),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _found(AppColors colors) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (_searching && _results.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: CupertinoActivityIndicator(),
            )
          else if (_searchFailed)
            _note(colors, 'Search failed. Check your connection.')
          else if (_results.isEmpty)
            _note(colors, 'Nobody found with that username.'),
          for (final user in _results)
            PersonTile(
              key: ValueKey(user.id),
              id: user.id,
              name: user.name,
              detail: '@${user.username}',
              onTap: () => openProfile(context, _service, user),
              trailing: [FriendButton(service: _service, user: user)],
            ),
        ],
      );

  Widget _lists(AppColors colors) {
    final friends = _service.friends.value;
    final mine = [for (final id in friends.ids) _user(id)]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final quick = [
      for (final s in _quickAdd ?? const <Suggestion>[])
        if (!_hidden.contains(s.user.id) &&
            !_service.blocked.value.containsKey(s.user.id) &&
            // Stays for a moment as "Requested".
            const {FriendState.none, FriendState.asked}
                .contains(friends.stateOf(s.user.id)))
          s,
    ];
    var row = 0;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (friends.isRefused)
          _note(colors,
              'Friends are not switched on yet. The new Firestore rules need to be published first.'),
        if (friends.incoming.isNotEmpty) ...[
          _heading(colors, 'Added you', friends.incoming.length),
          for (final id in friends.incoming)
            FadeSlideIn(
              key: ValueKey('in $id'),
              index: row++,
              child: PersonTile(
                id: id,
                name: _user(id).name,
                detail: '@${_user(id).username}',
                onTap: () => openProfile(context, _service, _user(id)),
                trailing: [
                  FriendButton(service: _service, user: _user(id)),
                  _dismiss(colors, 'Turn down',
                      () => _try(() => _service.dropRequest(id))),
                ],
              ),
            ),
        ],
        if (mine.isNotEmpty) ...[
          _heading(colors, 'My friends', mine.length),
          for (final user in mine)
            FadeSlideIn(
              key: ValueKey('friend ${user.id}'),
              index: row++,
              child: PersonTile(
                id: user.id,
                name: user.name,
                detail: user.bio.isEmpty ? '@${user.username}' : user.bio,
                onTap: () => openProfile(context, _service, user),
                trailing: [
                  IconButton(
                    tooltip: 'Message ${user.name}',
                    onPressed: () => openChatWith(context, _service, user),
                    icon: Icon(CupertinoIcons.chat_bubble_fill,
                        color: iconTint(colors), size: 22),
                  ),
                  IconButton(
                    tooltip: 'More',
                    onPressed: () => _friendMenu(user),
                    icon: Icon(CupertinoIcons.ellipsis,
                        color: colors.secondary, size: 21),
                  ),
                ],
              ),
            ),
        ],
        _heading(colors, 'Quick add', null),
        if (_quickAdd == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: CupertinoActivityIndicator(),
          )
        else if (quick.isEmpty)
          _note(colors,
              'Nobody new right now. Send people your invite link instead.'),
        for (final s in quick)
          FadeSlideIn(
            key: ValueKey('quick ${s.user.id}'),
            index: row++,
            child: PersonTile(
              id: s.user.id,
              name: s.user.name,
              detail: s.mutuals.isEmpty
                  ? s.reason
                  : mutualLabel(
                      [
                        for (final id in s.mutuals)
                          People.instance.find(id)?.name.split(' ').first,
                      ].nonNulls.toList(),
                      s.mutuals.length),
              onTap: () => openProfile(context, _service, s.user),
              trailing: [
                FriendButton(service: _service, user: s.user),
                _dismiss(colors, 'Hide', () => _hide(s.user.id)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _dismiss(AppColors colors, String label, VoidCallback onTap) =>
      IconButton(
        tooltip: label,
        onPressed: onTap,
        icon: Icon(CupertinoIcons.xmark, size: 17, color: colors.secondary),
      );

  Widget _heading(AppColors colors, String text, int? count) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
        child: Text(count == null ? text : '$text  $count',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.secondary)),
      );

  Widget _note(AppColors colors, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Text(text,
            style: TextStyle(fontSize: 15.5, color: colors.secondary)),
      );
}
