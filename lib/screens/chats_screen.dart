import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../alerts.dart';
import '../drafts.dart';
import '../hidden_chats.dart';
import '../models.dart';
import '../nicknames.dart';
import '../ongoing_call.dart';
import '../people.dart';
import '../services/call_service.dart';
import '../services/chat_service.dart';
import '../services/push.dart';
import '../seen_stories.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../time_format.dart';
import '../widgets/add_to_home.dart';
import '../widgets/avatar.dart';
import '../widgets/confirm_email.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/pull_to_refresh.dart';
import '../widgets/story_row.dart';
import 'call_screen.dart';
import 'chat_screen.dart';
import 'group_call_screen.dart';
import 'new_chat_screen.dart';
import 'pin_screen.dart';
import 'profile_screen.dart';
import 'story_screens.dart';

/// Which chats the list shows.
enum _Show {
  all('All'),
  unread('Unread'),
  groups('Groups'),
  archived('Archived');

  const _Show(this.label);

  final String label;
}

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.service, required this.chats});

  final ChatService service;

  /// Kept up to date for the other tabs.
  final ValueNotifier<List<Conversation>> chats;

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
  _Show _show = _Show.all;

  /// Only the first list plays the entrance animation.
  bool _entered = false;
  Map<String, int>? _unread;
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
    widget.service.hidden.addListener(_hiddenChanged);
    Nicknames.instance.addListener(_hiddenChanged);
    widget.service.friends.addListener(_friendsChanged);
    _setOnline(true);
    _online = Timer.periodic(const Duration(minutes: 2), (_) {
      if (_isVisible) _setOnline(true);
    });
    _callsSub =
        widget.service.calls?.incoming().listen(_ring, onError: (Object _) {});
    Push.instance.tapped.addListener(_openTapped);
    OngoingCall.instance.addListener(_openTapped);
    Drafts.instance.addListener(_redraw);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openTapped());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Push.instance.tapped.removeListener(_openTapped);
    OngoingCall.instance.removeListener(_openTapped);
    Drafts.instance.removeListener(_redraw);
    _typingOver?.cancel();
    widget.service.blocked.removeListener(_redraw);
    widget.service.hidden.removeListener(_hiddenChanged);
    Nicknames.instance.removeListener(_hiddenChanged);
    widget.service.friends.removeListener(_friendsChanged);
    _online?.cancel();
    _callsSub?.cancel();
    _storySub?.cancel();
    super.dispose();
  }

  Timer? _online;

  /// Redraws once "typing…" is too old to be true.
  Timer? _typingOver;
  bool _isVisible = true;
  DateTime _leftAt = DateTime.now();

  Future<void> _reload() {
    _storyPeople = null; // Follows the stories again too.
    _watchStories(_chats);
    // Their notes and photos may have changed.
    for (final id in {
      ...widget.service.friends.value.ids,
      ...widget.service.follows.value.following,
    }.take(60)) {
      People.instance.refresh(id).ignore();
    }
    return widget.service.refresh();
  }

  /// Friends share their stories with you too.
  void _friendsChanged() {
    if (mounted && _unread != null) _watchStories(_chats);
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  HiddenChats get _hidden => widget.service.hidden.value;

  /// Every chat that you did not hide.
  List<Conversation> get _shown => [
        for (final c in _chats)
          if (!_hidden.ids.contains(c.id)) c
      ];

  void _hiddenChanged() {
    if (!mounted) return;
    setState(() {});
    if (!_hidden.isLoaded) return;
    widget.chats.value = _shown;
    // Notifications use your own names, and never name a hidden chat.
    Push.instance
        .remember(names: Nicknames.instance.value, hidden: _hidden.ids);
    _openTapped();
  }

  /// Stories of people whose chat you hid would give them away.
  bool _showsStory(Story s) =>
      !widget.service.blocked.value.containsKey(s.ownerId) &&
      !_chats.any((c) =>
          !c.isGroup &&
          c.members.contains(s.ownerId) &&
          s.ownerId != _me.id &&
          _hidden.ids.contains(c.id));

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
    if (visible) _lockHidden();
    if (!visible) {
      _leftAt = DateTime.now();
    } else if (DateTime.now().difference(_leftAt) >
        const Duration(seconds: 30)) {
      // The connection may have died in the meantime. After a longer time,
      // stories and profiles may have changed too.
      final long =
          DateTime.now().difference(_leftAt) > const Duration(minutes: 15);
      (long ? _reload() : widget.service.refresh()).ignore();
    }
  }

  /// True while a hidden chat is open.
  bool _hiddenOpen = false;

  /// Closes a hidden chat if you were away for a minute.
  void _lockHidden() {
    if (!_hiddenOpen ||
        DateTime.now().difference(_leftAt) < const Duration(minutes: 1)) {
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _ring(Call call) {
    final calls = widget.service.calls;
    if (calls == null || !mounted) return;
    if (calls.busy) {
      calls.finish(call.id, 'declined').ignore();
      return;
    }
    calls.busy = true;
    if (Push.instance.state != PushState.on) {
      Alerts.instance.show(
          Nicknames.instance.value[call.callerId] ?? call.callerName,
          call.video ? 'Incoming video call' : 'Incoming voice call',
          tag: 'call');
    }
    OngoingCall.instance.show(IncomingCall(calls: calls, call: call));
  }

  /// Runs on every update of the chat list. This screen stays alive under an
  /// open chat, so it can play the sound for every new message.
  List<Conversation> _received(List<Conversation> chats) {
    final before = _unread;
    final now = {for (final c in chats) c.id: c.unread[_me.id] ?? 0};
    _unread = now;
    _chats = chats;
    // Not during a screen update.
    scheduleMicrotask(() {
      if (mounted && _hidden.isLoaded) widget.chats.value = _shown;
      _openTapped();
    });
    _typingOver?.cancel();
    if (chats.any((c) => c.typingNow(_me.id).isNotEmpty)) {
      _typingOver = Timer(const Duration(seconds: 11), _redraw);
    }
    _watchStories(chats);
    _ringGroupCalls(chats);
    if (before != null) {
      final fresh = chats.where((c) =>
          !_hidden.ids.contains(c.id) &&
          !c.mutedBy.contains(_me.id) &&
          !c.archivedBy.contains(_me.id) &&
          (now[c.id] ?? 0) > (before[c.id] ?? 0));
      if (fresh.isNotEmpty) Sounds.instance.receive();
      // Real notifications come from the server, so nothing shows twice.
      for (final c in Push.instance.state == PushState.on
          ? const <Conversation>[]
          : fresh) {
        Alerts.instance.show(c.titleFor(_me.id), c.lastText,
            tag: c.id,
            onOpen: () => Push.instance.tapped.value =
                PushTap(to: _me.id, conversationId: c.id));
      }
    }
    return chats;
  }

  /// Follows the stories of your friends and everyone who has written to you.
  void _watchStories(List<Conversation> chats) {
    final people = {
      ...widget.service.friends.value.ids,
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
      if (call.startedBy == _me.id ||
          chat.mutedBy.contains(_me.id) ||
          age > const Duration(seconds: 45)) {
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
    openGroupCall(context, widget.service, chat, video: call.video);
  }

  String _nameOf(String userId) {
    for (final c in _chats) {
      if (c.names.containsKey(userId)) return c.nameOf(userId);
    }
    // A friend you have not chatted with yet.
    return Nicknames.instance.value[userId] ??
        People.instance.find(userId)?.name ??
        'Someone';
  }

  Future<void> _editNote() async {
    final messenger = ScaffoldMessenger.of(context);
    final text = await askForText(context,
        title: 'Your note',
        value: _me.noteNow,
        maxLength: 60,
        message: 'A few words above your photo. Anyone on Ping can see it, '
            'and it goes away after a day.');
    if (text == null || text.trim() == _me.noteNow) return;
    try {
      await widget.service.setNote(text.trim());
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Could not save your note. Please try again.')));
    }
    _redraw();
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
    var chat = _chats
        .where((c) => !c.isGroup && c.members.contains(story.ownerId))
        .firstOrNull;
    if (chat == null) {
      // A friend you have not chatted with yet.
      final id = await widget.service.openConversation([
        AppUser(id: story.ownerId, name: _nameOf(story.ownerId), username: '')
      ]);
      chat = await widget.service.conversation(id).first;
    }
    // Shown above the reply like any quoted message.
    final quote = story.text.isEmpty
        ? 'Story: photo'
        : 'Story: ${story.text.characters.take(90)}';
    await widget.service.sendMessage(
        chat!,
        Draft(
          text: text,
          replyTo: Message(
              id: story.id,
              senderId: story.ownerId,
              sentAt: story.createdAt,
              text: quote),
        ));
  }

  Future<void> _chatMenu(Conversation chat) async {
    final pinned = chat.pinnedBy.contains(_me.id);
    final muted = chat.mutedBy.contains(_me.id);
    final archived = chat.archivedBy.contains(_me.id);
    final choice = await showPingMenu<String>(
      context,
      header: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Avatar.chat(chat, _me.id, size: 64),
      ),
      title: chat.titleFor(_me.id),
      items: [
        MenuItem('pin', pinned ? 'Unpin chat' : 'Pin to the top',
            pinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin),
        MenuItem('mute', muted ? 'Turn sounds on' : 'Mute',
            muted ? CupertinoIcons.bell : CupertinoIcons.bell_slash),
        MenuItem('archive', archived ? 'Move back to chats' : 'Archive',
            CupertinoIcons.archivebox),
        const MenuItem('hide', 'Hide with a PIN', CupertinoIcons.eye_slash),
        if ((chat.unread[_me.id] ?? 0) > 0)
          const MenuItem(
              'read', 'Mark as read', CupertinoIcons.checkmark_circle),
      ],
    );
    if (choice == null || !mounted) return;
    final service = widget.service;
    if (choice == 'hide' && !service.hidden.value.hasPin) {
      if (!await unlockHidden(context, service) || !mounted) return;
    }
    try {
      switch (choice) {
        case 'pin':
          await service.setPinned(chat.id, !pinned);
        case 'mute':
          await service.setMuted(chat.id, !muted);
        case 'archive':
          await service.setArchived(chat.id, !archived);
        case 'hide':
          await service.setChatHidden(chat.id, true);
          if (!mounted) return;
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(const SnackBar(
                content:
                    Text('Chat hidden. Find it in Me, under Hidden chats.')));
        case 'read':
          await service.markRead(chat.id);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  /// Opens the chat of a notification. A call that is still ringing then
  /// shows on top by itself, like any other call.
  void _openTapped() {
    final tap = Push.instance.tapped.value;
    if (tap == null || !mounted || !_hidden.isLoaded) return;
    if (_unread == null) return; // The chats are still loading.
    if (tap.to != _me.id) {
      Push.instance.tapped.value = null;
      return;
    }
    // A call goes to its small window. One that still rings stays in front.
    if ((widget.service.calls?.busy ?? false) &&
        !OngoingCall.instance.shrink()) {
      return; // Opens when that call is answered or over.
    }
    Push.instance.tapped.value = null;
    Route<void>? top;
    Navigator.of(context).popUntil((route) {
      top = route;
      return true; // Only looks: nothing is closed.
    });
    if (top?.settings.name != 'chat/${tap.conversationId}') {
      _open(tap.conversationId);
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
      settings: RouteSettings(name: 'chat/$conversationId'),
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
        // Only read when this page opens, because every person counts.
        suggest: () => widget.service.suggestedPeople(_chats),
      ),
    ));
    if (id != null && mounted) _open(id);
  }

  List<Conversation> _visible(List<Conversation> all) {
    final q = _filter.trim().toLowerCase();
    final shown = all.where((c) {
      if (_hidden.ids.contains(c.id)) return false;
      // A one-to-one chat appears once it has a first message.
      if (!c.isGroup && c.lastText.isEmpty) return false;
      final archived = c.archivedBy.contains(_me.id);
      if (q.isEmpty) {
        final fits = switch (_show) {
          _Show.all => !archived,
          _Show.unread => !archived && (c.unread[_me.id] ?? 0) > 0,
          _Show.groups => !archived && c.isGroup,
          _Show.archived => archived,
        };
        if (!fits) return false;
      }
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
                    icon: Icon(CupertinoIcons.square_pencil,
                        color: colors.tint, size: 27),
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
              ConfirmEmailStrip(
                  service: widget.service, child: const SetupStrip()),
            if (_filter.isEmpty)
              StoryRow(
                me: _me,
                stories: _stories.where(_showsStory).toList(),
                nameOf: _nameOf,
                onAdd: _newStory,
                onOpen: _openStory,
                people: {
                  ...widget.service.friends.value.ids,
                  ...widget.service.follows.value.following,
                }
                    .difference(widget.service.blocked.value.keys.toSet())
                    .where((id) => !_hidden.hidesChatWith(id, _me.id))
                    .toSet(),
                onNote: _editNote,
                onProfile: (id) => openProfile(
                    context,
                    widget.service,
                    People.instance.find(id) ??
                        AppUser(id: id, name: _nameOf(id), username: '')),
              ),
            if (_filter.isEmpty) _chips(colors),
            Expanded(
              child: PullToRefresh(
                onRefresh: _reload,
                child: StreamBuilder<List<Conversation>>(
                  stream: _stream,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return _notice(colors, 'Could not load your chats.');
                    }
                    if (!snapshot.hasData || !_hidden.isLoaded) {
                      return const Center(child: CupertinoActivityIndicator());
                    }
                    final chats = _visible(snapshot.data!);
                    if (chats.isEmpty) {
                      return _notice(
                          colors,
                          _filter.isNotEmpty
                              ? 'No results for “$_filter”.'
                              : switch (_show) {
                                  _Show.all =>
                                    'No chats yet. Tap the pencil to start one.',
                                  _Show.unread => 'You are all caught up.',
                                  _Show.groups => 'No groups yet.',
                                  _Show.archived =>
                                    'No archived chats. Press and hold a chat '
                                        'to archive it.',
                                });
                    }
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _entered = true;
                    });
                    return ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: chats.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, indent: 82, color: colors.divider),
                      itemBuilder: (_, i) => _entered
                          ? _tile(colors, chats[i])
                          : FadeSlideIn(
                              key: ValueKey(chats[i].id),
                              index: i,
                              child: _tile(colors, chats[i])),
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

  Widget _chips(AppColors colors) {
    final archivedUnread = _shown
        .where(
            (c) => c.archivedBy.contains(_me.id) && (c.unread[_me.id] ?? 0) > 0)
        .length;
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        children: [
          for (final show in _Show.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Pressable(
                selected: show == _show,
                onTap: () => setState(() => _show = show),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  decoration: BoxDecoration(
                    color: show == _show ? AppColors.accent : colors.field,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                      show == _Show.archived && archivedUnread > 0
                          ? '${show.label}  $archivedUnread'
                          : show.label,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: show == _show ? Colors.white : colors.text)),
                ),
              ),
            ),
        ],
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

    final draft = unread > 0 ? '' : Drafts.instance.of(c.id);

    var preview = c.lastText.isEmpty ? 'New group' : c.lastText;
    if (c.lastText.isNotEmpty) {
      if (c.lastSenderId == _me.id) {
        preview = 'You: $preview';
      } else if (c.isGroup) {
        preview = '${c.shortNameOf(c.lastSenderId)}: $preview';
      }
    }

    return InkWell(
      onTap: () => _open(c.id),
      onLongPress: () => _chatMenu(c),
      onSecondaryTap: () => _chatMenu(c),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          children: [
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
                      if (c.streakNow > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Semantics(
                            label: '${c.streakNow} day streak',
                            excludeSemantics: true,
                            child: EmojiText('🔥${c.streakNow}',
                                style: TextStyle(
                                    fontSize: 13.5, color: colors.text)),
                          ),
                        ),
                      if (c.mutedBy.contains(_me.id))
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Icon(CupertinoIcons.bell_slash_fill,
                              size: 14,
                              color: colors.secondary,
                              semanticLabel: 'Muted'),
                        ),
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
                  Row(
                    children: [
                      Expanded(
                        child: EmojiText(
                          typing
                              ? 'typing…'
                              : draft.isEmpty
                                  ? preview
                                  : 'Draft: $draft',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.3,
                            color: typing
                                ? colors.tint
                                : unread > 0
                                    ? colors.text
                                    : colors.secondary,
                            fontWeight:
                                unread > 0 ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (unread > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 10),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          constraints: const BoxConstraints(minWidth: 23),
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(unread > 99 ? '99+' : '$unread',
                              textAlign: TextAlign.center,
                              semanticsLabel: '$unread unread',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700)),
                        ),
                    ],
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
