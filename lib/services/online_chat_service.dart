import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../db/db.dart';
import '../db/values.dart' show unpack;
import 'package:flutter/foundation.dart' show ValueNotifier, setEquals;

import '../admin.dart';
import '../announcement.dart';
import '../feedback.dart';
import '../hidden_chats.dart';
import '../games/match.dart';
import '../models.dart';
import '../nicknames.dart';
import '../own_stickers.dart';
import '../people.dart';
import '../referral.dart';
import '../truth_or_dare.dart';
import '../updating.dart';
import '../wallpapers.dart';
import 'announce.dart';
import 'call_service.dart';
import '../supabase_config.dart';
import 'chat_service.dart';
import 'community_service.dart';
import 'game_service.dart';
import 'group_call_service.dart';
import 'kept_streams.dart';
import 'live_streams.dart';
import 'push.dart';
import 'relay.dart';
import 'shared_list.dart';

/// Data layout in Firestore:
///   users/{uid}                          name, username
///   usernames/{username}                 uid  (keeps usernames unique)
///   conversations/{id}                   members, names, last message, unread
///   conversations/{id}/messages/{id}     the messages
///   .../messages/{id}/media/voice{n}     the sound of a voice message
///   .../messages/{id}/media/once         a view once photo
///   users/{uid}/private/hidden           your hidden chats and their PIN
///   users/{uid}/private/names            your own names for people
///   users/{uid}/private/wall_{chat}      your own wallpaper of a chat
///   users/{uid}/stories/{id}            stories, with photo and views below
///   users/{uid}/friends/{uid}           one document for each friend
///   friendRequests/{from}_{to}          requests nobody answered yet
///   follows/{from}_{to}                 who follows whom
///   devices/{token}                      phones that get notifications
class OnlineChatService implements ChatService {
  OnlineChatService() {
    _server.session.addListener(_sessionChanged);
    _db.line.isOpen.addListener(_lineChanged);
  }

  final _db = Db.instance;
  late final _server = _db.server;

  /// The sign-in can also end by itself, such as after a new password.
  void _sessionChanged() {
    if (_server.session.value == null && _me != null) {
      Push.instance.stop().ignore();
      _setMe(null);
      _db.close();
    }
  }

  void _lineChanged() => offline.value = _me != null && !_db.line.isOpen.value;

  final _authChanges = StreamController<AppUser?>.broadcast();

  final _live = LiveStreams();

  AppUser? _me;

  String get _uid => _me!.id;

  CollectionReference get _conversations => _db.collection('conversations');

  @override
  bool get isDemo => false;

  CallService? _calls;

  Future<String?> _token() => _server.token();

  @override
  CallService? get calls {
    final user = _me;
    if (user == null) return null;
    if (_calls?.me.id != user.id) {
      _calls = CallService(user, _live, (id) => announce(_token, {'call': id}));
    }
    return _calls?..me = user;
  }

  @override
  GroupCallService? get groupCalls {
    final user = _me;
    return user == null ? null : GroupCallService(user);
  }

  @override
  CommunityService get communities => FirebaseCommunityService(_me!, _live);

  GameService? _games;

  @override
  GameService get games => _games ??= FirebaseGameService(_uid, _live);

  @override
  final ValueNotifier<bool> offline = ValueNotifier(false);

  CollectionReference get _saved =>
      _db.collection('users').doc(_uid).collection('saved');

  @override
  Stream<List<SavedMessage>> savedMessages() => _live
      .follow(
          () => _saved.orderBy('at', descending: true).limit(200).snapshots())
      .map((s) => [
            for (final d in s.docs)
              _orNull(() => SavedMessage(
                    id: d.id,
                    conversationId: d.data()['conversationId'] as String,
                    from: d.data()['from'] as String,
                    chat: d.data()['chat'] as String,
                    text: d.data()['text'] as String,
                    at: _time(d.data()['at']),
                  )),
          ].nonNulls.toList());

  @override
  Future<void> saveMessage(Conversation chat, Message message) =>
      _saved.doc(message.id).set({
        'conversationId': chat.id,
        'from': chat.nameOf(message.senderId),
        'chat': _short(chat.titleFor(_uid)),
        'text': message.preview,
        'at': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> dropSaved(String messageId) => _saved.doc(messageId).delete();

  @override
  Future<void> setBirthday(String birthday) async {
    await _db.collection('users').doc(_uid).update({
      'birthday': birthday.isEmpty ? FieldValue.delete() : birthday,
    });
    _me = _me!.copyWith(birthday: birthday);
    People.instance.put(_me!);
    _authChanges.add(_me);
  }

  @override
  AppUser? get me => _me;

  @override
  Stream<AppUser?> get authChanges => _authChanges.stream;

  void _setMe(AppUser? user) {
    if (user?.id != _me?.id) _games = null;
    _me = user;
    _startPeople();
    _authChanges.add(user);
  }

  void _startPeople() {
    People.instance.start(loadUser, loadGroupPhoto);
    Wallpapers.instance.start(this);
    OwnStickers.instance.start(this);
    _chatList.clear();
    _openMessages.clear();
    _pictures.clear();
    _blocksSub?.cancel();
    _blocksSub = null;
    blocked.value = const {};
    _stopFriends();
    _hiddenSub?.cancel();
    _hiddenSub = null;
    hidden.value = HiddenChats.loading;
    _namesSub?.cancel();
    _namesSub = null;
    Nicknames.instance.value = const {};
    final user = _me;
    if (user == null) return;
    _namesSub = _private.doc('names').snapshots().listen((doc) {
      Nicknames.instance.value = {
        for (final e in (doc.data() ?? const {}).entries)
          if (e.value is String) e.key: e.value as String,
      };
    }, onError: (Object _) {});
    _hiddenSub = _hiddenDoc.snapshots().listen((doc) {
      // Offline, "not here" only means that it was never downloaded.
      if (!doc.exists && doc.metadata.isFromCache) return;
      final d = doc.data() ?? const {};
      hidden.value = HiddenChats(
        ids: {...(d['chats'] as List? ?? const []).cast<String>()},
        locked: {...(d['locked'] as List? ?? const []).cast<String>()},
        salt: d['salt'] as String? ?? '',
        pinHash: d['pin'] as String? ?? '',
      );
    }, onError: (Object _) => hidden.value = const HiddenChats());
    People.instance.put(user);
    _startFriends();
    Push.instance.start(_token, user.id).ignore();
    Relay.instance.start(_token);
    _blocksSub = _live.follow(_blocks.snapshots).listen((s) {
      blocked.value = {
        for (final doc in s.docs)
          doc.id: doc.data()['name'] as String? ?? 'Someone',
      };
    }, onError: (Object _) {});
  }

  @override
  final ValueNotifier<HiddenChats> hidden = ValueNotifier(HiddenChats.loading);
  StreamSubscription<Object?>? _hiddenSub;
  StreamSubscription<Object?>? _namesSub;

  CollectionReference get _private =>
      _db.collection('users').doc(_uid).collection('private');

  DocumentReference get _hiddenDoc => _private.doc('hidden');

  @override
  Future<void> setNickname(String userId, String name) =>
      _private.doc('names').set(
          {userId: name.isEmpty ? FieldValue.delete() : name},
          SetOptions(merge: true));

  @override
  Future<List<OwnSticker>> loadStickers() async {
    final found = await _private.where('isSticker', isEqualTo: true).get();
    final all = <OwnSticker>[
      for (final doc in found.docs)
        if ((StickerLook.parse('${doc.data()['look']}'), doc.data()['bytes'])
            case (final look?, final Blob photo))
          OwnSticker(
              id: doc.id.replaceFirst('sticker_', ''),
              look: look,
              photo: photo.bytes),
    ];
    // The id is the time it was made.
    return all..sort((a, b) => b.id.compareTo(a.id));
  }

  @override
  Future<void> saveSticker(OwnSticker sticker) =>
      _private.doc('sticker_${sticker.id}').set({
        'isSticker': true,
        'look': sticker.look.encode(),
        'bytes': Blob(sticker.photo),
      });

  @override
  Future<void> deleteSticker(String id) => _private.doc('sticker_$id').delete();

  @override
  Future<Uint8List?> loadWallpaper(String conversationId) async {
    final doc = await _private.doc('wall_$conversationId').get();
    return (doc.data()?['bytes'] as Blob?)?.bytes;
  }

  @override
  Future<void> setWallpaper(String conversationId, Uint8List? photo) async {
    final doc = _private.doc('wall_$conversationId');
    if (photo == null) {
      await doc.delete();
    } else {
      await doc.set({'bytes': Blob(photo)});
    }
  }

  @override
  Future<void> setChatHidden(String conversationId, bool hide) =>
      _hiddenDoc.set({
        'chats': hide
            ? FieldValue.arrayUnion([conversationId])
            : FieldValue.arrayRemove([conversationId]),
      }, SetOptions(merge: true));

  @override
  Future<void> setChatLocked(String conversationId, bool lock) =>
      _hiddenDoc.set({
        'locked': lock
            ? FieldValue.arrayUnion([conversationId])
            : FieldValue.arrayRemove([conversationId]),
      }, SetOptions(merge: true));

  @override
  Future<void> setHiddenPin(String pin) {
    final salt = HiddenChats.newSalt();
    return _hiddenDoc.set({'salt': salt, 'pin': HiddenChats.hashPin(pin, salt)},
        SetOptions(merge: true));
  }

  @override
  Future<void> checkPassword(String password) async {
    try {
      await _server.checkPassword(password);
    } on DbException catch (e) {
      throw ChatException(e.code == 'invalid-credential'
          ? 'That password is not right.'
          : _authMessage(e));
    }
  }

  @override
  final ValueNotifier<bool> needsPassword = ValueNotifier(false);

  @override
  Future<void> changePassword(String password) async {
    try {
      await _server.token();
      await _server.changePassword(password);
      needsPassword.value = false;
    } on DbException catch (e) {
      throw ChatException(_authMessage(e));
    }
  }

  /// Call once at startup, so people stay signed in between launches. The
  /// [link] is the address that Ping was opened with.
  Future<void> restoreSession([Uri? link]) async {
    await _server.restore();
    final from = Uri.splitQueryString(link?.fragment ?? '');
    if (from['type'] == 'recovery' && from['refresh_token'] != null) {
      try {
        await _server.useLink(from['refresh_token']!);
        needsPassword.value = true;
      } on DbException catch (e) {
        if (e.isPassing) rethrow;
        // Used before, or too old. They can ask for a new one.
      }
    }
    final session = _server.session.value;
    if (session == null) {
      // Signed in, the first question already tells.
      Updating.instance.check().ignore();
      return;
    }
    _db.open();
    // A failure goes to the splash, which offers to try again. You are still
    // signed in, so the sign-in page would be wrong.
    _me = await loadUser(session.uid);
    _startPeople();
  }

  @override
  Future<AppUser?> loadUser(String uid) async {
    final doc = await _db.collection('users').doc(uid).get();
    final data = doc.data();
    return data == null ? null : _userFrom(uid, data);
  }

  AppUser _userFrom(String id, Map<String, dynamic> data) => AppUser(
        id: id,
        name: data['name'] as String? ?? '',
        username: data['username'] as String? ?? '',
        bio: data['bio'] as String? ?? '',
        photo: (data['photo'] as Blob?)?.bytes,
        hidesSeen: data['hidesSeen'] as bool? ?? false,
        hidesFriends: data['hidesFriends'] as bool? ?? false,
        isPublic: data['isPublic'] as bool? ?? false,
        banner: (data['banner'] as num?)?.toInt() ?? 0,
        note: data['note'] as String? ?? '',
        noteAt: data['noteAt'] == null ? null : _time(data['noteAt']),
        birthday: data['birthday'] as String? ?? '',
        isVerified: data['verified'] == true,
      );

  @override
  Future<void> setNote(String note) async {
    await _db.collection('users').doc(_uid).update(note.isEmpty
        ? {'note': FieldValue.delete(), 'noteAt': FieldValue.delete()}
        : {'note': note, 'noteAt': FieldValue.serverTimestamp()});
    _me = _me!.copyWith(note: note, noteAt: DateTime.now());
    People.instance.put(_me!);
    _authChanges.add(_me);
  }

  @override
  Future<void> updateProfile({
    required String name,
    required String bio,
    required Uint8List? photo,
    int banner = 0,
  }) async {
    final me = _me!;
    try {
      await _db.collection('users').doc(me.id).update({
        'name': name,
        'bio': bio,
        'photo': photo == null ? FieldValue.delete() : Blob(photo),
        // Only when it changes, so the rest still saves with older rules.
        if (banner != me.banner) 'banner': banner,
      });
    } on DbException catch (e) {
      throw ChatException(e.code == 'permission-denied'
          ? 'Firebase refused the change. Publish the new Firestore rules.'
          : 'Could not save your profile. Check your connection.');
    }
    // Same person, so the screens stay as they are and only redraw.
    _me = me.copyWith(name: name, bio: bio, photo: () => photo, banner: banner);
    _calls?.me = _me!;
    People.instance.put(_me!);
    _authChanges.add(_me);
    if (name != me.name) await _renameInChats(name);
  }

  // ------------------------------------------------------- public profiles

  CollectionReference _picturesOf(String userId) =>
      _db.collection('users').doc(userId).collection('pictures');

  /// Kept until you sign out, so opening a profile twice reads it once.
  final Map<String, List<ProfilePicture>> _pictures = {};

  static ChatException _profileError(DbException e) =>
      ChatException(e.code == 'permission-denied'
          ? 'Public profiles are not switched on yet.'
          : 'That did not go through. Check your connection.');

  @override
  Future<void> setPublic(bool isPublic) async {
    try {
      await _db.collection('users').doc(_uid).update({'isPublic': isPublic});
    } on DbException catch (e) {
      throw _profileError(e);
    }
    _me = _me!.copyWith(isPublic: isPublic);
    People.instance.put(_me!);
    _authChanges.add(_me);
  }

  @override
  Future<AppUser?> publicProfile(String username) async {
    final q = username.trim().toLowerCase().replaceFirst('@', '');
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(q)) return null;
    final found = unpack(await _server.call('public_profile', {'username': q}));
    if (found is! Map) return null;
    final id = found['id'] as String;
    _pictures[id] = _picturesFrom({
      for (final p in found['pictures'] as List)
        '${(p as Map)['id']}': (p['picture'] as Map).cast<String, dynamic>(),
    });
    return _userFrom(id, (found['profile'] as Map).cast<String, dynamic>())
        .copyWith(isPublic: true);
  }

  List<ProfilePicture> _picturesFrom(Map<String, Map<String, dynamic>> all) => [
        for (final e in all.entries)
          _orNull(() => ProfilePicture(
              id: e.key,
              bytes: (e.value['bytes'] as Blob).bytes,
              at: _time(e.value['at']))),
      ].nonNulls.toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  @override
  Future<List<ProfilePicture>> pictures(String userId) async {
    final known = _pictures[userId];
    if (known != null) return known;
    final found = await _picturesOf(userId).limit(ProfilePicture.max).get();
    return _pictures[userId] =
        _picturesFrom({for (final d in found.docs) d.id: d.data()});
  }

  @override
  Future<void> addPicture(Uint8List bytes) async {
    try {
      final mine = await pictures(_uid);
      final id = ProfilePicture.freeId(mine);
      if (id == null) {
        throw const ChatException('Your profile is full. Remove one first.');
      }
      await _picturesOf(_uid)
          .doc(id)
          .set({'bytes': Blob(bytes), 'at': FieldValue.serverTimestamp()});
      _pictures[_uid] = [
        ProfilePicture(id: id, bytes: bytes, at: DateTime.now()),
        ...mine,
      ];
    } on DbException catch (e) {
      throw _profileError(e);
    }
  }

  @override
  Future<void> removePicture(String pictureId) async {
    try {
      await _picturesOf(_uid).doc(pictureId).delete();
    } on DbException catch (e) {
      throw _profileError(e);
    }
    _pictures[_uid] = [
      for (final p in _pictures[_uid] ?? const <ProfilePicture>[])
        if (p.id != pictureId) p,
    ];
  }

  /// Every chat keeps a copy of its members' names.
  Future<void> _renameInChats(String name) async {
    final chats =
        await _conversations.where('members', arrayContains: _uid).get();
    await Future.wait([
      for (final chat in chats.docs)
        chat.reference.update({'names.$_uid': name}).catchError((Object _) {}),
    ]);
  }

  @override
  Future<void> signUp({
    required String name,
    required String username,
    required String email,
    required String password,
  }) async {
    try {
      await _server.signUp(email, password);
    } on DbException catch (e) {
      throw ChatException(_authMessage(e));
    }
    final uid = _server.session.value!.uid;
    _db.open();
    try {
      // Both documents are saved together or not at all. The security rules
      // refuse the save if somebody already owns the username.
      final batch = _db.batch();
      batch.set(_db.collection('usernames').doc(username), {'uid': uid});
      batch.set(_db.collection('users').doc(uid),
          {'name': name, 'username': username});
      await batch.commit().timeout(const Duration(seconds: 25));
    } catch (e) {
      try {
        await _server.call('delete_my_account', const {});
      } catch (_) {}
      _db.close();
      await _server.signOut();
      throw ChatException(e is DbException && e.code == 'permission-denied'
          ? 'That username is taken. Try another one.'
          : 'Could not create your account. Please try again.');
    }
    await _thankInviter();
    _setMe(AppUser(id: uid, name: name, username: username));
  }

  @override
  Future<bool> isUsernameTaken(String username) async =>
      (await _db.collection('usernames').doc(username).get()).exists;

  @override
  Future<void> signIn({required String email, required String password}) async {
    try {
      await _server.signIn(email, password);
    } on DbException catch (e) {
      throw ChatException(_authMessage(e));
    }
    _db.open();
    AppUser? profile;
    try {
      profile = await loadUser(_server.session.value!.uid);
    } on DbException {
      _db.close();
      await _server.signOut();
      throw const ChatException('Could not load your profile. Try again.');
    }
    if (profile == null) {
      _db.close();
      await _server.signOut();
      throw const ChatException('This account has no profile.');
    }
    _setMe(profile);
  }

  @override
  Future<void> signOut() async {
    await Push.instance.stop();
    try {
      await setOnline(false).timeout(const Duration(seconds: 3));
    } catch (_) {}
    _setMe(null);
    _db.close();
    await _server.signOut();
  }

  @override
  Future<void> resetPassword(String email) async {
    try {
      await _server.sendReset(email, pingAddress);
    } on DbException catch (e) {
      throw ChatException(_authMessage(e));
    }
  }

  @override
  Future<void> deleteAccount(String password) async {
    final me = _me!;
    await checkPassword(password);
    try {
      final chats =
          await _conversations.where('members', arrayContains: me.id).get();
      for (final doc in chats.docs) {
        final chat = _orNull(() => _conversationFrom(doc.id, doc.data()));
        await doc.reference.update({'names.${me.id}': 'Deleted account'});
        if (chat != null && chat.isGroup) await leaveGroup(chat);
      }
      final stories = await _storiesOf(me.id).get();
      for (final doc in stories.docs) {
        await deleteStory(_storyFrom(me.id, doc.id, doc.data()));
      }
      for (final doc in (await _blocks.get()).docs) {
        await doc.reference.delete();
      }
      final notes = await _feedback.where('from', isEqualTo: me.id).get();
      for (final doc in notes.docs) {
        await deleteFeedback(_feedbackFrom(doc.id, doc.data()));
      }
      await _forgetFriends();
      await _forgetFollows();
      for (final doc in (await _private.get()).docs) {
        await doc.reference.delete();
      }
      // Older rules don't know these yet.
      try {
        await communities.forgetMe();
        for (final doc in (await _saved.get()).docs) {
          await doc.reference.delete();
        }
        for (var i = 0; i < ProfilePicture.max; i++) {
          await _picturesOf(me.id).doc('$i').delete();
        }
      } on DbException catch (e) {
        if (!_isRefused(e)) rethrow;
      }
      await Push.instance.stop();
      final batch = _db.batch();
      batch.delete(_db.collection('presence').doc(me.id));
      batch.delete(_db.collection('usernames').doc(me.username));
      batch.delete(_db.collection('users').doc(me.id));
      await batch.commit();
      await _server.call('delete_my_account', const {});
    } on DbException catch (_) {
      Push.instance.start(_token, me.id).ignore();
      throw const ChatException(
          'Your account was not fully deleted. Please try again.');
    }
    _setMe(null);
    _db.close();
    await _server.signOut();
  }

  // ------------------------------------------------- blocking and reporting

  @override
  final ValueNotifier<Map<String, String>> blocked = ValueNotifier(const {});
  StreamSubscription<Object?>? _blocksSub;

  CollectionReference get _blocks =>
      _db.collection('users').doc(_uid).collection('blocks');

  @override
  Future<void> block(AppUser user) async {
    await _blocks
        .doc(user.id)
        .set({'name': user.name, 'at': FieldValue.serverTimestamp()});
    if (follows.value.following.contains(user.id)) await unfollow(user.id);
    if (follows.value.followers.containsKey(user.id)) {
      await removeFollower(user.id);
    }
    // Friends could see each other's stories, so that ends too.
    switch (friends.value.stateOf(user.id)) {
      case FriendState.friends:
        await removeFriend(user.id);
      case FriendState.asked || FriendState.askedMe:
        await dropRequest(user.id);
      case FriendState.none:
        break;
    }
  }

  @override
  Future<void> unblock(String userId) => _blocks.doc(userId).delete();

  @override
  Future<void> report({
    required String userId,
    required String reason,
    String conversationId = '',
    Message? message,
  }) =>
      _db.collection('reports').add({
        'from': _uid,
        'about': userId,
        'reason': reason,
        'conversationId': conversationId,
        'messageId': message?.id ?? '',
        'messageText': _short(message?.preview ?? ''),
        'at': FieldValue.serverTimestamp(),
      });

  // --------------------------------------------------------------- feedback

  CollectionReference get _feedback => _db.collection('feedback');

  @override
  Future<AdminView> adminView() async {
    Future<Map<String, dynamic>> ask(String name) async =>
        ((await _server.call(name, const {})) as Map).cast<String, dynamic>();
    final who = ask('admin_people')
        .then<AdminPeople?>(AdminPeople.from)
        .catchError((Object _) => null);
    return AdminView.from(await ask('admin_view'), await who);
  }

  @override
  Future<Announcement?> announcement() async {
    final found = await _server.call('announcement', const {});
    if (found is! Map) return null;
    return Announcement(
        id: (found['id'] as num).toInt(),
        words: found['words'] as String,
        at: DateTime.fromMicrosecondsSinceEpoch((found['at'] as num).toInt()));
  }

  @override
  Future<void> sendAnnouncement(String words) =>
      _server.call('admin_announce', {'words': words});

  @override
  Future<void> endAnnouncement() =>
      _server.call('admin_end_announcement', const {});

  @override
  Future<bool> isUpdating() async =>
      await _server.call('is_updating', const {}) == true;

  @override
  Future<void> setUpdating(bool value) =>
      _server.call('admin_set_updating', {'value': value});

  @override
  Future<List<AdminPerson>> adminEveryone(String search, int skip) async =>
      AdminPeople.list(await _server
          .call('admin_everyone', {'search': search, 'skip': skip}));

  @override
  Future<List<int>> adminWeek(String what) async => [
        for (final n in await _server.call('admin_week', {
          'what': what,
          'ahead': DateTime.now().timeZoneOffset.inMinutes,
        }) as List)
          (n as num).toInt(),
      ];

  @override
  Future<void> setVerified(String userId, bool value) =>
      _server.call('admin_verify', {'who': userId, 'value': value});

  @override
  Future<void> setReportDone(String id, bool done) =>
      _server.call('admin_report_done', {'report': id, 'value': done});

  @override
  Future<void> sendFeedback(NewFeedback note) {
    final doc = _feedback.doc();
    final photo = note.photo;
    final batch = _db.batch()
      ..set(doc, {
        'from': _uid,
        'name': _me!.name,
        'kind': note.kind.name,
        'text': note.text,
        'device': note.device,
        'hasPhoto': photo != null,
        'done': false,
        'at': FieldValue.serverTimestamp(),
      });
    // Apart, so the list stays quick to load.
    if (photo != null) {
      batch.set(doc.collection('media').doc('photo'), {'bytes': Blob(photo)});
    }
    return batch.commit();
  }

  @override
  Future<int?> openFeedback() async {
    if (!(await _db.collection('admins').doc(_uid).get()).exists) return null;
    final open = await _feedback.where('done', isEqualTo: false).count().get();
    return open.count ?? 0;
  }

  @override
  Stream<List<FeedbackNote>> feedback() => _live
      .follow(_feedback.orderBy('at', descending: true).limit(100).snapshots)
      .map((s) => [
            for (final doc in s.docs) _feedbackFrom(doc.id, doc.data()),
          ]);

  FeedbackNote _feedbackFrom(String id, Map<String, dynamic> d) => FeedbackNote(
        id: id,
        from: '${d['from']}',
        name: '${d['name'] ?? 'Someone'}',
        kind: FeedbackKind.of(d['kind']),
        text: '${d['text'] ?? ''}',
        device: '${d['device'] ?? ''}',
        hasPhoto: d['hasPhoto'] == true,
        isDone: d['done'] == true,
        at: (d['at'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );

  @override
  Future<Uint8List?> feedbackPhoto(String id) async {
    try {
      final doc =
          await _feedback.doc(id).collection('media').doc('photo').get();
      return (doc.data()?['bytes'] as Blob?)?.bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setFeedbackDone(FeedbackNote note, bool done) =>
      _feedback.doc(note.id).update({'done': done});

  @override
  Future<void> deleteFeedback(FeedbackNote note) {
    final doc = _feedback.doc(note.id);
    final batch = _db.batch();
    if (note.hasPhoto) batch.delete(doc.collection('media').doc('photo'));
    batch.delete(doc);
    return batch.commit();
  }

  // ---------------------------------------------------------- online status

  @override
  Future<void> setOnline(bool online) async {
    final me = _me;
    if (me == null || me.hidesSeen) return;
    await _db
        .collection('presence')
        .doc(me.id)
        .set({'open': online, 'at': FieldValue.serverTimestamp()});
  }

  @override
  Future<void> setHidesSeen(bool hides) async {
    final me = _me!;
    await _db.collection('users').doc(me.id).update({'hidesSeen': hides});
    if (hides) await _db.collection('presence').doc(me.id).delete();
    _me = me.copyWith(hidesSeen: hides);
    if (!hides) await setOnline(true);
  }

  @override
  Future<void> setHidesFriends(bool hides) async {
    await _db.collection('users').doc(_uid).update({'hidesFriends': hides});
    _me = _me!.copyWith(hidesFriends: hides);
  }

  // --------------------------------------------------------------- friends

  @override
  final ValueNotifier<Friends> friends = ValueNotifier(const Friends());
  final List<StreamSubscription<Object?>> _friendSubs = [];

  /// Who the friends of your friends are, by friend. Kept for a while,
  /// because reading it takes one request for each friend.
  Map<String, Set<String>>? _circle;
  DateTime _circleAt = DateTime.now();

  CollectionReference _friendsOf(String userId) =>
      _db.collection('users').doc(userId).collection('friends');

  CollectionReference get _requests => _db.collection('friendRequests');

  void _stopFriends() {
    for (final sub in _friendSubs) {
      sub.cancel();
    }
    _friendSubs.clear();
    _circle = null;
    friends.value = const Friends();
    follows.value = const Follows();
  }

  void _startFriends() {
    final uid = _uid;
    Set<String>? mine, incoming, sent;
    var refused = false;

    void changed() {
      if (_me?.id != uid) return;
      if (mine != null && !setEquals(mine, friends.value.ids)) _circle = null;
      friends.value = Friends(
        ids: mine ?? const {},
        incoming: incoming ?? const {},
        sent: sent ?? const {},
        isReady: mine != null && incoming != null && sent != null,
        isRefused: refused,
      );
    }

    void follow(Query query, void Function(QuerySnapshot) use) {
      _friendSubs.add(_live
          .follow(query.snapshots, retry: (e) => !_isRefused(e))
          .listen((s) {
        use(s);
        changed();
      }, onError: (Object e) {
        if (_isRefused(e)) refused = true;
        changed();
      }));
    }

    _startFollows();
    follow(_friendsOf(uid), (s) => mine = {for (final d in s.docs) d.id});
    follow(_requests.where('to', isEqualTo: uid), (s) {
      final docs = s.docs.toList()
        ..sort(
            (a, b) => _time(b.data()['at']).compareTo(_time(a.data()['at'])));
      incoming = {for (final d in docs) d.data()['from'] as String};
    });
    follow(_requests.where('from', isEqualTo: uid),
        (s) => sent = {for (final d in s.docs) d.data()['to'] as String});
  }

  // ------------------------------------------------------------- followers

  @override
  final ValueNotifier<Follows> follows = ValueNotifier(const Follows());

  CollectionReference get _follows => _db.collection('follows');

  void _startFollows() {
    final uid = _uid;
    void listen(
        String mySide, Follows Function(List<Map<String, dynamic>>) use) {
      final query = _follows.where(mySide, isEqualTo: uid);
      _friendSubs.add(_live
          .follow(query.snapshots, retry: (e) => !_isRefused(e))
          .listen((s) {
        if (_me?.id == uid) {
          follows.value = use([for (final d in s.docs) d.data()]);
        }
      }, onError: (Object e) {
        if (_isRefused(e)) follows.value = const Follows(isRefused: true);
      }));
    }

    listen(
        'from',
        (all) => Follows(
            following: {for (final d in all) d['to'] as String},
            followers: follows.value.followers));
    listen('to', (all) {
      all.sort((a, b) => _time(b['at']).compareTo(_time(a['at'])));
      return Follows(following: follows.value.following, followers: {
        for (final d in all) d['from'] as String: _time(d['at'])
      });
    });
  }

  @override
  Future<void> follow(String userId) => _follows.doc('${_uid}_$userId').set({
        'from': _uid,
        'to': userId,
        'at': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> unfollow(String userId) =>
      _follows.doc('${_uid}_$userId').delete();

  @override
  Future<void> removeFollower(String userId) =>
      _follows.doc('${userId}_$_uid').delete();

  @override
  Future<(int, int)> followCounts(String userId) async {
    final counts = await Future.wait([
      for (final side in ['to', 'from'])
        _follows.where(side, isEqualTo: userId).count().get(),
    ]);
    return (counts[0].count ?? 0, counts[1].count ?? 0);
  }

  @override
  Future<List<String>> followList(String userId,
      {required bool followers}) async {
    final found = await _follows
        .where(followers ? 'to' : 'from', isEqualTo: userId)
        .limit(200)
        .get();
    return [
      for (final d in found.docs) d.data()[followers ? 'from' : 'to'] as String,
    ];
  }

  /// Before deleting the account.
  Future<void> _forgetFollows() async {
    final now = follows.value;
    if (now.isRefused) return; // Older rules, so there is nothing saved.
    for (final id in now.following) {
      await unfollow(id);
    }
    for (final id in now.followers.keys) {
      await removeFollower(id);
    }
  }

  bool _isRefused(Object e) =>
      e is DbException && e.code == 'permission-denied';

  @override
  Future<void> addFriend(String userId) {
    if (friends.value.incoming.contains(userId)) {
      // Both people get the other one in their list, or neither does.
      final batch = _db.batch();
      final at = {'at': FieldValue.serverTimestamp()};
      batch.set(_friendsOf(_uid).doc(userId), at);
      batch.set(_friendsOf(userId).doc(_uid), at);
      batch.delete(_requests.doc('${userId}_$_uid'));
      // You may both have asked at the same moment.
      if (friends.value.sent.contains(userId)) {
        batch.delete(_requests.doc('${_uid}_$userId'));
      }
      return batch.commit();
    }
    return _requests.doc('${_uid}_$userId').set({
      'from': _uid,
      'to': userId,
      'at': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> dropRequest(String userId) async {
    if (friends.value.incoming.contains(userId)) {
      await _requests.doc('${userId}_$_uid').delete();
    }
    if (friends.value.sent.contains(userId)) {
      await _requests.doc('${_uid}_$userId').delete();
    }
  }

  @override
  Future<void> removeFriend(String userId) {
    final batch = _db.batch();
    batch.delete(_friendsOf(_uid).doc(userId));
    batch.delete(_friendsOf(userId).doc(_uid));
    // A request left over would make you friends again.
    final now = friends.value;
    if (now.incoming.contains(userId)) {
      batch.delete(_requests.doc('${userId}_$_uid'));
    }
    if (now.sent.contains(userId)) {
      batch.delete(_requests.doc('${_uid}_$userId'));
    }
    return batch.commit();
  }

  /// Before deleting the account.
  Future<void> _forgetFriends() async {
    final now = friends.value;
    if (now.isRefused) return; // Older rules, so there is nothing saved.
    for (final id in now.ids) {
      await removeFriend(id);
    }
    for (final id in {...now.incoming, ...now.sent}) {
      await dropRequest(id);
    }
  }

  static const _maxCircle = 25;

  Future<Map<String, Set<String>>> _loadCircle() async {
    final known = _circle;
    if (known != null &&
        DateTime.now().difference(_circleAt) < const Duration(minutes: 10)) {
      return known;
    }
    // A limit, so that people with many friends don't wait for this.
    final some = (friends.value.ids.toList()..shuffle()).take(_maxCircle);
    final lists = await Future.wait([
      for (final id in some)
        _friendsOf(id)
            .limit(30)
            .get()
            .then((s) => {for (final d in s.docs) d.id})
            // Somebody who keeps their list private.
            .catchError((Object _) => <String>{}),
    ]);
    _circleAt = DateTime.now();
    return _circle = {for (final (i, id) in some.indexed) id: lists[i]};
  }

  @override
  Future<List<String>> mutualsWith(String userId) async {
    final mine = friends.value.ids.where((id) => id != userId).toList();
    // Asks some of them about this one person. Every one counts as a read.
    final known = await Future.wait([
      for (final id in mine.take(25))
        _friendsOf(id)
            .doc(userId)
            .get()
            .then((doc) => doc.exists)
            // Somebody who keeps their list private.
            .catchError((Object _) => false),
    ]);
    return [
      for (final (i, knows) in known.indexed)
        if (knows) mine[i],
    ];
  }

  @override
  Future<List<Suggestion>> quickAdd(List<Conversation> mine) async {
    const wanted = 50;
    bool canAdd(String id) =>
        id != _uid &&
        !blocked.value.containsKey(id) &&
        friends.value.stateOf(id) == FriendState.none;

    final mutuals = <String, List<String>>{};
    for (final entry in (await _loadCircle()).entries) {
      for (final id in entry.value.where(canAdd)) {
        (mutuals[id] ??= []).add(entry.key);
      }
    }
    final chatted = <String>{}, grouped = <String>{};
    for (final chat in mine) {
      (chat.isGroup ? grouped : chatted)
          .addAll(chat.othersThan(_uid).where(canAdd));
    }
    int score(String id) =>
        (mutuals[id]?.length ?? 0) * 3 +
        (chatted.contains(id) ? 4 : 0) +
        (grouped.contains(id) ? 2 : 0);
    final best = {...mutuals.keys, ...chatted, ...grouped}.toList()
      ..sort((a, b) => score(b).compareTo(score(a)));

    final users = await Future.wait(best.take(wanted).map(loadUser));
    final found = [
      for (final user in users)
        if (user != null)
          Suggestion(
            user,
            chatted.contains(user.id)
                ? 'You have chatted'
                : grouped.contains(user.id)
                    ? 'In a group with you'
                    : 'On Ping',
            mutuals: mutuals[user.id] ?? const [],
          ),
    ];
    if (found.length < wanted) {
      final known = {for (final s in found) s.user.id};
      found.addAll(await _somePeople(
          wanted - found.length, (id) => canAdd(id) && !known.contains(id)));
    }
    for (final s in found) {
      People.instance.put(s.user);
    }
    return found;
  }

  @override
  Future<List<String>> referrals() async => [
        for (final id
            in await _server.call('my_referrals', const {}) as List? ??
                const [])
          '$id',
      ];

  /// Tells the server whose link this new account came from.
  Future<void> _thankInviter() async {
    final by = Referral.instance.by;
    if (by == null) return;
    try {
      await _server
          .call('refer', {'username': by}).timeout(const Duration(seconds: 15));
      await Referral.instance.clear();
    } catch (_) {} // Only the count is missing then.
  }

  @override
  Stream<List<PastCall>> pastCalls() {
    final uid = _uid;
    final found = <String, List<PastCall>>{};
    final subs = <StreamSubscription<Object?>>[];
    late final StreamController<List<PastCall>> out;

    void follow(String mySide, String otherSide) {
      final latest = _db
          .collection('calls')
          .where(mySide, isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(40);
      subs.add(_live
          .follow(latest.snapshots, retry: (e) => !_isRefused(e))
          .listen((s) {
        found[mySide] = [
          for (final doc in s.docs)
            _orNull(() => PastCall(
                  id: doc.id,
                  otherId: doc.data()[otherSide] as String? ?? '',
                  wasMine: mySide == 'callerId',
                  video: doc.data()['video'] as bool? ?? false,
                  status: doc.data()['status'] as String? ?? 'ended',
                  at: _time(doc.data()['createdAt']),
                  name: mySide == 'callerId'
                      ? ''
                      : doc.data()['callerName'] as String? ?? '',
                )),
        ].nonNulls.toList();
        out.add([for (final list in found.values) ...list]
          ..sort((a, b) => b.at.compareTo(a.at)));
      }, onError: out.addError));
    }

    out = StreamController<List<PastCall>>(
      onListen: () {
        follow('callerId', 'calleeId');
        follow('calleeId', 'callerId');
      },
      onCancel: () => Future.wait([for (final sub in subs) sub.cancel()]),
    );
    return out.stream;
  }

  @override
  Stream<Presence?> presence(String userId) =>
      _db.collection('presence').doc(userId).snapshots().map((doc) {
        final d = doc.data();
        return d == null
            ? null
            : Presence(isOpen: d['open'] == true, at: _time(d['at']));
      });

  String _authMessage(DbException e) => switch (e.code) {
        'email-already-in-use' => 'An account already uses that email.',
        'invalid-email' => 'That email address is not valid.',
        'weak-password' => 'Choose a stronger password.',
        'throwaway-email' => 'Use an email address that you keep.',
        'not-human' =>
          'We could not check that you are a person. Please try again.',
        'invalid-credential' => 'Wrong email or password.',
        'unavailable' => 'No internet connection.',
        'too-many-requests' =>
          'Too many attempts. Wait a little and try again.',
        _ => 'Something went wrong. Please try again.',
      };

  // A server time is null for a moment on the phone that wrote it.
  DateTime _time(Object? value) =>
      value is Timestamp ? value.toDate() : DateTime.now();

  Map<String, DateTime> _times(Object? value) => {
        for (final e in (value as Map? ?? const {}).entries)
          e.key as String: _time(e.value),
      };

  /// Null for something another app saved in a broken form, so that one bad
  /// chat or message can't hide all the others.
  T? _orNull<T>(T Function() read) {
    try {
      return read();
    } catch (_) {
      return null;
    }
  }

  Conversation _conversationFrom(String id, Map<String, dynamic> d) {
    return Conversation(
      id: id,
      members: List<String>.from(d['members'] as List),
      names: Map<String, String>.from(d['names'] as Map),
      isGroup: d['isGroup'] as bool? ?? false,
      title: d['title'] as String? ?? '',
      lastText: d['lastText'] as String? ?? '',
      lastSenderId: d['lastSenderId'] as String? ?? '',
      updatedAt: _time(d['updatedAt']),
      unread: {
        for (final e in (d['unread'] as Map? ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      },
      lastRead: _times(d['lastRead']),
      typing: _times(d['typing']),
      spoke: {...(d['spoke'] as Map? ?? const {}).keys.cast<String>()},
      themeId: d['theme'] as String? ?? '',
      vanishAfter: d['vanishAfter'] is num
          ? Duration(seconds: (d['vanishAfter'] as num).toInt())
          : null,
      call: _callFrom(d['groupCall']),
      admin: d['admin'] as String?,
      photoAt: (d['photoAt'] as num?)?.toInt(),
      pinnedBy: {...(d['pinned'] as Map? ?? const {}).keys.cast<String>()},
      mutedBy: {...(d['muted'] as Map? ?? const {}).keys.cast<String>()},
      archivedBy: {...(d['archived'] as Map? ?? const {}).keys.cast<String>()},
      streak: _orNull<Streak?>(() => _streakFrom(d['streak'])),
    );
  }

  Streak? _streakFrom(Object? value) => value is! Map
      ? null
      : Streak(
          count: (value['count'] as num?)?.toInt() ?? 0,
          day: (value['day'] as num?)?.toInt() ?? 0,
          days: _numbers(value['days']),
        );

  Map<String, int> _numbers(Object? value) => {
        for (final e in (value as Map? ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      };

  Poll? _pollFrom(Object? value) => value is! Map
      ? null
      : Poll(
          question: value['question'] as String,
          options: List<String>.from(value['options'] as List));

  Event? _eventFrom(Object? value) => value is! Map
      ? null
      : Event(
          title: value['title'] as String,
          place: value['place'] as String? ?? '',
          at: (value['at'] as Timestamp).toDate());

  PlayInfo? _playFrom(Object? value) {
    if (value is! Map) return null;
    final kind = PlayKind.byName(value['kind']);
    return kind == null
        ? null
        : PlayInfo(id: value['id'] as String, kind: kind);
  }

  GroupCallInfo? _callFrom(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    if (id is! String || id.isEmpty) return null;
    return GroupCallInfo(
      id: id,
      startedBy: value['by'] as String? ?? '',
      video: value['video'] as bool? ?? false,
      startedAt: _time(value['startedAt']),
      aliveAt: _time(value['aliveAt']),
    );
  }

  Gif? _gifFrom(Object? value) {
    if (value is! Map) return null;
    double size(String key) =>
        ((value[key] as num?)?.toDouble() ?? 200).clamp(40, 1000).toDouble();
    return Gif(
        url: value['url'] as String? ?? '',
        width: size('width'),
        height: size('height'));
  }

  VoiceNote? _voiceFrom(Object? value) {
    if (value is! Map) return null;
    return VoiceNote(
      length: Duration(milliseconds: (value['ms'] as num?)?.toInt() ?? 0),
      bars: [
        for (final bar in value['bars'] as List? ?? const [])
          (bar as num).toInt(),
      ],
      parts: (value['parts'] as num?)?.toInt() ?? 1,
    );
  }

  GameCard? _gameFrom(Object? value) {
    if (value is! Map) return null;
    final step = GameStep.values.asNameMap()[value['step']];
    return step == null
        ? null
        : GameCard(step, answers: value['answers'] as String? ?? '');
  }

  Message _messageFrom(DocumentSnapshot doc) {
    final d = doc.data()!;
    return Message(
      id: doc.id,
      senderId: d['senderId'] as String,
      sentAt: _time(d['sentAt']),
      text: d['text'] as String? ?? '',
      image: (d['image'] as Blob?)?.bytes,
      isOnce: d['once'] as bool? ?? false,
      game: _gameFrom(d['game']),
      openedBy: {...(d['opened'] as Map? ?? const {}).keys.cast<String>()},
      sticker: d['sticker'] as String?,
      gif: _gifFrom(d['gif']),
      voice: _voiceFrom(d['voice']),
      poll: _orNull<Poll?>(() => _pollFrom(d['poll'])),
      event: _orNull<Event?>(() => _eventFrom(d['event'])),
      play: _orNull<PlayInfo?>(() => _playFrom(d['play'])),
      votes: _orNull(() => _numbers(d['votes'])) ?? const {},
      replyText: d['replyText'] as String?,
      replySenderId: d['replySenderId'] as String?,
      reactions: Map<String, String>.from(d['reactions'] as Map? ?? const {}),
      isNotice: d['notice'] as bool? ?? false,
      isEdited: d['edited'] as bool? ?? false,
      unsent: d['unsent'] as bool? ?? false,
      expiresAt: (d['expiresAt'] as Timestamp?)?.toDate(),
      pending: doc.metadata.hasPendingWrites,
    );
  }

  final _chatList = SharedList<Conversation>();

  @override
  Stream<List<Conversation>> conversations() {
    final mine = _conversations.where('members', arrayContains: _uid);
    return _live
        .follow(() => mine.snapshots(includeMetadataChanges: true))
        .map((s) {
      final list = [
        for (final d in s.docs)
          _orNull(() => _conversationFrom(d.id, d.data())),
      ].nonNulls.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      _chatList.put(list);
      return list;
    });
  }

  Future<void>? _refreshing;

  @override
  Future<void> refresh() =>
      _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<void> _refresh() async {
    // Asks the server itself, so this only succeeds if we are really online.
    Future<void> ask(int seconds) => _conversations
        .where('members', arrayContains: _uid)
        .limit(1)
        .get(const GetOptions(source: Source.server))
        .timeout(Duration(seconds: seconds));

    // A phone that slept can keep a dead connection open for a while. Not
    // during a call, which is set up over the same connection.
    var works = true;
    try {
      await ask(4);
    } catch (_) {
      works = false;
    }
    if (!(_calls?.busy ?? false)) {
      works ? _db.line.check() : _db.reconnect();
    }
    _live.restartStopped();
    if (friends.value.isRefused || follows.value.isRefused) {
      _stopFriends();
      _startFriends();
    }
    if (!works) await ask(12);
  }

  @override
  Stream<Conversation?> conversation(String id) => _chatList.follow(
      (chat) => chat.id == id,
      () => _live.follow(_conversations.doc(id).snapshots).map((doc) {
            final data = doc.data();
            return data == null ? null : _conversationFrom(doc.id, data);
          }));

  @override
  Stream<List<Message>> messages(String conversationId, {required int limit}) =>
      _openMessages.follow(
          '$conversationId $limit', () => _loadMessages(conversationId, limit));

  final _openMessages = KeptStreams<List<Message>>();

  Stream<List<Message>> _loadMessages(String conversationId, int limit) {
    final newest = _conversations
        .doc(conversationId)
        .collection('messages')
        .orderBy('sentAt', descending: true)
        .limit(limit);
    return _live
        .follow(() => newest.snapshots(includeMetadataChanges: true))
        .map((s) => s.docs
            .map((d) => _orNull(() => _messageFrom(d)))
            .nonNulls
            .toList());
  }

  @override
  Future<List<AppUser>> searchUsers(String query) async {
    final q = query.trim().toLowerCase().replaceFirst('@', '');
    if (q.isEmpty) return [];
    final List<AppUser> found;
    try {
      final ids = await _server.call('search_people', {'search': q}) as List;
      found = (await Future.wait([for (final id in ids) loadUser('$id')]))
          .nonNulls
          .toList();
    } on DbException catch (e) {
      if (e.isPassing) rethrow;
      return _searchUsernames(q);
    }
    return found
      ..forEach(People.instance.put)
      ..removeWhere((u) => blocked.value.containsKey(u.id));
  }

  /// For a database that can't search by name yet.
  Future<List<AppUser>> _searchUsernames(String q) async {
    final result = await _db
        .collection('users')
        .where('username', isGreaterThanOrEqualTo: q)
        .where('username', isLessThan: '$q\uf8ff')
        .limit(20)
        .get();
    return result.docs
        .where((d) => d.id != _uid)
        .map((d) => _userFrom(d.id, d.data()))
        .toList()
      ..forEach(People.instance.put)
      ..removeWhere((u) => blocked.value.containsKey(u.id));
  }

  @override
  Future<AppUser?> findByUsername(String username) async {
    final q = username.trim().toLowerCase().replaceFirst('@', '');
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(q)) return null;
    final result = await _db
        .collection('users')
        .where('username', isEqualTo: q)
        .limit(1)
        .get();
    final doc = result.docs.firstOrNull;
    return doc == null ? null : _userFrom(doc.id, doc.data());
  }

  @override
  Future<List<Suggestion>> suggestedPeople(List<Conversation> mine) async {
    const wanted = 12;
    bool isNew(String id) =>
        id != _uid &&
        !blocked.value.containsKey(id) &&
        !mine.any((c) => c.isChatWith(id));

    // First, people from your groups.
    final groupIds = {
      for (final c in mine)
        if (c.isGroup) ...c.members.where(isNew),
    }.take(wanted);
    final groupDocs = await Future.wait(
        groupIds.map((id) => _db.collection('users').doc(id).get()));
    final found = <String, Suggestion>{
      for (final doc in groupDocs)
        if (doc.data() != null)
          doc.id:
              Suggestion(_userFrom(doc.id, doc.data()!), 'In a group with you'),
    };

    if (found.length < wanted) {
      for (final s in await _somePeople(
          wanted - found.length, (id) => isNew(id) && !found.containsKey(id))) {
        found[s.user.id] = s;
      }
    }
    for (final s in found.values) {
      People.instance.put(s.user);
    }
    return found.values.toList();
  }

  /// Other people on Ping. Starting from a random id gives everyone a fair
  /// chance of being suggested, without reading the whole user list.
  Future<List<Suggestion>> _somePeople(
      int wanted, bool Function(String id) fits) async {
    final found = <String, Suggestion>{};
    void addAll(QuerySnapshot result) {
      for (final doc in result.docs) {
        if (found.length < wanted && fits(doc.id)) {
          found.putIfAbsent(doc.id,
              () => Suggestion(_userFrom(doc.id, doc.data()), 'On Ping'));
        }
      }
    }

    const letters =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random();
    final start =
        List.generate(4, (_) => letters[random.nextInt(letters.length)]).join();
    final byId = _db.collection('users');
    // Some of them don't fit, mostly because they are friends already.
    final page =
        wanted <= 5 ? 12 : min(120, wanted + friends.value.ids.length + 15);
    addAll(await byId.startAtId(start).limit(page).get());
    if (found.length < wanted) addAll(await byId.limit(page).get());
    return found.values.toList();
  }

  @override
  Future<String> openConversation(List<AppUser> others,
      {String title = ''}) async {
    final isGroup = others.length > 1;
    final members = [_uid, ...others.map((u) => u.id)]..sort();
    // Two people always share one fixed id, so they can't get two chats.
    final ref =
        isGroup ? _conversations.doc() : _conversations.doc(members.join('_'));
    if (!isGroup && (await ref.get()).exists) return ref.id;
    await ref.set({
      'members': members,
      'names': {_uid: _me!.name, for (final u in others) u.id: u.name},
      'isGroup': isGroup,
      'title': title,
      if (isGroup) 'admin': _uid,
      'lastText': '',
      'lastSenderId': '',
      'updatedAt': FieldValue.serverTimestamp(),
      'unread': <String, int>{},
      'lastRead': <String, Object>{},
      'typing': <String, Object>{},
    });
    return ref.id;
  }

  /// Firestore documents can't be larger than 1 MB.
  static const _pieceSize = 600 * 1024;

  @override
  Future<void> sendMessage(Conversation conversation, Draft draft) async {
    final ref = _conversations.doc(conversation.id);
    final message = ref.collection('messages').doc();
    final batch = _db.batch();
    final replyTo = draft.replyTo;
    final gif = draft.gif;
    final voice = draft.voice;
    final vanish = conversation.vanishAfter;
    final pieces = voice == null
        ? const <Uint8List>[]
        : [
            for (var i = 0; i < voice.sound.length; i += _pieceSize)
              voice.sound.sublist(i, min(i + _pieceSize, voice.sound.length)),
          ];

    batch.set(message, {
      'senderId': _uid,
      'text': draft.text,
      'sentAt': FieldValue.serverTimestamp(),
      'reactions': <String, String>{},
      'unsent': false,
      if (draft.isNotice) 'notice': true,
      if (draft.game != null)
        'game': {
          'step': draft.game!.step.name,
          'answers': draft.game!.answers,
        },
      if (draft.isOnce)
        'once': true
      else if (draft.image != null)
        'image': Blob(draft.image!),
      if (draft.sticker != null) 'sticker': draft.sticker,
      if (gif != null)
        'gif': {'url': gif.url, 'width': gif.width, 'height': gif.height},
      if (voice != null)
        'voice': {
          'ms': voice.note.length.inMilliseconds,
          'bars': voice.note.bars,
          'parts': pieces.length,
        },
      if (draft.poll != null)
        'poll': {
          'question': draft.poll!.question,
          'options': draft.poll!.options,
        },
      if (draft.event != null)
        'event': {
          'title': draft.event!.title,
          'place': draft.event!.place,
          'at': Timestamp.fromDate(draft.event!.at),
        },
      if (draft.play != null)
        'play': {'id': draft.play!.id, 'kind': draft.play!.kind.name},
      if (draft.poll != null || draft.event != null) 'votes': <String, int>{},
      if (replyTo != null) 'replyText': _short(replyTo.preview),
      if (replyTo != null) 'replySenderId': replyTo.senderId,
      if (vanish != null)
        'expiresAt': Timestamp.fromDate(DateTime.now().add(vanish)),
    });
    if (draft.isOnce) {
      batch.set(message.collection('media').doc('once'),
          {'bytes': Blob(draft.image!)});
    }
    for (var i = 0; i < pieces.length; i++) {
      batch.set(message.collection('media').doc('voice$i'),
          {'bytes': Blob(pieces[i])});
    }
    batch.update(ref, {
      // The chat list would otherwise keep showing a message that is gone.
      'lastText': vanish != null && !draft.isNotice
          ? 'Disappearing message'
          : _short(draft.preview),
      'lastSenderId': _uid,
      'updatedAt': FieldValue.serverTimestamp(),
      'typing.$_uid': FieldValue.delete(),
      if (!draft.isNotice) 'spoke.$_uid': true,
      for (final id in conversation.othersThan(_uid))
        'unread.$id': FieldValue.increment(1),
      // Whoever writes has read the rest. Here it costs nothing extra.
      'unread.$_uid': 0,
      'lastRead.$_uid': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    announce(_token, {'chat': conversation.id, 'message': message.id}).ignore();
    if (!conversation.isGroup && !draft.isNotice && _me != null) {
      _keepStreak(conversation);
    }
  }

  /// Saved apart from the message, which must arrive either way.
  void _keepStreak(Conversation chat) {
    final other = chat.othersThan(_uid).first;
    final before = chat.streak ?? const Streak();
    final next = before.after(_uid, other, Streak.today);
    if (next == null) return;
    _conversations.doc(chat.id).update({
      'streak.days.$_uid': next.days[_uid],
      if (next.day != before.day) ...{
        'streak.count': next.count,
        'streak.day': next.day,
      },
    }).ignore();
  }

  @override
  Future<Uint8List> loadVoice(String conversationId, Message message) async {
    final media = _conversations
        .doc(conversationId)
        .collection('messages')
        .doc(message.id)
        .collection('media');
    final docs = await Future.wait([
      for (var i = 0; i < message.voice!.parts; i++) media.doc('voice$i').get(),
    ]);
    final sound = BytesBuilder();
    for (final doc in docs) {
      sound.add((doc.data()!['bytes'] as Blob).bytes);
    }
    return sound.toBytes();
  }

  @override
  Future<void> setTheme(String conversationId, String themeId) =>
      _conversations.doc(conversationId).update({'theme': themeId});

  @override
  Future<void> setVanishAfter(String conversationId, Duration? value) =>
      _conversations.doc(conversationId).update({
        'vanishAfter': value == null ? FieldValue.delete() : value.inSeconds,
      });

  /// Messages already being deleted, so nothing is deleted twice.
  final Set<String> _clearing = {};

  @override
  Future<void> clearExpired(
      String conversationId, List<Message> messages) async {
    final gone = messages.where((m) => _clearing.add(m.id)).toList();
    if (gone.isEmpty) return;
    final all = _conversations.doc(conversationId).collection('messages');
    // A few at a time, because the rules look things up for each one.
    for (var i = 0; i < gone.length; i += 8) {
      final some = gone.skip(i).take(8).toList();
      final batch = _db.batch();
      for (final m in some) {
        _deleteMedia(batch, all.doc(m.id), m);
        batch.delete(all.doc(m.id));
      }
      try {
        await batch.commit();
      } catch (_) {
        // The other person's phone may have deleted them first. If not, they
        // can be tried again in a while.
        Timer(const Duration(minutes: 1),
            () => _clearing.removeAll(some.map((m) => m.id)));
      }
    }
  }

  @override
  Future<Uint8List> openOnce(Conversation conversation, Message message) async {
    final doc = _conversations
        .doc(conversation.id)
        .collection('messages')
        .doc(message.id);
    final media = doc.collection('media').doc('once');
    final Uint8List photo;
    try {
      final saved = await media.get(const GetOptions(source: Source.server));
      photo = (saved.data()!['bytes'] as Blob).bytes;
    } on DbException catch (e) {
      throw ChatException(e.code == 'permission-denied'
          ? 'This photo was already opened.'
          : 'Could not load the photo. Check your connection.');
    }
    // Marked as opened before it is shown, so closing Ping is no way around
    // it. The last person to open it also deletes it.
    final opened = {...message.openedBy, _uid};
    final batch = _db.batch()..update(doc, {'opened.$_uid': true});
    if (conversation.othersThan(message.senderId).every(opened.contains)) {
      batch.delete(media);
    }
    await batch.commit();
    return photo;
  }

  void _deleteMedia(WriteBatch batch, DocumentReference ref, Message message) {
    if (message.isOnce) batch.delete(ref.collection('media').doc('once'));
    for (var i = 0; i < (message.voice?.parts ?? 0); i++) {
      batch.delete(ref.collection('media').doc('voice$i'));
    }
  }

  String _short(String text) {
    final runes = text.runes;
    return runes.length <= 120
        ? text
        : '${String.fromCharCodes(runes.take(120))}…';
  }

  @override
  Future<void> react(String conversationId, Message message, String? emoji) {
    return _conversations
        .doc(conversationId)
        .collection('messages')
        .doc(message.id)
        .update({'reactions.$_uid': emoji ?? FieldValue.delete()});
  }

  @override
  Future<void> vote(String conversationId, Message message, int? option) =>
      _conversations
          .doc(conversationId)
          .collection('messages')
          .doc(message.id)
          .update({'votes.$_uid': option ?? FieldValue.delete()});

  @override
  Future<void> unsend(String conversationId, Message message,
      {required bool isLatest}) {
    final ref = _conversations.doc(conversationId);
    final batch = _db.batch();
    final doc = ref.collection('messages').doc(message.id);
    _deleteMedia(batch, doc, message);
    batch.update(doc, {
      'unsent': true,
      'text': '',
      'image': FieldValue.delete(),
      'once': FieldValue.delete(),
      'opened': FieldValue.delete(),
      'sticker': FieldValue.delete(),
      'gif': FieldValue.delete(),
      'voice': FieldValue.delete(),
      'poll': FieldValue.delete(),
      'votes': FieldValue.delete(),
      'event': FieldValue.delete(),
      'play': FieldValue.delete(),
      'replyText': FieldValue.delete(),
      'replySenderId': FieldValue.delete(),
      'reactions': <String, String>{},
    });
    if (isLatest) batch.update(ref, {'lastText': 'Message unsent'});
    return batch.commit();
  }

  @override
  Future<void> editMessage(
    Conversation conversation,
    Message message,
    String text, {
    required bool isLatest,
  }) {
    final ref = _conversations.doc(conversation.id);
    final batch = _db.batch();
    batch.update(ref.collection('messages').doc(message.id),
        {'text': text, 'edited': true});
    if (isLatest && message.expiresAt == null) {
      batch.update(ref, {'lastText': _short(text)});
    }
    return batch.commit();
  }

  @override
  Future<List<Message>> history(String conversationId,
      {Message? before, required int count}) async {
    final messages = _conversations.doc(conversationId).collection('messages');
    var query = messages.orderBy('sentAt', descending: true).limit(count);
    if (before != null) {
      query = query.startAfterDocument(await messages.doc(before.id).get());
    }
    final found = (await query.get()).docs;
    return found.map((d) => _orNull(() => _messageFrom(d))).nonNulls.toList();
  }

  @override
  Future<void> setPinned(String conversationId, bool pinned) =>
      _conversations.doc(conversationId).update({
        'pinned.$_uid': pinned ? true : FieldValue.delete(),
      });

  @override
  Future<void> setMuted(String conversationId, bool muted) =>
      _conversations.doc(conversationId).update({
        'muted.$_uid': muted ? true : FieldValue.delete(),
      });

  @override
  Future<void> setArchived(String conversationId, bool archived) =>
      _conversations.doc(conversationId).update({
        'archived.$_uid': archived ? true : FieldValue.delete(),
      });

  // ----------------------------------------------------------------- groups

  @override
  Future<void> renameGroup(Conversation group, String title) =>
      _conversations.doc(group.id).update({'title': title});

  @override
  Future<void> setGroupPhoto(Conversation group, Uint8List? photo) {
    final ref = _conversations.doc(group.id);
    final file = ref.collection('media').doc('photo');
    final batch = _db.batch();
    // Kept apart from the group itself, which changes with every message.
    photo == null
        ? batch.delete(file)
        : batch.set(file, {'bytes': Blob(photo)});
    batch.update(ref, {
      'photoAt': photo == null
          ? FieldValue.delete()
          : DateTime.now().millisecondsSinceEpoch,
    });
    return batch.commit();
  }

  @override
  Future<Uint8List?> loadGroupPhoto(String conversationId) async {
    final doc = await _conversations
        .doc(conversationId)
        .collection('media')
        .doc('photo')
        .get();
    return (doc.data()?['bytes'] as Blob?)?.bytes;
  }

  @override
  Future<void> addToGroup(Conversation group, List<AppUser> people) =>
      _conversations.doc(group.id).update({
        'members': FieldValue.arrayUnion([for (final u in people) u.id]),
        for (final u in people) 'names.${u.id}': u.name,
      });

  @override
  Future<void> removeFromGroup(Conversation group, String userId) =>
      _conversations.doc(group.id).update({
        'members': FieldValue.arrayRemove([userId]),
      });

  @override
  Future<void> leaveGroup(Conversation group) {
    final others = group.othersThan(_uid);
    return _conversations.doc(group.id).update({
      'members': FieldValue.arrayRemove([_uid]),
      if (group.adminId == _uid && others.isNotEmpty) 'admin': others.first,
    });
  }

  @override
  Future<void> markRead(String conversationId) {
    return _conversations.doc(conversationId).update({
      'unread.$_uid': 0,
      'lastRead.$_uid': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> setTyping(String conversationId, bool typing) {
    return _conversations.doc(conversationId).update({
      'typing.$_uid':
          typing ? FieldValue.serverTimestamp() : FieldValue.delete(),
    });
  }

  // ---------------------------------------------------------------- stories

  CollectionReference _storiesOf(String userId) =>
      _db.collection('users').doc(userId).collection('stories');

  Story _storyFrom(String ownerId, String id, Map<String, dynamic> d) => Story(
        id: id,
        ownerId: ownerId,
        createdAt: _time(d['createdAt']),
        expiresAt: _time(d['expiresAt']),
        text: d['text'] as String? ?? '',
        color: (d['color'] as num?)?.toInt() ?? 0,
        hasPhoto: d['hasPhoto'] as bool? ?? false,
      );

  @override
  Stream<List<Story>> stories(Set<String> people) {
    final found = <String, List<Story>>{};
    final subs = <StreamSubscription<Object?>>[];
    late final StreamController<List<Story>> out;
    void send() => out.add([
          for (final list in found.values) ...list,
        ]..sort((a, b) => a.createdAt.compareTo(b.createdAt)));

    out = StreamController<List<Story>>(
      onListen: () {
        final now = Timestamp.now();
        for (final id in {_uid, ...people}) {
          final current = _storiesOf(id).where('expiresAt', isGreaterThan: now);
          subs.add(_live
              .follow(current.snapshots,
                  // Not shared with me: trying again would not help.
                  retry: (e) =>
                      e is! DbException || e.code != 'permission-denied')
              .listen((s) {
            found[id] = [
              for (final d in s.docs) _storyFrom(id, d.id, d.data())
            ];
            send();
          }, onError: (Object _) {})); // Not shared with me: show nothing.
        }
        _deleteOldStories(now).ignore();
      },
      onCancel: () => Future.wait([for (final sub in subs) sub.cancel()]),
    );
    return out.stream;
  }

  Future<void> _deleteOldStories(Timestamp now) async {
    final old = await _storiesOf(_uid)
        .where('expiresAt', isLessThanOrEqualTo: now)
        .get();
    for (final doc in old.docs) {
      await deleteStory(_storyFrom(_uid, doc.id, doc.data()));
    }
  }

  @override
  Future<void> postStory(
    List<Conversation> chats, {
    String text = '',
    int color = 0,
    Uint8List? photo,
  }) async {
    await Future.wait([
      for (final chat in chats)
        if (!chat.isGroup) _markSpoke(chat)
    ]);
    final ref = _storiesOf(_uid).doc();
    final batch = _db.batch();
    batch.set(ref, {
      'text': text,
      'color': color,
      'hasPhoto': photo != null,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(DateTime.now().add(Story.lifetime)),
    });
    if (photo != null) {
      batch.set(ref.collection('media').doc('photo'), {'bytes': Blob(photo)});
    }
    await batch.commit();
  }

  /// Chats from before stories existed don't record who has written in them,
  /// so look for one message from me.
  Future<void> _markSpoke(Conversation chat) async {
    if (chat.lastText.isEmpty || chat.spoke.contains(_uid)) return;
    final ref = _conversations.doc(chat.id);
    try {
      final mine = await ref
          .collection('messages')
          .where('senderId', isEqualTo: _uid)
          .limit(1)
          .get();
      if (mine.docs.isNotEmpty) await ref.update({'spoke.$_uid': true});
    } on DbException catch (_) {}
  }

  @override
  Future<Uint8List?> loadStoryPhoto(Story story) async {
    final doc = await _storiesOf(story.ownerId)
        .doc(story.id)
        .collection('media')
        .doc('photo')
        .get();
    return (doc.data()?['bytes'] as Blob?)?.bytes;
  }

  @override
  Future<void> deleteStory(Story story) async {
    final ref = _storiesOf(_uid).doc(story.id);
    final views = await ref.collection('views').limit(400).get();
    final batch = _db.batch();
    for (final view in views.docs) {
      batch.delete(view.reference);
    }
    batch.delete(ref.collection('media').doc('photo'));
    batch.delete(ref);
    await batch.commit();
  }

  @override
  Future<void> markStorySeen(Story story) async {
    if (story.ownerId == _uid) return;
    await _storiesOf(story.ownerId)
        .doc(story.id)
        .collection('views')
        .doc(_uid)
        .set({'name': _me!.name, 'at': FieldValue.serverTimestamp()});
  }

  @override
  Future<List<String>> seenStories() async => [
        for (final id
            in await _server.call('my_seen_stories', const {}) as List? ??
                const [])
          '$id',
      ];

  @override
  Future<List<String>> storyViewers(Story story) async {
    final views =
        await _storiesOf(_uid).doc(story.id).collection('views').get();
    return [for (final doc in views.docs) doc.data()['name'] as String? ?? ''];
  }
}
