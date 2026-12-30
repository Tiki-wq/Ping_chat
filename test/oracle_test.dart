// Ping's own code against the real server in server/, with a database in
// memory. Skipped without Node, or before "npm install" in server/.
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart'
    show FieldPath;
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/feedback.dart';
import 'package:ping_chat/games/match.dart';
import 'package:ping_chat/models.dart';
import 'package:ping_chat/oracle/database.dart';
import 'package:ping_chat/oracle/oracle_firestore.dart';
import 'package:ping_chat/oracle/search.dart';
import 'package:ping_chat/oracle/values.dart';
import 'package:ping_chat/oracle/writes.dart';
import 'package:ping_chat/services/chat_service.dart';
import 'package:ping_chat/services/community_service.dart';
import 'package:ping_chat/services/firebase_chat_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

late int port;
late int control;

Future<String> ask(String path) async {
  final client = HttpClient();
  try {
    final request =
        await client.getUrl(Uri.parse('http://127.0.0.1:$control/$path'));
    return await (await request.close()).transform(utf8.decoder).join();
  } finally {
    client.close();
  }
}

/// Nothing in this test may reach the real notifications server.
class OnlyHere extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (uri, _, __) => uri.host == '127.0.0.1'
            ? Socket.startConnect(uri.host, uri.port)
            : throw const SocketException('Not in a test.');
}

class FakeCore extends FirebasePlatform {
  static final one = FirebaseAppPlatform(
      defaultFirebaseAppName,
      const FirebaseOptions(
          apiKey: 'x', appId: 'x', messagingSenderId: 'x', projectId: 'x'));

  @override
  List<FirebaseAppPlatform> get apps => [one];
  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) => one;
  @override
  Future<FirebaseAppPlatform> initializeApp(
          {String? name, FirebaseOptions? options}) async =>
      one;
}

class FakeFactors extends MultiFactorPlatform {
  FakeFactors(super.auth);
}

class FakeUser extends UserPlatform {
  FakeUser(FakeAuth auth, String uid)
      : super(
            auth,
            FakeFactors(auth),
            InternalUserDetails(
                userInfo: InternalUserInfo(
                    uid: uid,
                    email: '$uid@example.com',
                    isAnonymous: false,
                    isEmailVerified: true),
                providerData: const []));

  @override
  Future<String?> getIdToken(bool forceRefresh) => ask('token?uid=$uid');
  @override
  Future<void> delete() async => (auth as FakeAuth).change(null);
  @override
  Future<UserCredentialPlatform> reauthenticateWithCredential(
          AuthCredential credential) async =>
      FakeCredential(auth, this);
}

class FakeCredential extends UserCredentialPlatform {
  FakeCredential(FirebaseAuthPlatform auth, UserPlatform user)
      : super(auth: auth, user: user);
}

/// The part of the email before the @ is the user id.
class FakeAuth extends FirebaseAuthPlatform {
  FakeAuth();

  UserPlatform? _user;
  final _changes = StreamController<UserPlatform?>.broadcast();

  void change(UserPlatform? user) {
    _user = user;
    _changes.add(user);
  }

  Future<UserCredentialPlatform> _in(String email) async {
    final user = FakeUser(this, email.split('@').first);
    change(user);
    return FakeCredential(this, user);
  }

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;
  @override
  FirebaseAuthPlatform setInitialValues(
          {InternalUserDetails? currentUser, String? languageCode}) =>
      this;
  @override
  UserPlatform? get currentUser => _user;
  @override
  Stream<UserPlatform?> authStateChanges() async* {
    yield _user;
    yield* _changes.stream;
  }

  @override
  Future<UserCredentialPlatform> createUserWithEmailAndPassword(
          String email, String password) =>
      _in(email);
  @override
  Future<UserCredentialPlatform> signInWithEmailAndPassword(
          String email, String password) =>
      _in(email);
  @override
  Future<void> signOut() async => change(null);
}

/// Waits until a stream shows what we are looking for.
Future<T> seen<T>(Stream<T> stream, bool Function(T) test) =>
    stream.firstWhere(test).timeout(const Duration(seconds: 8));

/// Somebody else, on their own device.
Database person(String uid) => Database(
      address: Uri.parse('ws://127.0.0.1:$port/live'),
      uid: () => uid,
      token: (_) => ask('token?uid=$uid'),
      patience: const Duration(seconds: 4),
    );

void main() {
  final hasServer = Directory('server/node_modules').existsSync() &&
      (() {
        try {
          return Process.runSync('node', ['--version']).exitCode == 0;
        } on ProcessException {
          return false;
        }
      })();

  group('with the Oracle server', () {
    late Process node;
    late ChatService ping;
    late Database bola;
    final photo = Uint8List.fromList(List.generate(3000, (i) => i % 251));

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      HttpOverrides.global = OnlyHere();
      SharedPreferences.setMockInitialValues({});
      node = await Process.start('node', ['server/for_app_tests.js']);
      node.stderr.transform(utf8.decoder).listen(printOnFailure);
      final hello = jsonDecode(await node.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first) as Map<String, dynamic>;
      port = hello['port'] as int;
      control = hello['control'] as int;
      FirebasePlatform.instance = FakeCore();
      FirebaseAuthPlatform.instance = FakeAuth();
      await Firebase.initializeApp();
      OracleFirestore.use('ws://127.0.0.1:$port/live');
      ping = FirebaseChatService();
      bola = person('bola');
    });

    tearDownAll(() async {
      bola.dispose();
      await node.stdin.close();
      node.kill();
    });

    Future<void> signUp(String uid, String name) => ping.signUp(
        name: name, username: uid, email: '$uid@example.com', password: 'x');
    Future<void> signIn(String uid) =>
        ping.signIn(email: '$uid@example.com', password: 'x');

    Future<Conversation> chatWith(String other) async {
      final me = (await ping.findByUsername(other))!;
      final id = await ping.openConversation([me]);
      return (await seen<Conversation?>(
          ping.conversation(id), (c) => c != null))!;
    }

    test('accounts, names and public profiles', () async {
      expect(await ping.isUsernameTaken('bola'), isFalse);
      await signUp('bola', 'Bola Ade');
      expect(await ping.isUsernameTaken('bola'), isTrue);
      await ping.updateProfile(name: 'Bola Ade', bio: 'Hello', photo: photo);
      await ping.setPublic(true);
      await ping.addPicture(photo);
      await ping.signOut();

      final seenByAll = (await ping.publicProfile('bola'))!;
      expect(seenByAll.bio, 'Hello');
      expect(seenByAll.photo, photo);
      expect((await ping.pictures('bola')).single.bytes, photo);

      await expectLater(
          ping.signUp(
              name: 'Eve',
              username: 'bola',
              email: 'eve@example.com',
              password: 'x'),
          throwsA(isA<ChatException>()
              .having((e) => e.message, 'message', contains('taken'))));

      await signUp('ada', 'Ada Obi');
      final found = await seen(
          Stream.periodic(const Duration(milliseconds: 50))
              .asyncMap((_) => ping.searchUsers('bola a')),
          (l) => l.isNotEmpty);
      expect(found.single.username, 'bola');
      expect(await ping.searchUsers('nobody'), isEmpty);
      expect(await ping.suggestedPeople(const []), isNotEmpty);
    });

    test('messages: live, at once, and everything around them', () async {
      final chat = await chatWith('bola');
      final path = 'conversations/${chat.id}/messages';
      final theirs = bola.watch(Search(path, const {}));

      // Shown before the server knows about it, and then as sent.
      final shown = <List<Message>>[];
      final sub = ping.messages(chat.id, limit: 40).listen(shown.add);
      await ping.sendMessage(chat, const Draft(text: 'Hello Bola'));
      await seen(
          theirs, (v) => v.docs.any((d) => d.data!['text'] == 'Hello Bola'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(shown.any((l) => l.isNotEmpty && l.first.pending), isTrue);
      expect(shown.last.single.pending, isFalse);
      expect(shown.every((l) => l.length <= 1), isTrue);
      await sub.cancel();

      final first = shown.last.single;
      await ping.react(chat.id, first, '🔥');
      await ping.editMessage(chat, first, 'Hello, Bola!', isLatest: true);
      await seen(
          bola.watchDoc('$path/${first.id}'),
          (v) =>
              v.docs.single.data!['text'] == 'Hello, Bola!' &&
              (v.docs.single.data!['reactions'] as Map)['ada'] == '🔥');

      // An answer, and how many are unread.
      await bola.write([
        Write.set(
            '$path/answer',
            {
              'senderId': 'bola',
              'text': 'Hi Ada 😀',
              'sentAt': const Fill('time'),
              'reactions': <String, dynamic>{},
              'unsent': false,
            },
            null),
      ]);
      await seen(ping.messages(chat.id, limit: 40),
          (l) => l.isNotEmpty && l.first.text == 'Hi Ada 😀');

      await ping.sendMessage(chat, Draft(image: photo));
      await ping.sendMessage(chat, Draft(image: photo, isOnce: true));
      await ping.sendMessage(
          chat,
          Draft(
              voice: VoiceRecording(
                  note: const VoiceNote(
                      length: Duration(seconds: 2), bars: [1, 2, 3]),
                  sound: photo)));
      await ping.sendMessage(
          chat,
          const Draft(
              poll: Poll(question: 'Rice?', options: ['Yes', 'Of course'])));
      final all =
          await seen(ping.messages(chat.id, limit: 40), (l) => l.length == 6);
      expect(all.map((m) => m.text).last, 'Hello, Bola!');
      expect(await ping.loadVoice(chat.id, all[1]), photo);
      await ping.vote(chat.id, all[0], 1);
      await seen(
          ping.messages(chat.id, limit: 40), (l) => l.first.votes['ada'] == 1);

      final page = await ping.history(chat.id, count: 2);
      final next = await ping.history(chat.id, before: page.last, count: 2);
      expect([...page, ...next].map((m) => m.id),
          all.take(4).map((m) => m.id).toList());

      await ping.saveMessage(chat, all.last);
      expect((await ping.savedMessages().first).single.text, 'Hello, Bola!');
      await ping.unsend(chat.id, all.last, isLatest: false);
      await seen(ping.messages(chat.id, limit: 40), (l) => l.last.unsent);

      final list = await seen(ping.conversations(), (l) => l.isNotEmpty);
      expect(list.single.unread['bola'], 5);
    });

    test('settings of a chat', () async {
      final chat = await chatWith('bola');
      await ping.setPinned(chat.id, true);
      await ping.setTheme(chat.id, 'ocean');
      await ping.setTyping(chat.id, true);
      await ping.markRead(chat.id);
      await ping.setVanishAfter(chat.id, const Duration(hours: 1));
      await seen(ping.conversations(),
          (l) => l.single.vanishAfter == const Duration(hours: 1));
      await ping.setVanishAfter(chat.id, null);
      await ping.setPinned(chat.id, false);
      await seen(ping.conversations(), (l) => l.single.vanishAfter == null);
      await ping.setWallpaper(chat.id, photo);
      expect(await ping.loadWallpaper(chat.id), photo);
      await ping.setChatHidden(chat.id, true);
      await ping.setHiddenPin('1234');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(ping.hidden.value.ids, {chat.id});
      expect(ping.hidden.value.pinHash, isNotEmpty);
      await ping.setChatHidden(chat.id, false);
    });

    test('friends, followers, stories and presence', () async {
      await ping.follow('bola');
      expect(await ping.followCounts('bola'), (1, 0));
      expect(await ping.followList('bola', followers: true), ['ada']);
      await ping.addFriend('bola');
      await ping.setOnline(true);
      final chat = await chatWith('bola');
      await ping.postStory([chat], text: 'My day', photo: photo);
      await ping.signOut();

      await signIn('bola');
      await ping.addFriend('ada'); // Accepts.
      final presence = await seen(ping.presence('ada'), (p) => p != null);
      expect(presence, isNotNull);
      final story =
          (await seen(ping.stories({'ada'}), (l) => l.isNotEmpty)).single;
      expect(story.text, 'My day');
      expect(await ping.loadStoryPhoto(story), photo);
      await ping.markStorySeen(story);
      await ping.signOut();

      await signIn('ada');
      expect(await ping.storyViewers(story), ['Bola Ade']);
      await ping.deleteStory(story);
      expect(await ping.quickAdd(const []), isEmpty);
    });

    test('groups, games and communities', () async {
      final other = (await ping.findByUsername('bola'))!;
      const third = AppUser(id: 'chidi', name: 'Chidi', username: 'chidi');
      final id = await ping.openConversation([other, third], title: 'Us');
      final group =
          (await seen<Conversation?>(ping.conversation(id), (c) => c != null))!;
      await ping.renameGroup(group, 'All of us');
      await ping.setGroupPhoto(group, photo);
      expect(await ping.loadGroupPhoto(id), photo);
      await ping.removeFromGroup(group, 'chidi');
      await seen(ping.conversations(),
          (l) => l.any((c) => c.title == 'All of us' && c.members.length == 2));

      final game = await ping.games.start(group, PlayKind.whot);
      await ping.games.play(id, game.id, (m) => m.join('ada'));
      final now = await seen(
          ping.games.watch(id, game.id), (m) => m!.players.contains('ada'));
      expect(now!.kind, PlayKind.whot);
      expect(
          await ping.games
              .since(id, DateTime.now().subtract(const Duration(hours: 1)))
              .first,
          hasLength(1));

      final lagos = Community.stateById('state_lagos')!;
      await ping.communities.join(lagos);
      expect(
          (await seen(ping.communities.mine(), (l) => l.isNotEmpty)).single.id,
          'state_lagos');
      final school = await ping.communities
          .create('My school', CommunityKind.school, 'For us');
      expect((await ping.communities.find(CommunityKind.school)).single.id,
          school.id);
      await ping.leaveGroup(group);
    });

    test('a call can be placed and answered', () async {
      final chat = await chatWith('bola');
      final calls = ping.calls!;
      final id = await calls.create(
          conversationId: chat.id,
          calleeId: 'bola',
          video: false,
          offer: {'sdp': 'x'});
      await seen(
          bola.watch(Search('calls', {
            'where': [
              [
                FieldPath(const ['calleeId']),
                '==',
                'bola'
              ],
            ],
          })),
          (v) => v.docs.any((d) => d.id == id));
      await bola.write([
        Write.set('calls/$id/candidates/c1', {'from': 'bola', 'a': 1}, null),
      ]);
      expect((await calls.candidates(id).first)['a'], 1);
      await calls.finish(id, 'ended');
      expect((await seen(ping.pastCalls(), (l) => l.isNotEmpty)).single.status,
          'ended');
    });

    test('feedback only opens for an admin', () async {
      await ping.sendFeedback(NewFeedback(
          kind: FeedbackKind.idea,
          text: 'More!',
          device: 'test',
          photo: photo));
      expect(await ping.openFeedback(), isNull);
      await ask('admin?uid=ada');
      expect(await ping.openFeedback(), 1);
      final note = (await ping.feedback().first).single;
      expect(await ping.feedbackPhoto(note.id), photo);
    });

    test('comes back after the connection breaks, without losing anything',
        () async {
      final chat = await chatWith('bola');
      final shown = <List<Message>>[];
      final sub = ping.messages(chat.id, limit: 40).listen(shown.add);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final count = shown.last.length;
      await ask('drop');
      final sending = [
        for (var i = 0; i < 3; i++)
          ping.sendMessage(chat, Draft(text: 'In the tunnel $i')),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(shown.last.first.pending, isTrue);
      await Future.wait(sending).timeout(const Duration(seconds: 8));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(shown.last.length, count + 3);
      expect(shown.last.any((m) => m.pending), isFalse);
      expect(ping.offline.value, isFalse);
      await ping.refresh();
      await sub.cancel();
    });

    test('says so when there is no server', () async {
      final lost = Database(
          address: Uri.parse('ws://127.0.0.1:1/live'),
          uid: () => null,
          token: (_) async => null,
          patience: const Duration(milliseconds: 200));
      await expectLater(
          lost.get('usernames/ada'),
          throwsA(isA<FirebaseException>()
              .having((e) => e.code, 'code', 'unavailable')));
      final view = await lost.watchDoc('usernames/ada').first;
      expect(view.isFromCache, isTrue);
      expect(view.docs.single.data, isNull);
      lost.dispose();
    });

    test('an account goes away completely', () async {
      await ping.deleteAccount('x');
      await signIn('bola');
      expect(await ping.isUsernameTaken('ada'), isFalse);
      expect(await ping.loadUser('ada'), isNull);
      final chats = await seen(ping.conversations(), (l) => l.isNotEmpty);
      expect(chats.first.nameOf('ada'), 'Deleted account');
      await ping.signOut();
    });
  }, skip: hasServer ? false : 'Needs Node, and "npm install" in server/.');
}
