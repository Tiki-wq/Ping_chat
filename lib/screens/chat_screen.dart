import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../chat_themes.dart';
import '../models.dart';
import '../nicknames.dart';
import '../services/chat_service.dart';
import '../services/screen_watch.dart';
import '../sounds.dart';
import '../theme.dart';
import '../truth_or_dare.dart';
import '../wallpapers.dart';
import '../time_format.dart';
import '../voice_player.dart';
import '../widgets/avatar.dart';
import '../widgets/composer.dart';
import '../widgets/emoji_text.dart';
import '../widgets/game_bubble.dart';
import '../widgets/message_actions.dart';
import '../widgets/message_bubble.dart';
import '../widgets/pop_in.dart';
import '../widgets/safety.dart';
import '../widgets/swipe_to_reply.dart';
import '../widgets/typing_dots.dart';
import 'chat_info_screen.dart';
import 'group_call_screen.dart';
import 'once_viewer.dart';
import 'place_call.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.service,
    required this.conversationId,
  });

  final ChatService service;
  final String conversationId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  static const _pageSize = 40;

  late final String _myId = widget.service.me!.id;
  final _scroll = ScrollController();
  final _focus = FocusNode();

  StreamSubscription<Conversation?>? _conversationSub;
  StreamSubscription<List<Message>>? _messagesSub;
  Timer? _refresh;

  Conversation? _conversation;
  List<Message>? _messages;
  Message? _replyTo;
  Message? _editing;

  StreamSubscription<Presence?>? _presenceSub;
  StreamSubscription<void>? _shotsSub;

  /// A photo from this chat covers the screen.
  bool _viewingPhoto = false;
  bool _viewingOnce = false;
  Presence? _presence;

  /// When each new message arrived here, so only those play the animation.
  final Map<String, DateTime> _arrived = {};
  int _limit = _pageSize;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_loadOlder);
    widget.service.blocked.addListener(_redraw);
    Nicknames.instance.addListener(_redraw);
    Wallpapers.instance.addListener(_redraw);
    _conversationSub = widget.service
        .conversation(widget.conversationId)
        .listen((conversation) {
      setState(() => _conversation = conversation);
      if (conversation != null) _watchPresence(conversation);
      _markRead();
    }, onError: _onError);
    _listenToMessages();
    _shotsSub = ScreenWatch.instance.shots
        .listen((_) => _screenshot(), onError: (Object _) {});
    // Hides typing dots that got too old, a call that is over, and messages
    // whose time is up.
    _refresh = Timer.periodic(const Duration(seconds: 3), (_) {
      final chat = _conversation;
      final expired = _messages?.where((m) => m.isExpired).toList() ?? const [];
      if ((chat?.typing.isNotEmpty ?? false) ||
          chat?.call != null ||
          _presence != null ||
          expired.isNotEmpty) {
        setState(() {});
      }
      _clear(expired);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    VoicePlayer.instance.stop();
    _presenceSub?.cancel();
    _shotsSub?.cancel();
    widget.service.blocked.removeListener(_redraw);
    Nicknames.instance.removeListener(_redraw);
    Wallpapers.instance.removeListener(_redraw);
    _conversationSub?.cancel();
    _messagesSub?.cancel();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _markRead();
  }

  void _watchPresence(Conversation chat) {
    if (_presenceSub != null ||
        chat.isGroup ||
        widget.service.me!.hidesSeen ||
        !chat.spoke.contains(chat.othersThan(_myId).first)) {
      return;
    }
    _presenceSub = widget.service.presence(chat.othersThan(_myId).first).listen(
        (value) => setState(() => _presence = value), onError: (Object _) {
      if (mounted) setState(() => _presence = null);
    });
  }

  String? get _seen => _presence == null ? null : seenText(_presence!);

  void _onError(Object error) {
    if (mounted) setState(() => _failed = true);
  }

  void _listenToMessages() {
    _messagesSub?.cancel();
    _messagesSub = widget.service
        .messages(widget.conversationId, limit: _limit)
        .listen(_onMessages, onError: _onError);
  }

  void _onMessages(List<Message> messages) {
    final before = _messages;
    if (before != null) {
      final known = {for (final m in before) m.id};
      // Newest first, so stop at the first message we already had. Older
      // messages loaded by scrolling up come after it.
      for (final m in messages.takeWhile((m) => !known.contains(m.id))) {
        _arrived[m.id] = DateTime.now();
      }
    }
    setState(() => _messages = messages);
    _clear(messages.where((m) => m.isExpired && !m.pending).toList());
  }

  void _clear(List<Message> expired) {
    if (expired.isEmpty) return;
    widget.service.clearExpired(widget.conversationId, expired).ignore();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  void _loadOlder() {
    final loaded = _messages?.length ?? 0;
    if (loaded < _limit || _scroll.position.extentAfter > 400) return;
    _limit += _pageSize;
    _listenToMessages();
  }

  /// Only counts as read while the app is actually on screen.
  void _markRead() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    if ((_conversation?.unread[_myId] ?? 0) == 0) return;
    _run(widget.service.markRead(widget.conversationId), quiet: true);
  }

  Future<void> _run(Future<void> work, {bool quiet = false}) async {
    try {
      await work;
    } catch (_) {
      if (quiet || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  void _send(Draft draft) {
    final conversation = _conversation;
    if (conversation == null) return;
    final editing = _editing;
    if (editing != null) {
      setState(() => _editing = null);
      if (draft.text != editing.text) {
        _run(widget.service.editMessage(conversation, editing, draft.text,
            isLatest: _messages?.firstOrNull?.id == editing.id));
      }
      return;
    }
    Sounds.instance.send();
    // Not awaited: when offline, Firestore keeps it and sends it later.
    _run(widget.service.sendMessage(
        conversation,
        Draft(
          text: draft.text,
          image: draft.image,
          sticker: draft.sticker,
          gif: draft.gif,
          voice: draft.voice,
          isOnce: draft.isOnce,
          game: draft.game,
          replyTo: _replyTo,
        )));
    setState(() => _replyTo = null);
    if (_scroll.hasClients) {
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  void _call({required bool video}) {
    final conversation = _conversation;
    final calls = widget.service.calls;
    if (conversation == null || calls == null || calls.busy) return;
    VoicePlayer.instance.stop();
    if (conversation.isGroup) {
      _focus.unfocus();
      openGroupCall(context, widget.service, conversation, video: video);
      return;
    }
    _focus.unfocus();
    placeCall(context, widget.service, conversation, video: video);
  }

  /// The menu takes the focus back while it closes, so wait for that.
  void _focusSoon() {
    Future<void>.delayed(const Duration(milliseconds: 320), () {
      if (mounted) _focus.requestFocus();
    });
  }

  void _edit(Message message) {
    setState(() {
      _replyTo = null;
      _editing = message;
    });
    _focusSoon();
  }

  void _reply(Message message) {
    setState(() {
      _editing = null;
      _replyTo = message;
    });
    _focusSoon();
  }

  Uint8List? get _wallpaper => Wallpapers.instance.find(widget.conversationId);

  /// Small grey text gets a background when it stands on a photo.
  Widget _onWall(AppColors colors, Widget text) => _wallpaper == null
      ? text
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: colors.background.withAlpha(220),
            borderRadius: BorderRadius.circular(11),
          ),
          child: text,
        );

  /// Answers a "Truth or dare?" card with a random question.
  void _pick(Message card, GameStep step) {
    final used = {
      for (final m in _messages ?? const <Message>[])
        if (m.game != null) m.text,
    };
    _send(Draft(
        text: nextQuestion(step, used),
        game: GameCard(step, answers: card.id)));
  }

  GameActions _gameActions(List<Message> messages, Message message) {
    final card = message.game;
    if (card == null) return const GameActions();
    final isMine = message.senderId == _myId;
    if (card.step == GameStep.ask) {
      final picks = {
        for (final m in messages)
          if (m.game?.answers == message.id) m.senderId: m.game!.name,
      };
      if (!isMine && !picks.containsKey(_myId)) {
        return GameActions(
          status: '${_nameOf(message.senderId)} is asking. Pick one.',
          onPick: (step) => _pick(message, step),
        );
      }
      return GameActions(
        status: picks.isEmpty
            ? 'Waiting for ${_conversation!.isGroup ? 'someone' : _nameOf(_conversation!.othersThan(_myId).first)} to pick…'
            : [
                for (final p in picks.entries)
                  '${_nameOf(p.key)} picked ${p.value.toLowerCase()}.'
              ].join('\n'),
      );
    }
    // Only the newest card has buttons, so old rounds stay tidy.
    final newest = messages.firstWhere((m) => m.game != null && !m.unsent);
    if (!isMine || newest.id != message.id) return const GameActions();
    final others = _conversation!.othersThan(_myId);
    return GameActions(
      onAnswer: () => _reply(message),
      askBack: _conversation!.isGroup || others.isEmpty
          ? 'Ask the group next'
          : 'Ask ${_nameOf(others.first)} next',
      onAskBack: () => _send(
          const Draft(text: 'Truth or dare?', game: GameCard(GameStep.ask))),
    );
  }

  String _nameOf(String userId) =>
      userId == _myId ? 'You' : _conversation?.shortNameOf(userId) ?? '';

  void _showActions(Message message, bool isLatest,
      {required Rect place, required Widget bubble}) {
    showMessageActions(
      context,
      message: message,
      place: place,
      bubble: bubble,
      myId: _myId,
      onReply: () => _reply(message),
      onReact: (emoji) =>
          _run(widget.service.react(widget.conversationId, message, emoji)),
      onUnsend: () => _run(widget.service
          .unsend(widget.conversationId, message, isLatest: isLatest)),
      onEdit: message.senderId == _myId && message.canEdit
          ? () => _edit(message)
          : null,
      onReport: message.senderId == _myId
          ? null
          : () => askToReport(
                context,
                widget.service,
                user: AppUser(
                    id: message.senderId,
                    name: _conversation!.nameOf(message.senderId),
                    username: ''),
                conversationId: widget.conversationId,
                message: message,
              ),
    );
  }

  /// Tells everyone in the chat about a screenshot of it.
  void _screenshot() {
    final chat = _conversation;
    final onTop = ModalRoute.of(context)?.isCurrent ?? false;
    if (chat == null || !(onTop || _viewingPhoto || _viewingOnce)) return;
    _run(
        widget.service.sendMessage(
            chat,
            Draft.notice(_viewingOnce
                ? 'tried to screenshot a view once photo'
                : 'took a screenshot of this chat')),
        quiet: true);
  }

  bool _openingOnce = false;

  Future<void> _openOnce(Message message) async {
    if (_openingOnce) return;
    _openingOnce = true;
    try {
      final photo = await widget.service.openOnce(_conversation!, message);
      if (!mounted) return;
      _viewingOnce = true;
      await Navigator.of(context).push(CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => OnceViewer(photo: photo),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is ChatException
              ? e.message
              : 'Could not open the photo. Please try again.')));
    } finally {
      _viewingOnce = false;
      _openingOnce = false;
    }
  }

  Future<void> _viewImage(Uint8List bytes) async {
    _viewingPhoto = true;
    await Navigator.of(context).push(CupertinoPageRoute<void>(
      fullscreenDialog: true,
      builder: (page) => Scaffold(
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
    _viewingPhoto = false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final conversation = _conversation;
    final typing = conversation?.typingNow(_myId) ?? const <String>[];
    final otherId = conversation == null || conversation.isGroup
        ? null
        : conversation.othersThan(_myId).first;
    final blockedName = widget.service.blocked.value[otherId];

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: _seen == null ? 78 : 94,
        centerTitle: true,
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: colors.divider)),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(CupertinoIcons.back,
              color: AppColors.accent, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          if (conversation != null &&
              blockedName == null &&
              widget.service.calls != null) ...[
            IconButton(
              tooltip: 'Voice call',
              onPressed: () => _call(video: false),
              icon: const Icon(CupertinoIcons.phone,
                  color: AppColors.accent, size: 25),
            ),
            IconButton(
              tooltip: 'Video call',
              onPressed: () => _call(video: true),
              icon: const Icon(CupertinoIcons.video_camera,
                  color: AppColors.accent, size: 31),
            ),
          ],
        ],
        title: conversation == null
            ? null
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openInfo(conversation),
                child: Semantics(
                  button: true,
                  hint: 'Opens chat settings',
                  child: Column(
                    children: [
                      Avatar.chat(conversation, _myId, size: 42),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (conversation.vanishAfter != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Icon(CupertinoIcons.timer,
                                  size: 13,
                                  color: colors.secondary,
                                  semanticLabel: 'Disappearing messages on'),
                            ),
                          Flexible(
                            child: Text(
                              conversation.titleFor(_myId),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: colors.text),
                            ),
                          ),
                          Icon(CupertinoIcons.chevron_right,
                              size: 11, color: colors.secondary),
                        ],
                      ),
                      if (_seen != null)
                        Text(_seen!,
                            style: TextStyle(
                                fontSize: 12, color: colors.secondary)),
                    ],
                  ),
                ),
              ),
      ),
      body: Column(
        children: [
          if (conversation != null &&
              conversation.isGroup &&
              (conversation.call?.isLive ?? false) &&
              widget.service.calls != null)
            _callBanner(conversation, conversation.call!),
          Expanded(
            child: ChatWallpaper(
              theme: ChatTheme.byId(conversation?.themeId ?? ''),
              photo: _wallpaper,
              child: _body(colors),
            ),
          ),
          if (typing.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
              child: Row(
                children: [
                  const TypingDots(),
                  if (conversation!.isGroup) ...[
                    const SizedBox(width: 8),
                    Text(typing.map(_nameOf).join(', '),
                        style:
                            TextStyle(fontSize: 13, color: colors.secondary)),
                  ],
                ],
              ),
            ),
          if (blockedName != null)
            _blockedBar(colors, otherId!, blockedName)
          else
            Composer(
              focusNode: _focus,
              onSend: _send,
              onTyping: (value) => _run(
                  widget.service.setTyping(widget.conversationId, value),
                  quiet: true),
              replyName: _replyTo == null ? null : _nameOf(_replyTo!.senderId),
              replyText: _replyTo?.preview,
              onCancelReply: () => setState(() => _replyTo = null),
              editing: _editing,
              onCancelEdit: () => setState(() => _editing = null),
            ),
        ],
      ),
    );
  }

  Future<void> _openInfo(Conversation chat) async {
    final left = await Navigator.of(context).push(CupertinoPageRoute<bool>(
      builder: (_) =>
          ChatInfoScreen(service: widget.service, conversation: chat),
    ));
    // After leaving a group there is nothing to come back to.
    if (left == true && mounted) Navigator.of(context).pop();
  }

  Widget _blockedBar(AppColors colors, String id, String name) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Text('You blocked $name.',
                    style: TextStyle(fontSize: 16, color: colors.secondary)),
              ),
              TextButton(
                onPressed: () => _run(widget.service.unblock(id)),
                child: const Text('Unblock', style: TextStyle(fontSize: 16)),
              ),
            ],
          ),
        ),
      );

  Widget _callBanner(Conversation chat, GroupCallInfo call) => Material(
        color: const Color(0xFF17803F),
        child: InkWell(
          onTap: () => _call(video: call.video),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(
                    call.video
                        ? CupertinoIcons.video_camera_solid
                        : CupertinoIcons.phone_fill,
                    color: Colors.white,
                    size: 21),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Group call going on',
                      style: TextStyle(color: Colors.white, fontSize: 16)),
                ),
                const Text('Join',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );

  Widget _body(AppColors colors) {
    final messages = _messages?.where((m) => !m.isExpired).toList();
    if (_failed) {
      return Center(
        child: Text('You can’t open this chat any more.',
            style: TextStyle(color: colors.secondary)),
      );
    }
    if (messages == null || _conversation == null) {
      return const Center(child: CupertinoActivityIndicator());
    }
    if (messages.isEmpty) {
      return Center(
        child: _onWall(
            colors,
            EmojiText('Say hello 👋',
                style: TextStyle(color: colors.secondary, fontSize: 16))),
      );
    }
    final lastMine =
        messages.indexWhere((m) => m.senderId == _myId && !m.isNotice);
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.symmetric(vertical: 10),
      itemCount: messages.length,
      findChildIndexCallback: (key) {
        final id = (key as ValueKey<String>).value;
        final i = messages.indexWhere((m) => m.id == id);
        return i < 0 ? null : i;
      },
      itemBuilder: (_, i) => KeyedSubtree(
        key: ValueKey<String>(messages[i].id),
        child: _row(colors, messages, i, showStatus: i == lastMine),
      ),
    );
  }

  Widget _bubble(List<Message> messages, int i,
      {required bool isMine, required bool showTail}) {
    final message = messages[i];
    MessageBubble bubble({VoidCallback? onHold}) => MessageBubble(
          message: message,
          isMine: isMine,
          showTail: showTail,
          theme: ChatTheme.byId(_conversation!.themeId),
          loadVoice: () =>
              widget.service.loadVoice(widget.conversationId, message),
          replyName: message.replySenderId == null
              ? null
              : _nameOf(message.replySenderId!),
          isGroup: _conversation!.isGroup,
          game: _gameActions(messages, message),
          openedByMe: message.openedBy.contains(_myId),
          onOpenOnce:
              !message.isOnce || isMine || message.openedBy.contains(_myId)
                  ? null
                  : () => _openOnce(message),
          onLongPress: onHold,
          onImageTap:
              message.image == null ? null : () => _viewImage(message.image!),
        );
    // The context of the bubble itself, to know where it is on the screen.
    return Builder(
      builder: (context) => bubble(
        onHold: message.unsent
            ? null
            : () {
                final box = context.findRenderObject()! as RenderBox;
                _showActions(message, i == 0,
                    place: box.localToGlobal(Offset.zero) & box.size,
                    bubble: bubble());
              },
      ),
    );
  }

  bool _farApart(Message newer, Message older) =>
      newer.sentAt.difference(older.sentAt) > const Duration(hours: 1);

  Widget _row(AppColors colors, List<Message> messages, int i,
      {required bool showStatus}) {
    final message = messages[i];
    final older = i + 1 < messages.length ? messages[i + 1] : null;
    final newer = i > 0 ? messages[i - 1] : null;
    final isMine = message.senderId == _myId;
    final isGroup = _conversation!.isGroup;

    final showTime = older == null || _farApart(message, older);
    if (message.isNotice) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        child: Center(
          child: _onWall(
              colors,
              Text('${_nameOf(message.senderId)} ${message.text}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: colors.secondary))),
        ),
      );
    }
    final startsRun =
        showTime || older.senderId != message.senderId || older.isNotice;
    final endsRun = newer == null ||
        newer.senderId != message.senderId ||
        newer.isNotice ||
        _farApart(newer, message);
    final arrived = _arrived[message.id];
    final isNew = arrived != null &&
        DateTime.now().difference(arrived) < const Duration(seconds: 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTime)
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Center(
              child: _onWall(
                colors,
                Text(
                  '${dayLabel(message.sentAt)} ${clock(message.sentAt)}',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.secondary),
                ),
              ),
            ),
          ),
        if (isGroup && !isMine && startsRun)
          Padding(
            padding: const EdgeInsets.fromLTRB(60, 6, 16, 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _onWall(
                  colors,
                  Text(_conversation!.nameOf(message.senderId),
                      style: TextStyle(fontSize: 12, color: colors.secondary))),
            ),
          ),
        SwipeToReply(
          onReply: message.unsent ? null : () => _reply(message),
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 1, 10, endsRun ? 7 : 1),
            child: Row(
              mainAxisAlignment:
                  isMine ? MainAxisAlignment.end : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (isGroup && !isMine)
                  SizedBox(
                    width: 32,
                    child: endsRun
                        ? Avatar(
                            name: _conversation!.nameOf(message.senderId),
                            size: 28,
                            userId: message.senderId)
                        : null,
                  ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.74),
                  child: PopIn(
                    animate: isNew,
                    alignment:
                        isMine ? Alignment.bottomRight : Alignment.bottomLeft,
                    child:
                        _bubble(messages, i, isMine: isMine, showTail: endsRun),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (showStatus && !message.unsent)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 18, 6),
            child: Align(
              alignment: Alignment.centerRight,
              child: _onWall(
                colors,
                Text(
                  _status(message),
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.secondary),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _status(Message message) {
    if (message.pending) return 'Sending…';
    final conversation = _conversation!;
    final readers = conversation.othersThan(_myId).where((id) {
      final at = conversation.lastRead[id];
      return at != null && !at.isBefore(message.sentAt);
    }).toList();
    if (readers.isEmpty) return 'Sent';
    if (conversation.isGroup) return 'Read by ${readers.length}';
    return 'Read ${clock(conversation.lastRead[readers.first]!)}';
  }
}
