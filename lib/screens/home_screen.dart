import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../hidden_chats.dart';
import '../models.dart';
import '../nicknames.dart';
import '../seen_stories.dart';
import '../services/call_service.dart';
import '../services/chat_service.dart';
import '../services/push.dart';
import '../sounds.dart';
import '../widgets/tab_bar.dart';
import 'call_screen.dart';
import 'calls_screen.dart';
import 'chat_screen.dart';
import 'chats_screen.dart';
import 'friends_screen.dart';
import 'group_call_screen.dart';
import 'hidden_chats_screen.dart';
import 'me_screen.dart';
import 'new_chat_screen.dart';
import 'pin_screen.dart';
import 'story_screens.dart';

/// The four tabs. This screen stays alive under everything else, so it also
/// follows your chats, rings for calls and says that you are online.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const _friends = 0, _chatsTab = 1, _callsTab = 2, _meTab = 3;
  static const _callsSeenKey = 'calls_seen';

  int _tab = _chatsTab;

  /// Kept through signing out, while this screen is on its way off.
  late AppUser _lastMe = widget.service.me!;
  AppUser get _me => _lastMe = widget.service.me ?? _lastMe;

  StreamSubscription<List<Conversation>>? _chatsSub;
  StreamSubscription<Call>? _callsSub;
  StreamSubscription<List<CallRecord>>? _historySub;
  StreamSubscription<List<Story>>? _storySub;

  List<Conversation> _chats = [];
  bool _loaded = false;
  bool _failed = false;
  Map<String, int>? _unread;
  List<Suggestion> _suggestions = [];
  Set<String>? _storyPeople;
  List<Story> _stories = [];

  /// Null until they have loaded.
  List<CallRecord>? _history;
  bool _historyFailed = false;

  /// When you last looked at the Calls tab on this device.
  DateTime _callsSeen = DateTime.now();

  /// Group calls that already rang here.
  final Set<String> _rang = {};

  @override
  void initState() {
    super.initState();
    SeenStories.instance.load();
    WidgetsBinding.instance.addObserver(this);
    widget.service.blocked.addListener(_redraw);
    widget.service.hidden.addListener(_redraw);
    widget.service.hidden.addListener(_openWanted);
    Nicknames.instance.addListener(_redraw);
    widget.service.hidden.addListener(_rememberForPush);
    Nicknames.instance.addListener(_rememberForPush);
    _wanted = Push.instance.takeOpened();
    _pushSub = Push.instance.opened.listen((id) {
      _wanted = id;
      _openWanted();
    });
    _setOnline(true);
    _online = Timer.periodic(const Duration(minutes: 2), (_) {
      if (_isVisible) _setOnline(true);
    });
    _chatsSub = widget.service.conversations().listen(_received,
        onError: (Object _) => setState(() => _failed = true));
    _callsSub =
        widget.service.calls?.incoming().listen(_ring, onError: (Object _) {});
    _historySub = widget.service.callHistory().listen((list) {
      setState(() {
        _history = list;
        _historyFailed = false;
      });
      if (_tab == _callsTab) _sawCalls();
    }, onError: (Object _) => setState(() => _historyFailed = true));
    _loadCallsSeen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.service.blocked.removeListener(_redraw);
    widget.service.hidden.removeListener(_redraw);
    widget.service.hidden.removeListener(_openWanted);
    Nicknames.instance.removeListener(_redraw);
    widget.service.hidden.removeListener(_rememberForPush);
    Nicknames.instance.removeListener(_rememberForPush);
    _pushSub?.cancel();
    _online?.cancel();
    _chatsSub?.cancel();
    _callsSub?.cancel();
    _historySub?.cancel();
    _storySub?.cancel();
    super.dispose();
  }

  Timer? _online;
  bool _isVisible = true;

  void _redraw() {
    if (mounted) setState(() {});
  }

  void _setOnline(bool value) =>
      widget.service.setOnline(value).catchError((Object _) {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // "Inactive" only means another window is in front, so it is ignored.
    if (state == AppLifecycleState.inactive) return;
    final visible = state == AppLifecycleState.resumed;
    if (visible == _isVisible) return;
    _isVisible = visible;
    _setOnline(visible);
    _lockHidden(visible);
  }

  void _ring(Call call) {
    final calls = widget.service.calls;
    if (calls == null || !mounted) return;
    if (calls.busy) {
      calls.finish(call.id, 'declined').ignore();
      return;
    }
    calls.busy = true;
    Navigator.of(context).push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => IncomingCall(calls: calls, call: call),
    ));
  }

  Future<void> _loadCallsSeen() async {
    try {
      final saved = await SharedPreferences.getInstance();
      final at = saved.getInt(_callsSeenKey);
      if (at == null) {
        await saved.setInt(_callsSeenKey, _callsSeen.millisecondsSinceEpoch);
      } else if (mounted && _tab != _callsTab) {
        setState(() => _callsSeen = DateTime.fromMillisecondsSinceEpoch(at));
      }
    } catch (_) {}
  }

  Future<void> _sawCalls() async {
    _callsSeen = DateTime.now();
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setInt(_callsSeenKey, _callsSeen.millisecondsSinceEpoch);
    } catch (_) {}
  }

  void _choose(int tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = tab;
      if (tab == _callsTab) _sawCalls();
    });
  }

  void _received(List<Conversation> chats) {
    final before = _unread;
    final now = {for (final c in chats) c.id: c.unread[_me.id] ?? 0};
    _unread = now;
    setState(() {
      _chats = chats;
      _loaded = true;
      _failed = false;
    });
    _watchStories(chats);
    _ringGroupCalls(chats);
    // Not during a screen update.
    if (_wanted != null) scheduleMicrotask(_openWanted);
    if (before == null) {
      _loadSuggestions(chats);
    } else if (now.entries.any((e) =>
        e.value > (before[e.key] ?? 0) && !_hidden.ids.contains(e.key))) {
      Sounds.instance.receive();
    }
  }

  StreamSubscription<String>? _pushSub;

  /// The chat of a tapped notification, until it can be opened.
  String? _wanted;

  /// Notifications use your own names, and never name a hidden chat.
  void _rememberForPush() {
    if (!_hidden.isLoaded || widget.service.me == null) return;
    Push.instance
        .remember(names: Nicknames.instance.value, hidden: _hidden.ids);
  }

  void _openWanted() {
    final id = _wanted;
    if (id == null || !_loaded || !_hidden.isLoaded || !mounted) return;
    if (widget.service.calls?.busy ?? false) return;
    _wanted = null;
    if (!_chats.any((c) => c.id == id)) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    _open(id);
  }

  /// True while your hidden chats are on screen.
  bool _hiddenOpen = false;
  DateTime? _leftAt;

  /// Closes hidden chats if you were away for a minute.
  void _lockHidden(bool visible) {
    if (!visible) {
      _leftAt ??= DateTime.now();
      return;
    }
    final left = _leftAt;
    _leftAt = null;
    if (!_hiddenOpen ||
        left == null ||
        (widget.service.calls?.busy ?? false) ||
        DateTime.now().difference(left) < const Duration(minutes: 1)) {
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  HiddenChats get _hidden => widget.service.hidden.value;

  /// Every chat that you did not hide.
  List<Conversation> get _shown => [
        for (final c in _chats)
          if (!_hidden.ids.contains(c.id)) c
      ];

  /// Stories of people whose chat you hid would give them away.
  List<Story> get _shownStories {
    final people = {
      for (final c in _chats)
        if (!c.isGroup && _hidden.ids.contains(c.id)) ...c.othersThan(_me.id),
    };
    return [
      for (final s in _stories)
        if (!people.contains(s.ownerId)) s
    ];
  }

  Future<void> _openHidden() async {
    if (!await unlockHidden(context, widget.service) || !mounted) return;
    _hiddenOpen = true;
    await Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (_) => HiddenChatsScreen(service: widget.service)));
    _hiddenOpen = false;
  }

  /// Follows the stories of everyone who has written to you.
  void _watchStories(List<Conversation> chats) {
    final people = {
      for (final c in chats)
        if (!c.isGroup) ...c.othersThan(_me.id).where(c.spoke.contains),
    };
    final before = _storyPeople;
    if (before != null &&
        before.length == people.length &&
        before.containsAll(people)) {
      return;
    }
    _storyPeople = people;
    _storySub?.cancel();
    _storySub = widget.service.stories(people).listen((list) {
      if (mounted) setState(() => _stories = list);
    }, onError: (Object _) {});
  }

  void _ringGroupCalls(List<Conversation> chats) {
    for (final chat in chats) {
      final call = chat.call;
      if (call == null || !call.isLive || !_rang.add(call.id)) continue;
      final age = DateTime.now().difference(call.startedAt);
      if (call.startedBy == _me.id || age > const Duration(seconds: 45)) {
        continue; // The chat still shows a Join button.
      }
      // Not during a screen update.
      scheduleMicrotask(() => _ringGroup(chat, call));
    }
  }

  Future<void> _ringGroup(Conversation chat, GroupCallInfo call) async {
    final calls = widget.service.calls;
    if (calls == null || calls.busy || !mounted) return;
    calls.busy = true;
    final join = await Navigator.of(context).push(CupertinoPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => IncomingGroupCall(
        title: chat.titleFor(_me.id),
        callerName: chat.shortNameOf(call.startedBy),
        video: call.video,
        stillGoing: widget.service
            .conversation(chat.id)
            .map((c) => c?.call?.id == call.id),
      ),
    ));
    calls.busy = false;
    if (join != true || !mounted) return;
    await openGroupCall(context, widget.service, chat, video: call.video);
  }

  String _nameOf(String userId) {
    for (final c in _chats) {
      if (c.names.containsKey(userId)) return c.nameOf(userId);
    }
    return 'Someone';
  }

  void _newStory() {
    Navigator.of(context).push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => NewStoryScreen(service: widget.service, chats: _chats),
    ));
  }

  void _openStory(String userId, List<Story> stories) {
    Navigator.of(context).push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => StoryViewer(
        service: widget.service,
        name: userId == _me.id ? _me.name : _nameOf(userId),
        stories: stories,
        onReply: userId == _me.id ? null : _replyToStory,
      ),
    ));
  }

  Future<void> _replyToStory(Story story, String text) async {
    final chat = _chats
        .firstWhere((c) => !c.isGroup && c.members.contains(story.ownerId));
    // Shown above the reply like any quoted message.
    final quote = story.text.isEmpty
        ? 'Story: photo'
        : 'Story: ${story.text.characters.take(90)}';
    await widget.service.sendMessage(
        chat,
        Draft(
          text: text,
          replyTo: Message(
              id: story.id,
              senderId: story.ownerId,
              sentAt: story.createdAt,
              text: quote),
        ));
  }

  Future<void> _loadSuggestions(List<Conversation> chats) async {
    try {
      final people = await widget.service.suggestedPeople(chats);
      if (mounted) setState(() => _suggestions = people);
    } catch (_) {
      // Suggestions are an extra, so everything works without them.
    }
  }

  Future<void> _open(String conversationId) async {
    // Looking somebody up is no way around the PIN.
    final isHidden = _hidden.ids.contains(conversationId);
    if (isHidden) {
      if (!await unlockHidden(context, widget.service) || !mounted) return;
      _hiddenOpen = true;
    }
    await Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) =>
          ChatScreen(service: widget.service, conversationId: conversationId),
    ));
    if (isHidden) _hiddenOpen = false;
  }

  Future<void> _newChat() async {
    final id = await Navigator.of(context).push(CupertinoPageRoute<String>(
      fullscreenDialog: true,
      builder: (_) => NewChatScreen(
        service: widget.service,
        suggested: _suggestions.map((s) => s.user).toList(),
      ),
    ));
    if (id != null && mounted) await _open(id);
  }

  bool _isBlocked(Conversation c) =>
      !c.isGroup &&
      c.othersThan(_me.id).any(widget.service.blocked.value.containsKey);

  @override
  Widget build(BuildContext context) {
    final myId = _me.id;
    final loaded = _loaded && _hidden.isLoaded;
    final shown = _shown;
    final byId = {for (final c in shown) c.id: c};
    final unread = shown.fold(0, (sum, c) => sum + (c.unread[myId] ?? 0));
    final missed = (_history ?? const <CallRecord>[])
        .where((c) =>
            c.isMissed &&
            c.at.isAfter(_callsSeen) &&
            byId.containsKey(c.conversationId))
        .length;
    return PopScope(
      // The Android back button returns to your chats before it closes Ping.
      canPop: _tab == _chatsTab,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _choose(_chatsTab);
      },
      child: Scaffold(
        // Only the chats are kept while hidden, so they stay where you
        // scrolled to.
        body: IndexedStack(
          index: _tab,
          sizing: StackFit.expand,
          children: [
            _tab == _friends
                ? FriendsScreen(
                    service: widget.service,
                    loaded: loaded,
                    failed: _failed,
                    // Someone becomes a friend once you have written to them.
                    chats: [
                      for (final c in shown)
                        if (!c.isGroup &&
                            !_isBlocked(c) &&
                            (c.spoke.contains(myId) || c.lastSenderId == myId))
                          c,
                    ],
                    onOpen: _open,
                    onAdd: _newChat,
                  )
                : const SizedBox.shrink(),
            ChatsScreen(
              service: widget.service,
              me: _me,
              chats: loaded ? shown : null,
              failed: _failed,
              stories: _shownStories,
              nameOf: _nameOf,
              onOpen: _open,
              onNewChat: _newChat,
              onNewStory: _newStory,
              onOpenStory: _openStory,
            ),
            _tab == _callsTab
                ? CallsScreen(
                    service: widget.service,
                    history: _history,
                    failed: _historyFailed,
                    chats: byId,
                    onOpen: _open,
                    onFriends: () => _choose(_friends),
                  )
                : const SizedBox.shrink(),
            _tab == _meTab
                ? MeScreen(
                    service: widget.service, me: _me, onHidden: _openHidden)
                : const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: PingTabBar(
          selected: _tab,
          onChoose: _choose,
          tabs: [
            const PingTab('Friends', CupertinoIcons.person_2,
                CupertinoIcons.person_2_fill),
            PingTab('Chats', CupertinoIcons.chat_bubble,
                CupertinoIcons.chat_bubble_fill,
                count: unread, countLabel: 'unread'),
            PingTab('Calls', CupertinoIcons.phone, CupertinoIcons.phone_fill,
                count: missed, countLabel: 'missed'),
            const PingTab('Me', CupertinoIcons.person_crop_circle,
                CupertinoIcons.person_crop_circle_fill),
          ],
        ),
      ),
    );
  }
}
