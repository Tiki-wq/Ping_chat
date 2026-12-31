import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../chat_locks.dart';
import '../chat_themes.dart';
import '../models.dart';
import '../own_stickers.dart';
import '../nicknames.dart';
import '../drafts.dart';
import '../data_saver.dart';
import '../mentions.dart';
import '../scheduled.dart';
import '../translate.dart';
import '../widgets/games/play_card.dart';
import '../widgets/menu.dart';
import '../widgets/offline_bar.dart';
import '../widgets/event.dart';
import 'games_screen.dart';
import 'play_screen.dart';
import '../ongoing_call.dart';
import '../services/chat_service.dart';
import '../services/screen_watch.dart';
import '../sounds.dart';
import '../start_call.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../time_format.dart';
import '../truth_or_dare.dart';
import '../voice_player.dart';
import '../wallpapers.dart';
import '../widgets/avatar.dart';
import '../widgets/composer.dart';
import '../widgets/game_bubble.dart';
import '../widgets/message_actions.dart';
import '../widgets/message_bubble.dart';
import '../widgets/motion.dart';
import '../widgets/pin_pad.dart';
import '../widgets/pull_to_refresh.dart';
import '../widgets/pop_in.dart';
import '../widgets/safety.dart';
import '../widgets/swipe_to_reply.dart';
import '../widgets/typing_dots.dart';
import 'chat_info_screen.dart';
import 'forward_screen.dart';
import 'group_call_screen.dart';
import 'once_viewer.dart';
import 'profile_screen.dart';
import '../widgets/verified.dart';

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
  final _pageSize = DataSaver.instance.page;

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
  Presence? _presence;
  StreamSubscription<void>? _shotsSub;

  /// A photo from this chat covers the screen.
  bool _viewingPhoto = false;
  bool _viewingOnce = false;

  /// When each new message arrived here, so only those play the animation.
  final Map<String, DateTime> _arrived = {};
  late int _limit = _pageSize;
  bool _chatFailed = false;
  bool _messagesFailed = false;

  /// True after scrolling up a good way.
  bool _isFar = false;

  /// Messages that came in while you were up there.
  int _newBelow = 0;

  /// False while another page covers this chat.
  bool _isOnTop = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_loadOlder);
    _scroll.addListener(() {
      final far = _scroll.position.pixels > 500;
      if (far == _isFar) return;
      setState(() {
        _isFar = far;
        if (!far) _newBelow = 0;
      });
    });
    ChatLocks.instance.addListener(_lockChanged);
    ChatLocks.instance.start(widget.service);
    widget.service.blocked.addListener(_redraw);
    Nicknames.instance.addListener(_redraw);
    Wallpapers.instance.addListener(_redraw);
    _shotsSub = ScreenWatch.instance.shots
        .listen((_) => _screenshot(), onError: (Object _) {});
    OngoingCall.instance.addListener(_markRead);
    _conversationSub = widget.service
        .conversation(widget.conversationId)
        .listen((conversation) {
      setState(() {
        _conversation = conversation;
        _chatFailed = false;
      });
      if (conversation != null) _watchPresence(conversation);
      _markRead();
    }, onError: (Object _) {
      if (mounted) setState(() => _chatFailed = true);
    });
    _listenToMessages();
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
    _markOnLeaving();
    _refresh?.cancel();
    VoicePlayer.instance.stop();
    _presenceSub?.cancel();
    ChatLocks.instance.removeListener(_lockChanged);
    ChatLocks.instance.close(widget.conversationId);
    widget.service.blocked.removeListener(_redraw);
    Nicknames.instance.removeListener(_redraw);
    Wallpapers.instance.removeListener(_redraw);
    _shotsSub?.cancel();
    OngoingCall.instance.removeListener(_markRead);
    _conversationSub?.cancel();
    _messagesSub?.cancel();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasOnTop = _isOnTop;
    _isOnTop = ModalRoute.isCurrentOf(context) ?? true;
    // Not during a screen update.
    if (_isOnTop && !wasOnTop) scheduleMicrotask(_markRead);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _markRead();
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _markOnLeaving();
    }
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

  String? get _seen {
    final presence = _presence;
    if (presence == null) return null;
    if (presence.isOnline) return 'Online';
    final day = dayLabel(presence.at);
    // Short, because it stands beside the call buttons.
    return switch (day) {
      'Today' => 'Last seen ${clock(presence.at)}',
      'Yesterday' => 'Last seen yesterday',
      _ => 'Last seen $day',
    };
  }

  void _listenToMessages() {
    _messagesSub?.cancel();
    _messagesSub = widget.service
        .messages(widget.conversationId, limit: _limit)
        .listen(_onMessages, onError: (Object _) {
      if (mounted) setState(() => _messagesFailed = true);
    });
  }

  void _onMessages(List<Message> messages) {
    final before = _messages;
    if (before != null) {
      final known = {for (final m in before) m.id};
      // Newest first, so stop at the first message we already had. Older
      // messages loaded by scrolling up come after it.
      for (final m in messages.takeWhile((m) => !known.contains(m.id))) {
        _arrived[m.id] = DateTime.now();
        if (_isFar && m.senderId != _myId) _newBelow++;
      }
    }
    setState(() {
      _messages = messages;
      _messagesFailed = false;
    });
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

  bool get _covered =>
      !ChatLocks.instance.isReady ||
      ChatLocks.instance.needsPin(widget.conversationId);

  void _lockChanged() {
    if (!mounted) return;
    if (_covered) {
      _focus.unfocus();
      VoicePlayer.instance.stop();
      // Closes the chat's settings, search and photos too.
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent && route.isActive) {
        Navigator.of(context).popUntil((r) => r == route);
      }
    }
    setState(() {});
    _markRead();
  }

  /// Only counts as read while this chat is actually on screen.
  void _markRead() {
    final call = OngoingCall.instance;
    if (!mounted || _covered || !_isOnTop || (call.isActive && !call.isSmall))
      return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    if ((_conversation?.unread[_myId] ?? 0) == 0) return;
    // One at a time, and with a rest after a refusal. A refused change jumps
    // back, which would otherwise start the next try at once, without end.
    if (_marking || DateTime.now().isBefore(_markAgainAt)) return;
    // In a group, everybody's phone hears that you read something. With ten
    // people that is a hundred updates for one message, so not every time.
    final wait = _nextMark.difference(DateTime.now());
    if ((_conversation?.isGroup ?? false) && wait > Duration.zero) {
      _markLater ??= Timer(wait, () {
        _markLater = null;
        _markRead();
      });
      return;
    }
    _nextMark = DateTime.now().add(const Duration(seconds: 30));
    _marking = true;
    widget.service.markRead(widget.conversationId).then((_) {
      _marking = false;
      // Something may have arrived in the meantime.
      Timer(const Duration(seconds: 1), _markRead);
    }, onError: (Object _) {
      _marking = false;
      _markAgainAt = DateTime.now().add(const Duration(minutes: 1));
    });
  }

  /// Leaving the group, so what waited is saved now.
  void _markOnLeaving() {
    if (_markLater == null) return;
    _markLater!.cancel();
    _markLater = null;
    if ((_conversation?.unread[_myId] ?? 0) == 0) return;
    widget.service.markRead(widget.conversationId).ignore();
  }

  Timer? _markLater;
  DateTime _nextMark = DateTime(0);

  DateTime _typingAt = DateTime(0);

  void _typing(bool value) {
    final chat = _conversation;
    if (chat == null) return;
    if (chat.isGroup) {
      // Everybody in the group gets each of these. The dots go away by
      // themselves after ten seconds, so stopping needs no message.
      final again = DateTime.now().difference(_typingAt);
      if (!value ||
          chat.members.length > 8 ||
          again < const Duration(seconds: 8)) {
        return;
      }
      _typingAt = DateTime.now();
    }
    _run(widget.service.setTyping(widget.conversationId, value), quiet: true);
  }

  bool _marking = false;
  DateTime _markAgainAt = DateTime(0);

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
    _run(widget.service.sendMessage(conversation, draft.inReplyTo(_replyTo)));
    setState(() => _replyTo = null);
    if (_scroll.hasClients) {
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  void _call({required bool video}) {
    final conversation = _conversation;
    final calls = widget.service.calls;
    if (conversation == null || calls == null) return;
    if (calls.busy) {
      // Only one call at a time, so this shows the one you are in.
      OngoingCall.instance.expand();
      return;
    }
    VoicePlayer.instance.stop();
    if (conversation.isGroup) {
      _focus.unfocus();
      openGroupCall(context, widget.service, conversation, video: video);
      return;
    }
    _focus.unfocus();
    startCall(widget.service, conversation, video: video);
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

  bool get _hasPhoto =>
      Wallpapers.instance.of(widget.conversationId)?.photo != null;

  /// Small grey text gets a background when it stands on a photo.
  Widget _onWall(AppColors colors, Widget text) => !_hasPhoto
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
      place: place,
      bubble: bubble,
      message: message,
      myId: _myId,
      onReply: () => _reply(message),
      // The sound of a voice message is saved with the first one only.
      // A game stays in the chat it was started in.
      onForward: message.voice == null &&
              !message.isOnce &&
              message.game == null &&
              message.play == null
          ? () => _forward(message)
          : null,
      onSave: message.play == null && !message.isOnce && message.game == null
          ? () => _save(message)
          : null,
      onTranslate: message.text.isEmpty || message.game != null
          ? null
          : () => _translate(message),
      onKeepSticker: message.senderId != _myId &&
              message.image != null &&
              StickerLook.parse(message.sticker) != null
          ? () => _keepSticker(message)
          : null,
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

  Future<void> _keepSticker(Message message) async {
    final messenger = ScaffoldMessenger.of(context);
    final mine = OwnStickers.instance;
    String text;
    try {
      await mine.load();
      if (mine.isFull) {
        text = 'You have ${OwnStickers.most} stickers. Delete one first.';
      } else {
        await mine.add(StickerLook.parse(message.sticker)!, message.image!);
        text = 'Added to your stickers.';
      }
    } catch (_) {
      text = 'That did not go through. Please try again.';
    }
    messenger.showSnackBar(SnackBar(content: Text(text)));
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
    await showPhoto(context, bytes);
    _viewingPhoto = false;
  }

  Future<void> _save(Message message) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.service.saveMessage(_conversation!, message);
      messenger.showSnackBar(const SnackBar(
          content: Text('Saved. Find it under Me, Saved messages.')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Future<void> _translate(Message message) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(
        duration: Duration(seconds: 60), content: Text('Translating…')));
    final result = await toEnglish(message.text);
    messenger.clearSnackBars();
    if (!mounted) return;
    if (result == null) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Nothing to translate, or this device doesn’t know '
              'that language yet.')));
      return;
    }
    final (text, isRough) = result;
    await showPingSheet<void>(
      context,
      title: 'In English',
      message: isRough
          ? 'Word by word from Pidgin, so it is only a rough guess.'
          : 'Translated on this device. Nothing was sent anywhere.',
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 26),
        child: SelectableText(text,
            style: TextStyle(
                fontSize: 18, height: 1.4, color: AppColors.of(sheet).text)),
      ),
    );
  }

  Future<void> _schedule(String text, DateTime at) async {
    final messenger = ScaffoldMessenger.of(context);
    await ScheduledMessages.instance.add(widget.conversationId, text, at);
    messenger.showSnackBar(
        SnackBar(content: Text('It goes out on ${eventTime(at)}.')));
  }

  /// What is waiting to be sent here.
  Widget _scheduledBar(AppColors colors) => ListenableBuilder(
        listenable: ScheduledMessages.instance,
        builder: (context, _) {
          final waiting = ScheduledMessages.instance.of(widget.conversationId);
          if (waiting.isEmpty) return const SizedBox.shrink();
          return InkWell(
            onTap: _showScheduled,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 14, 6),
              child: Row(
                children: [
                  Icon(CupertinoIcons.clock, size: 17, color: colors.tint),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                        waiting.length == 1
                            ? '1 message goes out later'
                            : '${waiting.length} messages go out later',
                        style: TextStyle(fontSize: 14.5, color: colors.tint)),
                  ),
                  Icon(CupertinoIcons.chevron_right,
                      size: 14, color: colors.secondary),
                ],
              ),
            ),
          );
        },
      );

  Future<void> _showScheduled() async {
    final waiting = ScheduledMessages.instance.of(widget.conversationId);
    final id = await showPingMenu<String>(
      context,
      title: 'Going out later',
      message: 'Tap one to take it back.',
      items: [
        for (final m in waiting)
          MenuItem(
              m.id, m.text.characters.take(80).toString(), CupertinoIcons.clock,
              detail: eventTime(m.at)),
      ],
    );
    if (id == null || !mounted) return;
    final text = waiting.firstWhere((m) => m.id == id).text;
    final sure = await confirm(context,
        title: 'Don’t send this message?', text: text, action: 'Don’t send');
    if (sure) await ScheduledMessages.instance.remove(id);
  }

  /// First names, to mention people in a group.
  Set<String> get _names => {
        if (_conversation case final chat? when chat.isGroup)
          // Everybody reads these, so never the names you gave people.
          for (final id in chat.members) mentionName(chat.names[id] ?? ''),
      };

  /// Double tap, like on a photo you love.
  void _heart(Message message) {
    final mine = message.reactions[_myId];
    _run(widget.service
        .react(widget.conversationId, message, mine == '❤️' ? null : '❤️'));
  }

  Widget _toLatest(AppColors colors) => IgnorePointer(
        ignoring: !_isFar,
        child: AnimatedScale(
          scale: _isFar ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          curve: _isFar ? Curves.easeOutBack : Curves.easeIn,
          child: Pressable(
            label: _newBelow == 0
                ? 'Go to the latest message'
                : 'Go to $_newBelow new messages',
            onTap: () => _scroll.animateTo(0,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.background,
                boxShadow: const [
                  BoxShadow(color: Color(0x33000000), blurRadius: 12),
                ],
              ),
              child: Badge(
                isLabelVisible: _newBelow > 0,
                backgroundColor: AppColors.danger,
                textColor: Colors.white,
                label: Text(_newBelow > 99 ? '99+' : '$_newBelow'),
                child: Icon(CupertinoIcons.chevron_down,
                    size: 20, color: colors.tint),
              ),
            ),
          ),
        ),
      );

  Future<void> _forward(Message message) async {
    final messenger = ScaffoldMessenger.of(context);
    final count = await Navigator.of(context).push(CupertinoPageRoute<int>(
      fullscreenDialog: true,
      builder: (_) => ForwardScreen(service: widget.service, message: message),
    ));
    if (count != null && count > 0) {
      messenger.showSnackBar(SnackBar(
          content: Text('Sent to $count ${count == 1 ? 'chat' : 'chats'}.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final conversation = _conversation;
    final otherId = conversation == null || conversation.isGroup
        ? null
        : conversation.othersThan(_myId).first;
    final blockedName = widget.service.blocked.value[otherId];

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 76,
        titleSpacing: 0,
        centerTitle: false,
        automaticallyImplyLeading: false,
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        title: _header(colors, conversation, blockedName != null),
      ),
      // The chat stays alive below the cover, so nothing you typed is lost.
      body: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: _covered,
            child: ExcludeSemantics(
                excluding: _covered, child: _page(colors, conversation)),
          ),
          if (!ChatLocks.instance.isReady)
            ColoredBox(color: colors.background)
          else if (_covered)
            LockedCover(service: widget.service, chatId: widget.conversationId),
        ],
      ),
    );
  }

  /// Who this chat is with, on a card at the top.
  Widget _header(AppColors colors, Conversation? chat, bool isBlocked) {
    Widget round(String label, IconData icon, double size, bool video) =>
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: IconButton(
            tooltip: label,
            onPressed: () => _call(video: video),
            style: IconButton.styleFrom(
              fixedSize: const Size.square(46),
              backgroundColor:
                  AppColors.accent.withAlpha(colors.isDark ? 60 : 26),
            ),
            icon: Icon(icon, color: colors.tint, size: size),
          ),
        );
    final seen = _seen;
    return Container(
      height: 62,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.fromLTRB(4, 0, 8, 0),
      decoration: BoxDecoration(
          color: colors.field, borderRadius: BorderRadius.circular(31)),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            icon: Icon(CupertinoIcons.back, color: colors.text, size: 27),
            onPressed: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: chat == null
                ? const SizedBox()
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _covered ? null : () => _openInfo(chat),
                    child: Semantics(
                      button: true,
                      hint: 'Opens chat settings',
                      child: Row(
                        children: [
                          Avatar.chat(chat, _myId, size: 46),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: VerifiedName(
                                          userId: chat.isGroup
                                              ? null
                                              : chat
                                                  .othersThan(_myId)
                                                  .firstOrNull,
                                          size: 17,
                                          child: EmojiText(
                                            chat.titleFor(_myId),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w700,
                                                color: colors.text),
                                          )),
                                    ),
                                    if (chat.vanishAfter != null)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 5),
                                        child: Icon(CupertinoIcons.timer,
                                            size: 14,
                                            color: colors.secondary,
                                            semanticLabel:
                                                'Disappearing messages on'),
                                      ),
                                    if (chat.streakNow > 0)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 5),
                                        child: EmojiText('🔥${chat.streakNow}',
                                            style: TextStyle(
                                                fontSize: 13.5,
                                                color: colors.text)),
                                      ),
                                  ],
                                ),
                                if (seen != null)
                                  Text(seen,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: seen == 'Online'
                                              ? Color(colors.isDark
                                                  ? 0xFF5FD08F
                                                  : 0xFF157A41)
                                              : colors.secondary)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          if (chat != null &&
              !_covered &&
              !isBlocked &&
              widget.service.calls != null) ...[
            round('Voice call', CupertinoIcons.phone_fill, 21, false),
            round('Video call', CupertinoIcons.video_camera_solid, 27, true),
          ],
        ],
      ),
    );
  }

  Widget _page(AppColors colors, Conversation? conversation) {
    final typing = conversation?.typingNow(_myId) ?? const <String>[];
    final otherId = conversation == null || conversation.isGroup
        ? null
        : conversation.othersThan(_myId).first;
    final blockedName = widget.service.blocked.value[otherId];
    return Column(
      children: [
        OfflineBar(widget.service),
        if (conversation != null &&
            conversation.isGroup &&
            (conversation.call?.isLive ?? false) &&
            widget.service.calls != null)
          _callBanner(conversation, conversation.call!),
        Expanded(
          child: ListenableBuilder(
            listenable: Wallpapers.instance,
            builder: (context, child) => ChatWallpaper(
              theme: ChatTheme.byId(conversation?.themeId ?? ''),
              own: Wallpapers.instance.of(widget.conversationId),
              child: child!,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _body(colors),
                Positioned(right: 14, bottom: 14, child: _toLatest(colors)),
              ],
            ),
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
                  Flexible(
                    child: EmojiText(typing.map(_nameOf).join(', '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 13, color: colors.secondary)),
                  ),
                ],
              ],
            ),
          ),
        _scheduledBar(colors),
        if (blockedName != null)
          _blockedBar(colors, otherId!, blockedName)
        else
          Composer(
            draft: Drafts.instance.of(widget.conversationId),
            onGames: conversation == null
                ? null
                : () {
                    _focus.unfocus();
                    openGames(context, widget.service, conversation);
                  },
            onSchedule: _schedule,
            people: [
              if (conversation != null && conversation.isGroup)
                for (final id in conversation.othersThan(_myId))
                  mentionName(conversation.names[id] ?? ''),
            ],
            onDraft: (text) =>
                Drafts.instance.save(widget.conversationId, text),
            focusNode: _focus,
            onSend: _send,
            onTyping: _typing,
            replyName: _replyTo == null ? null : _nameOf(_replyTo!.senderId),
            replyText: _replyTo?.preview,
            onCancelReply: () => setState(() => _replyTo = null),
            editing: _editing,
            onCancelEdit: () => setState(() => _editing = null),
          ),
      ],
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
                child: EmojiText('You blocked $name.',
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
    if (_chatFailed || _messagesFailed) {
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
    final list = ListView.builder(
      controller: _scroll,
      reverse: true,
      physics: const AlwaysScrollableScrollPhysics(),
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
    return PullToRefresh(onRefresh: widget.service.refresh, child: list);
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
          names: _names,
          playCard: message.play == null
              ? null
              : PlayCard(
                  play: message.play!,
                  watch: () => widget.service.games
                      .watch(widget.conversationId, message.play!.id),
                  myId: _myId,
                  nameOf: _nameOf,
                  onOpen: () => openPlay(
                      context, widget.service, _conversation!, message.play!),
                ),
          myId: _myId,
          onVote: (option) =>
              _run(widget.service.vote(widget.conversationId, message, option)),
          onDoubleTap:
              message.unsent || onHold == null ? null : () => _heart(message),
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
              EmojiText('${_nameOf(message.senderId)} ${message.text}',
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
                  VerifiedName(
                      userId: message.senderId,
                      size: 13,
                      child: Text(_conversation!.nameOf(message.senderId),
                          style: TextStyle(
                              fontSize: 12, color: colors.secondary)))),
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
                      maxWidth:
                          min(MediaQuery.sizeOf(context).width * 0.74, 520)),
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
