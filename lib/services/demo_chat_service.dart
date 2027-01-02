import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../admin.dart';
import '../announcement.dart';
import '../feedback.dart';
import '../hidden_chats.dart';
import '../models.dart';
import '../nicknames.dart';
import '../own_stickers.dart';
import '../people.dart';
import '../truth_or_dare.dart';
import '../wallpapers.dart';
import 'call_service.dart';
import 'chat_service.dart';
import 'community_service.dart';
import 'game_service.dart';
import 'group_call_service.dart';

/// Sample people and chats, kept in memory. Everything resets on restart.
class DemoChatService implements ChatService {
  DemoChatService() {
    People.instance.start(loadUser, loadGroupPhoto);
    Wallpapers.instance.start(this);
    OwnStickers.instance.start(this);
    _seed();
  }

  static final _people = [
    AppUser(
        id: 'amina',
        name: 'Amina Bello',
        username: 'amina',
        isVerified: true,
        bio: 'Party planner. Always early.',
        isPublic: true,
        note: 'Who has a speaker? 🔊',
        noteAt: DateTime.now()),
    const AppUser(id: 'tunde', name: 'Tunde Adeyemi', username: 'tunde'),
    const AppUser(id: 'chioma', name: 'Chioma Okafor', username: 'chioma'),
    const AppUser(id: 'yusuf', name: 'Yusuf Danladi', username: 'yusuf'),
    const AppUser(id: 'sade', name: 'Sade Balogun', username: 'sade'),
    const AppUser(id: 'emeka', name: 'Emeka Nwosu', username: 'emeka'),
  ];

  static const _replies = [
    'Haha okay 😂',
    'Sounds good to me',
    'Give me five minutes',
    'No wahala, talk soon',
    'Really? Tell me more',
  ];

  final _changes = StreamController<void>.broadcast();
  final Map<String, Conversation> _conversations = {};
  final Map<String, List<Message>> _messages = {};
  final Map<String, Uint8List> _sounds = {};
  final Map<String, Uint8List> _photos = {};
  final List<Story> _stories = [];
  int _nextId = 0;
  int _nextReply = 0;

  AppUser? _me = const AppUser(id: 'me', name: 'You', username: 'you');

  @override
  bool get isDemo => true;

  @override
  CallService? get calls => null;

  @override
  GroupCallService? get groupCalls => null;

  @override
  final GameService games = DemoGameService();

  @override
  final CommunityService communities = DemoCommunityService();

  @override
  final ValueNotifier<bool> offline = ValueNotifier(false);

  @override
  final ValueNotifier<bool> needsPassword = ValueNotifier(false);

  @override
  Future<void> changePassword(String password) async {}

  final List<SavedMessage> _saved = [];

  @override
  Stream<List<SavedMessage>> savedMessages() => _watch(() => [..._saved]);

  @override
  Future<void> saveMessage(Conversation chat, Message message) async {
    await dropSaved(message.id);
    _saved.insert(
        0,
        SavedMessage(
            id: message.id,
            conversationId: chat.id,
            from: chat.nameOf(message.senderId),
            chat: chat.titleFor('me'),
            text: message.preview,
            at: DateTime.now()));
    _notify();
  }

  @override
  Future<void> dropSaved(String messageId) async {
    _saved.removeWhere((m) => m.id == messageId);
    _notify();
  }

  @override
  Future<void> setBirthday(String birthday) async {
    _me = _me!.copyWith(birthday: birthday);
    People.instance.put(_me!);
    _notify();
  }

  @override
  AppUser? get me => _me;

  @override
  Stream<AppUser?> get authChanges => _watch(() => _me);

  /// Sends the current value straight away, then again after every change.
  Stream<T> _watch<T>(T Function() read) => Stream<T>.multi((controller) {
        controller.add(read());
        final sub = _changes.stream.listen((_) => controller.add(read()));
        controller.onCancel = sub.cancel;
      });

  void _notify() => _changes.add(null);

  void _seed() {
    final now = DateTime.now();
    DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));

    void add(
      String id,
      List<AppUser> others,
      List<(String, String, int)> lines, {
      String title = '',
      int unread = 0,
    }) {
      final messages = [
        for (final (sender, text, minutes) in lines)
          Message(
            id: 'm${_nextId++}',
            senderId: sender,
            text: text,
            sentAt: ago(minutes),
          ),
      ];
      _messages[id] = messages.reversed.toList();
      _conversations[id] = Conversation(
        id: id,
        members: ['me', ...others.map((u) => u.id)],
        names: {'me': 'You', for (final u in others) u.id: u.name},
        isGroup: others.length > 1,
        admin: 'me',
        title: title,
        lastText: messages.last.text,
        lastSenderId: messages.last.senderId,
        updatedAt: messages.last.sentAt,
        unread: {'me': unread},
        lastRead: {for (final u in others) u.id: now},
        spoke: {'me', ...others.map((u) => u.id)},
      );
    }

    add(
        'amina_me',
        [_people[0]],
        [
          ('amina', 'Hey! Are you still coming on Saturday?', 95),
          ('me', 'Yes, I will be there by 2', 93),
          ('me', 'Should I bring anything?', 93),
          ('amina', 'Just drinks please 🙏', 12),
          ('amina', 'And come early if you can', 11),
        ],
        unread: 2);
    add(
        'group_project',
        [_people[1], _people[2]],
        [
          ('tunde', 'I pushed the new login screen', 260),
          ('chioma', 'Looks clean. I will test it tonight', 250),
          ('me', 'Thanks both, I will review it after', 240),
        ],
        title: 'Project team');
    add('me_yusuf', [
      _people[3]
    ], [
      ('me', 'Did you see the match?', 1500),
      ('yusuf', 'Don’t even talk about it 😭', 1490),
    ]);

    void story(String owner, String text, int color, int minutes) =>
        _stories.add(Story(
          id: 's${_nextId++}',
          ownerId: owner,
          text: text,
          color: color,
          createdAt: ago(minutes),
          expiresAt: ago(minutes).add(Story.lifetime),
        ));
    story('amina', 'Saturday can’t come fast enough 🎉', 3, 50);
    story('amina', 'Who is bringing the drinks?', 1, 35);
    story('yusuf', 'New week, new goals', 0, 120);

    final today = Streak.today;
    _conversations['amina_me'] = _conversations['amina_me']!.copyWith(
        streak: Streak(
            count: 4, day: today - 1, days: {'amina': today, 'me': today - 1}));

    final first = _messages['me_yusuf']!.first;
    _messages['me_yusuf']![0] = first.withReactions({'me': '😂'});
  }

  @override
  Future<void> signUp({
    required String name,
    required String username,
    required String email,
    required String password,
  }) async {
    _me = AppUser(id: 'me', name: name, username: username);
    _notify();
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    _me = const AppUser(id: 'me', name: 'You', username: 'you');
    _notify();
  }

  @override
  Future<void> signOut() async {
    _me = null;
    _notify();
  }

  @override
  Future<void> refresh() async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    _notify();
  }

  @override
  Stream<List<Conversation>> conversations() =>
      _watch(() => _conversations.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)));

  @override
  Stream<Conversation?> conversation(String id) =>
      _watch(() => _conversations[id]);

  @override
  Stream<List<Message>> messages(String conversationId, {required int limit}) =>
      _watch(() => (_messages[conversationId] ?? const <Message>[])
          .take(limit)
          .toList());

  @override
  Future<AppUser?> loadUser(String userId) async =>
      userId == 'me' ? _me : _people.where((u) => u.id == userId).firstOrNull;

  @override
  Future<void> updateProfile({
    required String name,
    required String bio,
    required Uint8List? photo,
    int banner = 0,
  }) async {
    _me =
        _me!.copyWith(name: name, bio: bio, photo: () => photo, banner: banner);
    People.instance.put(_me!);
    _notify();
  }

  @override
  Future<void> setPublic(bool isPublic) async {
    _me = _me!.copyWith(isPublic: isPublic);
    People.instance.put(_me!);
    _notify();
  }

  @override
  Future<AppUser?> publicProfile(String username) async {
    final user = username.toLowerCase() == _me?.username
        ? _me
        : await findByUsername(username);
    return user != null && user.isPublic
        ? user.copyWith(note: '', birthday: '')
        : null;
  }

  late final Map<String, List<ProfilePicture>> _pictures = {
    'amina': [
      for (final (i, color) in const [
        (0xFF, 0x8A, 0x3D),
        (0x2F, 0x6B, 0xFF),
        (0x1B, 0x85, 0x49),
        (0xD6, 0x29, 0x6B),
      ].indexed)
        ProfilePicture(
            id: '$i',
            bytes: _samplePicture(color),
            at: DateTime.now().subtract(Duration(days: i))),
    ],
  };

  /// A small picture that gets darker towards the bottom, as a BMP file.
  static Uint8List _samplePicture((int, int, int) color) {
    const side = 48;
    final data = ByteData(54 + side * side * 3)
      ..setUint16(0, 0x424D)
      ..setUint32(2, 54 + side * side * 3, Endian.little)
      ..setUint32(10, 54, Endian.little)
      ..setUint32(14, 40, Endian.little)
      ..setInt32(18, side, Endian.little)
      ..setInt32(22, side, Endian.little)
      ..setUint16(26, 1, Endian.little)
      ..setUint16(28, 24, Endian.little);
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final light = 0.45 + 0.4 * y / side + 0.15 * sin(x / 6);
        final at = 54 + (y * side + x) * 3;
        data
          ..setUint8(at, (color.$3 * light).round())
          ..setUint8(at + 1, (color.$2 * light).round())
          ..setUint8(at + 2, (color.$1 * light).round());
      }
    }
    return data.buffer.asUint8List();
  }

  @override
  Future<List<ProfilePicture>> pictures(String userId) async =>
      [...?_pictures[userId]];

  @override
  Future<void> addPicture(Uint8List bytes) async {
    final mine = await pictures('me');
    final id = ProfilePicture.freeId(mine);
    if (id == null) {
      throw const ChatException('Your profile is full. Remove one first.');
    }
    _pictures['me'] = [
      ProfilePicture(id: id, bytes: bytes, at: DateTime.now()),
      ...mine,
    ];
  }

  @override
  Future<void> removePicture(String pictureId) async =>
      _pictures['me']?.removeWhere((p) => p.id == pictureId);

  @override
  Future<List<AppUser>> searchUsers(String query) async {
    final q = query.toLowerCase().replaceFirst('@', '');
    return _people
        .where(
            (u) => u.username.startsWith(q) || u.name.toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<List<Suggestion>> suggestedPeople(List<Conversation> mine) async => [
        for (final user in _people)
          if (!mine.any((c) => c.isChatWith(user.id)))
            Suggestion(
              user,
              mine.any((c) => c.isGroup && c.members.contains(user.id))
                  ? 'In a group with you'
                  : 'On Ping',
            ),
      ];

  @override
  Future<String> openConversation(List<AppUser> others,
      {String title = ''}) async {
    final isGroup = others.length > 1;
    final ids = ['me', ...others.map((u) => u.id)]..sort();
    final id = isGroup ? 'group_${_nextId++}' : ids.join('_');
    if (!_conversations.containsKey(id)) {
      _messages[id] = [];
      _conversations[id] = Conversation(
        id: id,
        members: ids,
        names: {'me': 'You', for (final u in others) u.id: u.name},
        isGroup: isGroup,
        admin: 'me',
        title: title,
        updatedAt: DateTime.now(),
      );
      _notify();
    }
    return id;
  }

  void _add(String conversationId, Message message) {
    _messages[conversationId]!.insert(0, message);
    final c = _conversations[conversationId]!;
    _conversations[conversationId] = c.copyWith(
      lastText: message.preview,
      lastSenderId: message.senderId,
      updatedAt: message.sentAt,
      typing: {...c.typing}..remove(message.senderId),
      unread: message.senderId == 'me'
          ? c.unread
          : {...c.unread, 'me': (c.unread['me'] ?? 0) + 1},
    );
    _notify();
  }

  @override
  Future<void> sendMessage(Conversation conversation, Draft draft) async {
    final id = conversation.id;
    final vanish = conversation.vanishAfter;
    final message = Message(
      id: 'm${_nextId++}',
      senderId: 'me',
      text: draft.text,
      image: draft.isOnce ? null : draft.image,
      isOnce: draft.isOnce,
      game: draft.game,
      sticker: draft.sticker,
      gif: draft.gif,
      voice: draft.voice?.note,
      poll: draft.poll,
      event: draft.event,
      play: draft.play,
      isNotice: draft.isNotice,
      sentAt: DateTime.now(),
      expiresAt: vanish == null ? null : DateTime.now().add(vanish),
      replyText: draft.replyTo?.preview,
      replySenderId: draft.replyTo?.senderId,
    );
    if (draft.voice != null) _sounds[message.id] = draft.voice!.sound;
    if (draft.isOnce) {
      // The other person sends it straight back, so both sides can be tried.
      _photos[message.id] = draft.image!;
      final back = 'm${_nextId++}';
      _photos[back] = draft.image!;
      Timer(const Duration(milliseconds: 1600), () {
        _replace(id, message.id,
            (m) => m.withOpened(conversation.othersThan('me').first));
        _add(
            id,
            Message(
                id: back,
                senderId: conversation.othersThan('me').first,
                sentAt: DateTime.now(),
                isOnce: true));
      });
    }
    _add(id, message);
    if (draft.isNotice || draft.play != null) return;
    if (!conversation.isGroup) {
      final next = (_conversations[id]!.streak ?? const Streak())
          .after('me', conversation.othersThan('me').first, Streak.today);
      if (next != null) _change(id, (c) => c.copyWith(streak: next));
    }

    // Pretend the other person reads it, types and answers.
    final other = conversation.othersThan('me').first;
    Timer(const Duration(milliseconds: 900), () {
      final c = _conversations[id]!;
      final now = DateTime.now();
      _conversations[id] = c.copyWith(
        lastRead: {...c.lastRead, other: now},
        typing: {...c.typing, other: now},
      );
      _notify();
    });
    Timer(const Duration(milliseconds: 2800), () {
      if (draft.game?.step == GameStep.ask) {
        _add(
            id,
            Message(
                id: 'm${_nextId++}',
                senderId: other,
                text: nextQuestion(GameStep.dare, const {}),
                game: GameCard(GameStep.dare, answers: message.id),
                sentAt: DateTime.now()));
        return;
      }
      if (draft.replyTo?.game != null) {
        _add(
            id,
            Message(
                id: 'm${_nextId++}',
                senderId: other,
                text: 'Truth or dare?',
                game: const GameCard(GameStep.ask),
                sentAt: DateTime.now()));
        return;
      }
      _add(
        id,
        Message(
          id: 'm${_nextId++}',
          senderId: other,
          text: _replies[_nextReply++ % _replies.length],
          sentAt: DateTime.now(),
        ),
      );
    });
  }

  void _replace(String conversationId, String id, Message Function(Message) f) {
    final list = _messages[conversationId]!;
    final i = list.indexWhere((m) => m.id == id);
    if (i >= 0) list[i] = f(list[i]);
    _notify();
  }

  @override
  Future<void> react(
      String conversationId, Message message, String? emoji) async {
    _replace(conversationId, message.id, (m) {
      final reactions = {...m.reactions}..remove('me');
      if (emoji != null) reactions['me'] = emoji;
      return m.withReactions(reactions);
    });
  }

  @override
  Future<void> vote(
          String conversationId, Message message, int? option) async =>
      _replace(conversationId, message.id, (m) {
        final votes = {...m.votes}..remove('me');
        if (option != null) votes['me'] = option;
        return m.withVotes(votes);
      });

  @override
  Future<void> unsend(String conversationId, Message message,
      {required bool isLatest}) async {
    if (isLatest) {
      _conversations[conversationId] =
          _conversations[conversationId]!.copyWith(lastText: 'Message unsent');
    }
    _replace(conversationId, message.id, (m) => m.asUnsent());
  }

  @override
  Future<void> markRead(String conversationId) async {
    final c = _conversations[conversationId]!;
    _conversations[conversationId] = c.copyWith(unread: {...c.unread, 'me': 0});
    _notify();
  }

  @override
  Future<void> setTyping(String conversationId, bool typing) async {}

  @override
  Future<Uint8List> loadVoice(String conversationId, Message message) async =>
      _sounds[message.id]!;

  void _change(String id, Conversation Function(Conversation) f) {
    _conversations[id] = f(_conversations[id]!);
    _notify();
  }

  @override
  Future<void> setNickname(String userId, String name) async {
    final now = {...Nicknames.instance.value}..remove(userId);
    if (name.isNotEmpty) now[userId] = name;
    Nicknames.instance.value = now;
  }

  final _stickers = <OwnSticker>[];

  @override
  Future<List<OwnSticker>> loadStickers() async => [..._stickers];

  @override
  Future<void> saveSticker(OwnSticker sticker) async =>
      _stickers.insert(0, sticker);

  @override
  Future<void> deleteSticker(String id) async =>
      _stickers.removeWhere((s) => s.id == id);

  @override
  Future<Uint8List?> loadWallpaper(String conversationId) async =>
      _photos['wall $conversationId'];

  @override
  Future<void> setWallpaper(String conversationId, Uint8List? photo) async {
    if (photo == null) {
      _photos.remove('wall $conversationId');
    } else {
      _photos['wall $conversationId'] = photo;
    }
  }

  @override
  Future<Uint8List> openOnce(Conversation conversation, Message message) async {
    final photo = _photos.remove(message.id)!;
    _replace(conversation.id, message.id, (m) => m.withOpened('me'));
    return photo;
  }

  @override
  final ValueNotifier<HiddenChats> hidden = ValueNotifier(const HiddenChats());

  @override
  Future<void> setChatHidden(String conversationId, bool hide) async {
    final now = hidden.value;
    hidden.value = HiddenChats(
        ids: hide
            ? {...now.ids, conversationId}
            : ({...now.ids}..remove(conversationId)),
        locked: now.locked,
        salt: now.salt,
        pinHash: now.pinHash);
  }

  @override
  Future<void> setChatLocked(String conversationId, bool lock) async {
    final now = hidden.value;
    hidden.value = HiddenChats(
        ids: now.ids,
        locked: lock
            ? {...now.locked, conversationId}
            : ({...now.locked}..remove(conversationId)),
        salt: now.salt,
        pinHash: now.pinHash);
  }

  @override
  Future<void> setHiddenPin(String pin) async {
    final salt = HiddenChats.newSalt();
    hidden.value = HiddenChats(
        ids: hidden.value.ids,
        locked: hidden.value.locked,
        salt: salt,
        pinHash: HiddenChats.hashPin(pin, salt));
  }

  @override
  Future<void> setTheme(String conversationId, String themeId) async =>
      _change(conversationId, (c) => c.copyWith(themeId: themeId));

  @override
  Future<void> setVanishAfter(String conversationId, Duration? value) async =>
      _change(conversationId, (c) => c.copyWith(vanishAfter: () => value));

  @override
  Future<void> clearExpired(
      String conversationId, List<Message> messages) async {
    final ids = {for (final m in messages) m.id};
    _messages[conversationId]!.removeWhere((m) => ids.contains(m.id));
    _notify();
  }

  @override
  Stream<List<Story>> stories(Set<String> people) =>
      _watch(() => [..._stories]);

  @override
  Future<void> postStory(
    List<Conversation> chats, {
    String text = '',
    int color = 0,
    Uint8List? photo,
  }) async {
    final now = DateTime.now();
    final id = 's${_nextId++}';
    if (photo != null) _photos[id] = photo;
    _stories.add(Story(
      id: id,
      ownerId: 'me',
      createdAt: now,
      expiresAt: now.add(Story.lifetime),
      text: text,
      color: color,
      hasPhoto: photo != null,
    ));
    _notify();
  }

  @override
  Future<Uint8List?> loadStoryPhoto(Story story) async => _photos[story.id];

  @override
  Future<void> deleteStory(Story story) async {
    _stories.removeWhere((s) => s.id == story.id);
    _notify();
  }

  @override
  Future<void> markStorySeen(Story story) async {}

  @override
  Future<List<String>> seenStories() async => const [];

  @override
  Future<List<String>> storyViewers(Story story) async =>
      const ['Amina Bello', 'Yusuf Danladi'];

  @override
  Future<void> resetPassword(String email) async {}

  @override
  Future<bool> isUsernameTaken(String username) async =>
      _people.any((p) => p.username == username);

  @override
  Future<void> deleteAccount(String password) => signOut();

  @override
  Future<void> checkPassword(String password) async {}

  @override
  final ValueNotifier<Map<String, String>> blocked = ValueNotifier(const {});

  @override
  Future<void> block(AppUser user) async {
    blocked.value = {...blocked.value, user.id: user.name};
    await removeFriend(user.id);
    await dropRequest(user.id);
    await unfollow(user.id);
    await removeFollower(user.id);
  }

  @override
  Future<void> unblock(String userId) async =>
      blocked.value = {...blocked.value}..remove(userId);

  @override
  Future<void> report({
    required String userId,
    required String reason,
    String conversationId = '',
    Message? message,
  }) async {}

  final _feedbackPhotos = <String, Uint8List>{};
  final _feedback = ValueNotifier<List<FeedbackNote>>([
    FeedbackNote(
        id: 'f1',
        from: 'yusuf',
        name: 'Yusuf Danladi',
        kind: FeedbackKind.problem,
        text: 'The ringtone keeps playing for a second after I answer.',
        device: 'Calls page, web app, Android, 412 x 915, dark',
        hasPhoto: false,
        isDone: false,
        at: DateTime.now().subtract(const Duration(hours: 3))),
  ]);

  @override
  Future<void> sendFeedback(NewFeedback note) async {
    final id = 'f${DateTime.now().microsecondsSinceEpoch}';
    if (note.photo != null) _feedbackPhotos[id] = note.photo!;
    _feedback.value = [
      FeedbackNote(
          id: id,
          from: _me!.id,
          name: _me!.name,
          kind: note.kind,
          text: note.text,
          device: note.device,
          hasPhoto: note.photo != null,
          isDone: false,
          at: DateTime.now()),
      ..._feedback.value,
    ];
  }

  @override
  Future<int?> openFeedback() async =>
      _feedback.value.where((n) => !n.isDone).length;

  @override
  Stream<List<FeedbackNote>> feedback() {
    late final StreamController<List<FeedbackNote>> out;
    void send() => out.add(_feedback.value);
    out = StreamController(
        onListen: () {
          send();
          _feedback.addListener(send);
        },
        onCancel: () => _feedback.removeListener(send));
    return out.stream;
  }

  @override
  Future<AdminView> adminView() async => AdminView(
        people: 215,
        online: 12,
        today: 84,
        fresh: 9,
        feedback: await openFeedback() ?? 0,
        verified: const ['amina'],
        who: AdminPeople(online: [
          _seen('amina', 0),
          _seen('yusuf', 1),
        ], active: [
          _seen('amina', 0),
          _seen('yusuf', 1),
          _seen('sade', 95),
        ], joined: [
          _seen('emeka', 0),
          _seen('sade', 42),
          _seen('yusuf', 60 * 30),
        ], activity: const {
          'messages': 412,
          'chats': 38,
          'calls': 17,
          'games': 9,
        }),
        reports: [
          Report(
              id: 'r1',
              from: 'sade',
              about: 'emeka',
              reason: 'Spam',
              text: 'Double your money in 24 hours. Send me a message now!',
              at: DateTime.now().subtract(const Duration(hours: 2))),
        ],
      );

  Announcement? _announcement;

  @override
  Future<Announcement?> announcement() async => _announcement;

  @override
  Future<void> sendAnnouncement(String words) async =>
      _announcement = Announcement(
          id: DateTime.now().millisecondsSinceEpoch,
          words: words,
          at: DateTime.now());

  @override
  Future<void> endAnnouncement() async => _announcement = null;

  bool _updating = false;

  @override
  Future<bool> isUpdating() async => _updating;

  @override
  Future<void> setUpdating(bool value) async => _updating = value;

  @override
  Future<List<AdminPerson>> adminEveryone(String search, int skip) async => [
        for (final (i, p) in _people.indexed)
          if (i >= skip &&
              '${p.username} ${p.name}'
                  .toLowerCase()
                  .contains(search.toLowerCase().replaceFirst('@', '')))
            _seen(p.id, i * i * 50),
      ];

  @override
  Future<List<int>> adminWeek(String what) async =>
      const [210, 264, 188, 305, 372, 341, 412];

  AdminPerson _seen(String id, int minutes) {
    final user = _people.firstWhere((p) => p.id == id);
    return (
      id: id,
      name: user.name,
      username: user.username,
      at: DateTime.now().subtract(Duration(minutes: minutes)),
    );
  }

  @override
  Future<void> setVerified(String userId, bool value) async {}

  @override
  Future<void> setReportDone(String id, bool done) async {}

  @override
  Future<Uint8List?> feedbackPhoto(String id) async => _feedbackPhotos[id];

  @override
  Future<void> setFeedbackDone(FeedbackNote note, bool done) async =>
      _feedback.value = [
        for (final n in _feedback.value)
          n.id != note.id
              ? n
              : FeedbackNote(
                  id: n.id,
                  from: n.from,
                  name: n.name,
                  kind: n.kind,
                  text: n.text,
                  device: n.device,
                  hasPhoto: n.hasPhoto,
                  isDone: done,
                  at: n.at)
      ];

  @override
  Future<void> deleteFeedback(FeedbackNote note) async =>
      _feedback.value = _feedback.value.where((n) => n.id != note.id).toList();

  @override
  Future<void> setOnline(bool online) async {}

  @override
  Future<void> setHidesSeen(bool hides) async =>
      _me = _me!.copyWith(hidesSeen: hides);

  @override
  Stream<Presence?> presence(String userId) => Stream.value(Presence(
        isOpen: userId == 'amina',
        at: DateTime.now()
            .subtract(Duration(minutes: userId == 'amina' ? 0 : 42)),
      ));

  @override
  Future<void> editMessage(
    Conversation conversation,
    Message message,
    String text, {
    required bool isLatest,
  }) async {
    if (isLatest) {
      _change(conversation.id, (c) => c.copyWith(lastText: text));
    }
    _replace(conversation.id, message.id, (m) => m.withText(text));
  }

  @override
  Future<List<Message>> history(String conversationId,
      {Message? before, required int count}) async {
    final all = _messages[conversationId]!;
    final from =
        before == null ? 0 : all.indexWhere((m) => m.id == before.id) + 1;
    return all.skip(from).take(count).toList();
  }

  @override
  Future<void> setPinned(String conversationId, bool pinned) async => _change(
      conversationId,
      (c) => c.copyWith(pinnedBy: pinned ? const {'me'} : const {}));

  @override
  Future<void> setMuted(String conversationId, bool muted) async => _change(
      conversationId,
      (c) => c.copyWith(mutedBy: muted ? const {'me'} : const {}));

  @override
  Future<void> setArchived(String conversationId, bool archived) async =>
      _change(conversationId,
          (c) => c.copyWith(archivedBy: archived ? const {'me'} : const {}));

  @override
  Future<void> setHidesFriends(bool hides) async =>
      _me = _me!.copyWith(hidesFriends: hides);

  // Who knows whom among the sample people.
  static const _circle = {
    'amina': {'yusuf', 'sade', 'tunde'},
    'yusuf': {'amina', 'sade', 'emeka'},
  };

  @override
  final ValueNotifier<Friends> friends = ValueNotifier(const Friends(
      ids: {'amina', 'yusuf'}, incoming: {'chioma'}, isReady: true));

  void _setFriends(
          {Set<String>? ids, Set<String>? incoming, Set<String>? sent}) =>
      friends.value = Friends(
        ids: ids ?? friends.value.ids,
        incoming: incoming ?? friends.value.incoming,
        sent: sent ?? friends.value.sent,
        isReady: true,
      );

  @override
  Future<void> addFriend(String userId) async {
    final now = friends.value;
    now.incoming.contains(userId)
        ? _setFriends(
            ids: {...now.ids, userId},
            incoming: {...now.incoming}..remove(userId))
        : _setFriends(sent: {...now.sent, userId});
  }

  @override
  Future<void> dropRequest(String userId) async => _setFriends(
      incoming: {...friends.value.incoming}..remove(userId),
      sent: {...friends.value.sent}..remove(userId));

  @override
  Future<void> removeFriend(String userId) async =>
      _setFriends(ids: {...friends.value.ids}..remove(userId));

  @override
  final ValueNotifier<Follows> follows = ValueNotifier(Follows(
      following: const {'amina'}, followers: {'tunde': DateTime.now()}));

  @override
  Future<void> follow(String userId) async => follows.value = Follows(
      following: {...follows.value.following, userId},
      followers: follows.value.followers);

  @override
  Future<void> unfollow(String userId) async => follows.value = Follows(
      following: {...follows.value.following}..remove(userId),
      followers: follows.value.followers);

  @override
  Future<void> removeFollower(String userId) async => follows.value = Follows(
      following: follows.value.following,
      followers: {...follows.value.followers}..remove(userId));

  @override
  Future<(int, int)> followCounts(String userId) async => (
        (await followList(userId, followers: true)).length,
        (await followList(userId, followers: false)).length,
      );

  @override
  Future<List<String>> followList(String userId,
          {required bool followers}) async =>
      [
        if (followers) ...[
          ...?_circle[userId],
          if (follows.value.following.contains(userId)) 'me',
        ] else ...[
          ...?_circle[userId]?.take(2),
          if (follows.value.followers.containsKey(userId)) 'me',
        ],
      ];

  @override
  Future<void> setNote(String note) async {
    _me = _me!.copyWith(note: note, noteAt: DateTime.now());
    People.instance.put(_me!);
    _notify();
  }

  @override
  Future<List<String>> mutualsWith(String userId) async => [
        for (final entry in _circle.entries)
          if (friends.value.ids.contains(entry.key) &&
              entry.value.contains(userId))
            entry.key,
      ];

  @override
  Future<List<Suggestion>> quickAdd(List<Conversation> mine) async {
    final found = [
      for (final user in _people)
        if (friends.value.stateOf(user.id) == FriendState.none &&
            !blocked.value.containsKey(user.id))
          Suggestion(
            user,
            mine.any((c) => c.isGroup && c.members.contains(user.id))
                ? 'In a group with you'
                : 'On Ping',
            mutuals: await mutualsWith(user.id),
          ),
    ];
    return found..sort((a, b) => b.mutuals.length.compareTo(a.mutuals.length));
  }

  @override
  Future<AppUser?> findByUsername(String username) async =>
      _people.where((u) => u.username == username.toLowerCase()).firstOrNull;

  @override
  Future<List<String>> referrals() async => const ['tunde', 'sade'];

  @override
  Stream<List<PastCall>> pastCalls() {
    final now = DateTime.now();
    return Stream.value([
      PastCall(
          id: 'c1',
          otherId: 'amina',
          name: 'Amina Bello',
          wasMine: false,
          video: true,
          status: 'missed',
          at: now.subtract(const Duration(minutes: 40))),
      PastCall(
          id: 'c2',
          otherId: 'yusuf',
          name: 'Yusuf Danladi',
          wasMine: true,
          video: false,
          status: 'ended',
          at: now.subtract(const Duration(hours: 27))),
    ]);
  }

  @override
  Future<void> renameGroup(Conversation group, String title) async =>
      _change(group.id, (c) => c.copyWith(title: title));

  @override
  Future<void> setGroupPhoto(Conversation group, Uint8List? photo) async {
    if (photo != null) _photos[group.id] = photo;
    _change(
        group.id,
        (c) => c.copyWith(
            photoAt: () =>
                photo == null ? null : DateTime.now().millisecondsSinceEpoch));
  }

  @override
  Future<Uint8List?> loadGroupPhoto(String conversationId) async =>
      _photos[conversationId];

  @override
  Future<void> addToGroup(Conversation group, List<AppUser> people) async =>
      _change(
          group.id,
          (c) => c.copyWith(
              members: [...c.members, ...people.map((u) => u.id)],
              names: {...c.names, for (final u in people) u.id: u.name}));

  @override
  Future<void> removeFromGroup(Conversation group, String userId) async =>
      _change(
          group.id,
          (c) => c.copyWith(
              members: c.members.where((id) => id != userId).toList()));

  @override
  Future<void> leaveGroup(Conversation group) async {
    _conversations.remove(group.id);
    _notify();
  }
}
