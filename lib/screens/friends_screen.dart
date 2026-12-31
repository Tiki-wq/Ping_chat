import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/card_list.dart';
import '../widgets/motion.dart';
import '../widgets/person_tile.dart';
import '../widgets/pull_to_refresh.dart';
import 'people_screen.dart';
import 'communities_screen.dart';
import 'profile_screen.dart';
import 'dart:async';

/// Friend requests, new followers, and people you may know. Those who are
/// your friends already have their own page.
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
                    child: Text('Friends', style: pageTitle(colors)),
                  ),
                  ListenableBuilder(
                    listenable: _service.friends,
                    builder: (context, _) => PillButton(
                        'My friends  ${_service.friends.value.ids.length}',
                        quiet: true,
                        onTap: () => openPeople(context, _service, _service.me!,
                            PeopleList.friends)),
                  ),
                  IconButton(
                    tooltip: 'Copy my invite link',
                    onPressed: () =>
                        copyProfileLink(context, _service.me?.username ?? ''),
                    icon:
                        Icon(CupertinoIcons.link, color: colors.tint, size: 25),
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
                borderRadius: BorderRadius.circular(23),
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                prefixInsets: const EdgeInsets.only(left: 14),
                style: TextStyle(
                    color: colors.text, fontSize: 17, fontFamily: appFont),
              ),
            ),
            Expanded(
              child: PullToRefresh(
                onRefresh: _reload,
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    _service.friends,
                    _service.follows,
                    People.instance,
                    _service.blocked,
                  ]),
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
          if (_results.isNotEmpty)
            CardGroup(children: [
              for (final user in _results)
                PersonTile(
                  key: ValueKey(user.id),
                  id: user.id,
                  name: user.name,
                  detail: '@${user.username}',
                  onTap: () => openProfile(context, _service, user),
                  trailing: [FriendButton(service: _service, user: user)],
                ),
            ]),
        ],
      );

  Widget _lists(AppColors colors) {
    final friends = _service.friends.value;
    final incoming = [
      for (final id in friends.incoming)
        if (!_service.blocked.value.containsKey(id)) id,
    ];
    final follows = _service.follows.value;
    // People who started following you this week. The rest are in the list.
    final newFollowers = [
      for (final MapEntry(:key, :value) in follows.followers.entries)
        if (!follows.following.contains(key) &&
            !friends.ids.contains(key) &&
            !_service.blocked.value.containsKey(key) &&
            DateTime.now().difference(value) < const Duration(days: 7))
          key,
    ].take(5).toList();
    final quick = [
      for (final s in _quickAdd ?? const <Suggestion>[])
        if (!_hidden.contains(s.user.id) &&
            !newFollowers.contains(s.user.id) &&
            !_service.blocked.value.containsKey(s.user.id) &&
            // Stays for a moment as "Requested".
            const {FriendState.none, FriendState.asked}
                .contains(friends.stateOf(s.user.id)))
          s,
    ];
    var row = 0;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding:
          EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 76),
      children: [
        if (friends.isRefused)
          _note(colors,
              'Friends are not switched on yet. The new Firestore rules need to be published first.'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Pressable(
            onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                builder: (_) => CommunitiesScreen(service: _service))),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF17803F), Color(0xFF0B6B73)]),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Row(
                children: [
                  Icon(CupertinoIcons.person_3_fill,
                      color: Colors.white, size: 27),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Communities',
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                        Text('Your state, your school, your people',
                            style:
                                TextStyle(fontSize: 14, color: Colors.white)),
                      ],
                    ),
                  ),
                  Icon(CupertinoIcons.chevron_right,
                      color: Colors.white, size: 17),
                ],
              ),
            ),
          ),
        ),
        _heading(colors, 'Friend requests',
            incoming.isEmpty ? null : incoming.length),
        if (incoming.isEmpty)
          _note(colors, 'No requests right now. New ones show up here.'),
        if (incoming.isNotEmpty)
          CardGroup(children: [
            for (final id in incoming)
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
          ]),
        if (newFollowers.isNotEmpty) ...[
          _heading(colors, 'New followers', null),
          CardGroup(children: [
            for (final id in newFollowers)
              FadeSlideIn(
                key: ValueKey('follower $id'),
                index: row++,
                child: PersonTile(
                  id: id,
                  name: _user(id).name,
                  detail: 'Started following you',
                  onTap: () => openProfile(context, _service, _user(id)),
                  trailing: [
                    FollowButton(service: _service, user: _user(id)),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
          ]),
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
        if (quick.isNotEmpty)
          CardGroup(children: [
            for (final s in quick)
              FadeSlideIn(
                key: ValueKey('quick ${s.user.id}'),
                index: row++,
                child: PersonTile(
                  id: s.user.id,
                  name: s.user.name,
                  detail: s.mutuals.isEmpty
                      ? s.reason
                      : mutualCount(s.mutuals.length),
                  onTap: () => openProfile(context, _service, s.user),
                  trailing: [
                    FriendButton(service: _service, user: s.user),
                    _dismiss(colors, 'Hide', () => _hide(s.user.id)),
                  ],
                ),
              ),
          ]),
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
