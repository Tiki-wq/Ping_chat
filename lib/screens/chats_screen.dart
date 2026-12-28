import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../appearance.dart';
import '../models.dart';
import '../services/call_service.dart';
import '../services/chat_service.dart';
import '../services/push.dart';
import '../seen_stories.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../time_format.dart';
import '../widgets/avatar.dart';
import '../widgets/pull_to_refresh.dart';
import '../widgets/story_row.dart';
import 'call_screen.dart';
import 'chat_screen.dart';
import 'edit_profile_screen.dart';
import 'group_call_screen.dart';
import 'new_chat_screen.dart';
import 'privacy_screen.dart';
import 'story_screens.dart';

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> with WidgetsBindingObserver {
  late final Stream<List<Conversation>> _stream =
      widget.service.conversations().map(_received);

  /// Kept through signing out, while this screen is on its way off.
  late AppUser _lastMe = widget.service.me!;
  AppUser get _me => _lastMe = widget.service.me ?? _lastMe;
  String _filter = '';
  Map<String, int>? _unread;
  List<Suggestion> _suggestions = [];
  StreamSubscription<Call>? _callsSub;

  StreamSubscription<List<Story>>? _storySub;
  Set<String>? _storyPeople;
  List<Story> _stories = [];
  List<Conversation> _chats = [];

  /// Group calls that already rang here.
  final Set<String> _rang = {};

  @override
  void initState() {
    super.initState();
    SeenStories.instance.load();
    WidgetsBinding.instance.addObserver(this);
    widget.service.blocked.addListener(_redraw);
    _setOnline(true);
    _online = Timer.periodic(const Duration(minutes: 2), (_) {
      if (_isVisible) _setOnline(true);
    });
    _callsSub =
        widget.service.calls?.incoming().listen(_ring, onError: (Object _) {});
    Push.instance.tapped.addListener(_openTapped);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openTapped());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Push.instance.tapped.removeListener(_openTapped);
    widget.service.blocked.removeListener(_redraw);
    _online?.cancel();
    _callsSub?.cancel();
    _storySub?.cancel();
    super.dispose();
  }

  Timer? _online;
  bool _isVisible = true;
  DateTime _leftAt = DateTime.now();

  Future<void> _reload() {
    _storyPeople = null; // Follows the stories again too.
    _watchStories(_chats);
    return widget.service.refresh();
  }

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
    if (!visible) {
      _leftAt = DateTime.now();
    } else if (DateTime.now().difference(_leftAt) >
        const Duration(seconds: 30)) {
      // The connection may have died in the meantime.
      _reload().ignore();
    }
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

  /// Runs on every update of the chat list. This screen stays alive under an
  /// open chat, so it can play the sound for every new message.
  List<Conversation> _received(List<Conversation> chats) {
    final before = _unread;
    final now = {for (final c in chats) c.id: c.unread[_me.id] ?? 0};
    _unread = now;
    _chats = chats;
    _watchStories(chats);
    _ringGroupCalls(chats);
    if (before == null) {
      _loadSuggestions(chats);
    } else if (now.entries.any((e) => e.value > (before[e.key] ?? 0))) {
      Sounds.instance.receive();
    }
    return chats;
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
        callerName: chat.nameOf(call.startedBy).split(' ').first,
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
      final name = c.names[userId];
      if (name != null) return name;
    }
    return 'Someone';
  }

  void _newStory() {
    Navigator.of(context).push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => NewStoryScreen(service: widget.service, chats: _chats),
    ));
  }

  void _openStory(List<List<Story>> people, int start) {
    Navigator.of(context).push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => StoryViewer(
        service: widget.service,
        people: [
          for (final stories in people)
            StoryPerson(
              name: stories.first.ownerId == _me.id
                  ? _me.name
                  : _nameOf(stories.first.ownerId),
              stories: stories,
            ),
        ],
        start: start,
        onReply: _replyToStory,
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

  Future<void> _togglePin(Conversation chat) async {
    final pinned = chat.pinnedBy.contains(_me.id);
    final choice = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: EmojiText(chat.titleFor(_me.id)),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, true),
            child: Text(pinned ? 'Unpin chat' : 'Pin to the top'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (choice != true) return;
    try {
      await widget.service.setPinned(chat.id, !pinned);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Future<void> _loadSuggestions(List<Conversation> chats) async {
    try {
      final people = await widget.service.suggestedPeople(chats);
      if (mounted) setState(() => _suggestions = people);
    } catch (_) {
      // Suggestions are an extra, so everything works without them.
    }
  }

  /// Opens the chat of a notification. A call that is still ringing then
  /// shows on top by itself, like any other call.
  void _openTapped() {
    final tap = Push.instance.tapped.value;
    if (tap == null || !mounted) return;
    Push.instance.tapped.value = null;
    // Never covers a call that is ringing or going on.
    if (tap.to != _me.id || (widget.service.calls?.busy ?? false)) return;
    Route<void>? top;
    Navigator.of(context).popUntil((route) {
      top = route;
      return true; // Only looks: nothing is closed.
    });
    if (top?.settings.name != 'chat/${tap.conversationId}') {
      _open(tap.conversationId);
    }
  }

  void _open(String conversationId) {
    Navigator.of(context).push(CupertinoPageRoute<void>(
      settings: RouteSettings(name: 'chat/$conversationId'),
      builder: (_) =>
          ChatScreen(service: widget.service, conversationId: conversationId),
    ));
  }

  Future<void> _newChat() async {
    final id = await Navigator.of(context).push(CupertinoPageRoute<String>(
      fullscreenDialog: true,
      builder: (_) => NewChatScreen(
        service: widget.service,
        suggested: _suggestions.map((s) => s.user).toList(),
      ),
    ));
    if (id != null && mounted) _open(id);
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

  Future<void> _account() async {
    final soundsOn = Sounds.instance.isOn;
    final choice = await showCupertinoModalPopup<String>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: EmojiText(_me.name),
        message: Text('@${_me.username}'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, 'profile'),
            child: const Text('Edit profile'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, 'privacy'),
            child: const Text('Privacy and account'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, 'dark'),
            child: const Text('Dark mode'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, 'sounds'),
            child: Text(soundsOn ? 'Turn sounds off' : 'Turn sounds on'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(sheet, 'signOut'),
            child: const Text('Sign out'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (choice == 'profile' && mounted) {
      await Navigator.of(context).push(CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => EditProfileScreen(service: widget.service),
      ));
      if (mounted) setState(() {});
    }
    if (choice == 'dark' && mounted) await _chooseAppearance();
    if (choice == 'privacy' && mounted) {
      await Navigator.of(context).push(CupertinoPageRoute<void>(
          builder: (_) => PrivacyScreen(service: widget.service)));
    }
    if (choice == 'sounds') await Sounds.instance.setOn(!soundsOn);
    if (choice == 'signOut') await widget.service.signOut();
  }

  List<Conversation> _visible(List<Conversation> all) {
    final q = _filter.trim().toLowerCase();
    final shown = all.where((c) {
      // A one-to-one chat appears once it has a first message.
      if (!c.isGroup && c.lastText.isEmpty) return false;
      return q.isEmpty ||
          c.titleFor(_me.id).toLowerCase().contains(q) ||
          c.lastText.toLowerCase().contains(q);
    }).toList();
    bool pinned(Conversation c) => c.pinnedBy.contains(_me.id);
    return [...shown.where(pinned), ...shown.where((c) => !pinned(c))];
  }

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
                    child: Text('Chats',
                        style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w700,
                            color: colors.text)),
                  ),
                  IconButton(
                    tooltip: 'New chat',
                    onPressed: _newChat,
                    icon: const Icon(CupertinoIcons.square_pencil,
                        color: AppColors.accent, size: 27),
                  ),
                  IconButton(
                    tooltip: 'Account',
                    onPressed: _account,
                    icon: Avatar(name: _me.name, size: 32, userId: _me.id),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: CupertinoSearchTextField(
                onChanged: (value) => setState(() => _filter = value),
                backgroundColor: colors.field,
                style: TextStyle(color: colors.text, fontSize: 17),
              ),
            ),
            if (_filter.isEmpty)
              StoryRow(
                me: _me,
                stories: _stories
                    .where((s) =>
                        !widget.service.blocked.value.containsKey(s.ownerId))
                    .toList(),
                nameOf: _nameOf,
                onAdd: _newStory,
                onOpen: _openStory,
              ),
            Expanded(
              child: PullToRefresh(
                onRefresh: _reload,
                child: StreamBuilder<List<Conversation>>(
                  stream: _stream,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return _notice(colors, 'Could not load your chats.');
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CupertinoActivityIndicator());
                    }
                    final chats = _visible(snapshot.data!);
                    if (chats.isEmpty) {
                      return _notice(
                          colors,
                          _filter.isEmpty
                              ? 'No chats yet. Tap the pencil to start one.'
                              : 'No results for “$_filter”.');
                    }
                    return ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: chats.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, indent: 88, color: colors.divider),
                      itemBuilder: (_, i) => _tile(colors, chats[i]),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Scrolls, so that swiping down works here too.
  Widget _notice(AppColors colors, String text) => CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(text,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.secondary, fontSize: 16)),
              ),
            ),
          ),
        ],
      );

  Widget _tile(AppColors colors, Conversation c) {
    final title = c.titleFor(_me.id);
    final unread = c.unread[_me.id] ?? 0;
    final typing = c.typingNow(_me.id).isNotEmpty;

    var preview = c.lastText.isEmpty ? 'New group' : c.lastText;
    if (c.lastText.isNotEmpty) {
      if (c.lastSenderId == _me.id) {
        preview = 'You: $preview';
      } else if (c.isGroup) {
        preview = '${c.nameOf(c.lastSenderId).split(' ').first}: $preview';
      }
    }

    return InkWell(
      onTap: () => _open(c.id),
      onLongPress: () => _togglePin(c),
      onSecondaryTap: () => _togglePin(c),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 16, 10),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              child: unread == 0
                  ? null
                  : const Icon(Icons.circle,
                      size: 11,
                      color: AppColors.accent,
                      semanticLabel: 'Unread'),
            ),
            Avatar.chat(c, _me.id, size: 54),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: EmojiText(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: colors.text)),
                      ),
                      const SizedBox(width: 8),
                      if (c.pinnedBy.contains(_me.id))
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Icon(CupertinoIcons.pin_fill,
                              size: 14,
                              color: colors.secondary,
                              semanticLabel: 'Pinned'),
                        ),
                      Text(listTime(c.updatedAt),
                          style:
                              TextStyle(fontSize: 14, color: colors.secondary)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  EmojiText(
                    typing ? 'typing…' : preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      color: typing
                          ? AppColors.accent
                          : unread > 0
                              ? colors.text
                              : colors.secondary,
                      fontWeight:
                          unread > 0 ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
