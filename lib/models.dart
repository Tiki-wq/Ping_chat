import 'dart:typed_data';

import 'nicknames.dart';
import 'truth_or_dare.dart';
import 'games/match.dart';

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.username,
    this.bio = '',
    this.photo,
    this.hidesSeen = false,
    this.hidesFriends = false,
    this.isPublic = false,
    this.banner = 0,
    this.note = '',
    this.noteAt,
    this.birthday = '',
    this.isVerified = false,
  });

  final String id;
  final String name;
  final String username;
  final String bio;
  final Uint8List? photo;

  /// True if they don't share when they were last online.
  final bool hidesSeen;

  /// True if friends can't see who else you are friends with.
  final bool hidesFriends;

  /// True if anyone with the link can see this profile, even without Ping.
  final bool isPublic;

  /// Which colours are behind the photo on your profile.
  final int banner;

  /// A few words that show above their photo for a day.
  final String note;
  final DateTime? noteAt;

  /// Has the blue badge. Nobody can give it to themselves.
  final bool isVerified;

  /// Month and day, such as "07-24", or nothing. Never the year.
  final String birthday;

  bool hasBirthdayOn(DateTime day) {
    if (birthday.isEmpty) return false;
    final date = '${'${day.month}'.padLeft(2, '0')}-'
        '${'${day.day}'.padLeft(2, '0')}';
    // In most years there is no 29 February.
    final isLeap = DateTime(day.year, 2, 29).month == 2;
    return birthday == date ||
        (birthday == '02-29' && date == '02-28' && !isLeap);
  }

  static const noteLasts = Duration(hours: 24);

  /// The note, or nothing once a day has passed.
  String get noteNow {
    final at = noteAt;
    return at != null && DateTime.now().difference(at) < noteLasts ? note : '';
  }

  AppUser copyWith({
    bool? hidesSeen,
    bool? hidesFriends,
    bool? isPublic,
    String? name,
    String? bio,
    Uint8List? Function()? photo,
    int? banner,
    String? note,
    DateTime? noteAt,
    String? birthday,
  }) =>
      AppUser(
        id: id,
        name: name ?? this.name,
        username: username,
        bio: bio ?? this.bio,
        photo: photo == null ? this.photo : photo(),
        note: note ?? this.note,
        noteAt: noteAt ?? this.noteAt,
        birthday: birthday ?? this.birthday,
        isVerified: isVerified,
        hidesSeen: hidesSeen ?? this.hidesSeen,
        hidesFriends: hidesFriends ?? this.hidesFriends,
        isPublic: isPublic ?? this.isPublic,
        banner: banner ?? this.banner,
      );
}

/// One of the pictures on somebody's profile.
class ProfilePicture {
  const ProfilePicture(
      {required this.id, required this.bytes, required this.at});

  /// How many fit on a profile, and the ids they can have.
  static const max = 6;

  final String id;
  final Uint8List bytes;
  final DateTime at;

  /// The first id that is not used yet, or null if the profile is full.
  static String? freeId(Iterable<ProfilePicture> used) {
    final taken = {for (final p in used) p.id};
    for (var i = 0; i < max; i++) {
      if (!taken.contains('$i')) return '$i';
    }
    return null;
  }
}

/// When somebody was last using Ping.
class Presence {
  const Presence({required this.isOpen, required this.at});

  final bool isOpen;
  final DateTime at;

  /// Refreshed every two minutes, so an older one means the app was closed
  /// without saying so.
  bool get isOnline =>
      isOpen && DateTime.now().difference(at) < const Duration(minutes: 3);
}

/// Someone to suggest for a new chat, and why.
class Suggestion {
  const Suggestion(this.user, this.reason, {this.mutuals = const []});

  /// Friends you both have.
  final List<String> mutuals;

  final AppUser user;
  final String reason;
}

/// Your friends, and the requests that are waiting for an answer.
class Friends {
  const Friends({
    this.ids = const {},
    this.incoming = const {},
    this.sent = const {},
    this.isReady = false,
    this.isRefused = false,
  });

  final Set<String> ids;

  /// People who asked you, newest first.
  final Set<String> incoming;

  /// People you asked.
  final Set<String> sent;
  final bool isReady;

  /// True if the database rules don't know about friends yet.
  final bool isRefused;

  FriendState stateOf(String userId) => ids.contains(userId)
      ? FriendState.friends
      : incoming.contains(userId)
          ? FriendState.askedMe
          : sent.contains(userId)
              ? FriendState.asked
              : FriendState.none;
}

/// Who follows you and who you follow. Unlike being friends, nobody has to
/// accept it.
class Follows {
  const Follows({
    this.following = const {},
    this.followers = const {},
    this.isRefused = false,
  });

  final Set<String> following;

  /// When each person started following you, newest first.
  final Map<String, DateTime> followers;

  /// True if the database rules don't know about followers yet.
  final bool isRefused;
}

/// Days in a row that two people both wrote to each other.
class Streak {
  const Streak({this.count = 0, this.day = 0, this.days = const {}});

  final int count;

  /// The last day that counted. Days are numbered, and the same everywhere.
  final int day;

  /// The last day each person wrote.
  final Map<String, int> days;

  static int get today =>
      DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  /// How long it is now. Over if yesterday was missed.
  int countOn(int today) => day >= today - 1 ? count : 0;

  /// The streak once you have written today, or null if nothing changes.
  Streak? after(String myId, String otherId, int today) {
    final both = days[otherId] == today;
    if (days[myId] == today && (!both || day == today)) return null;
    return Streak(
      count: both && day != today ? countOn(today) + 1 : count,
      day: both ? today : day,
      days: {...days, myId: today},
    );
  }
}

/// A question with a few answers to choose from.
class Poll {
  const Poll({required this.question, required this.options});

  static const maxOptions = 6;

  final String question;
  final List<String> options;
}

/// An invitation. People answer with a vote, like in a poll.
class Event {
  const Event({required this.title, required this.at, this.place = ''});

  static const answers = ['Going', 'Maybe', 'Can’t go'];

  final String title;
  final String place;
  final DateTime at;
}

/// A message you kept for later.
class SavedMessage {
  const SavedMessage({
    required this.id,
    required this.conversationId,
    required this.from,
    required this.chat,
    required this.text,
    required this.at,
  });

  final String id;
  final String conversationId;

  /// The names of who wrote it, and of the chat.
  final String from;
  final String chat;
  final String text;
  final DateTime at;
}

enum FriendState { none, asked, askedMe, friends }

/// A call from the past, for the Calls tab.
class PastCall {
  const PastCall({
    required this.id,
    required this.otherId,
    required this.wasMine,
    required this.video,
    required this.status,
    required this.at,
    this.name = '',
  });

  final String id;
  final String otherId;

  /// True if you called them.
  final bool wasMine;
  final bool video;
  final String status;
  final DateTime at;

  /// Their name back then, if it was saved.
  final String name;

  bool get isMissed => !wasMine && status == 'missed';
}

/// A call going on in a group. It is saved on the conversation, so everyone
/// in the group can see it and join.
class GroupCallInfo {
  const GroupCallInfo({
    required this.id,
    required this.startedBy,
    required this.video,
    required this.startedAt,
    required this.aliveAt,
  });

  final String id;
  final String startedBy;
  final bool video;
  final DateTime startedAt;

  /// Refreshed during the call, so a call that crashed doesn't show forever.
  final DateTime aliveAt;

  bool get isLive =>
      DateTime.now().difference(aliveAt).abs() < const Duration(minutes: 2);
}

class Conversation {
  const Conversation({
    required this.id,
    required this.members,
    required this.names,
    required this.isGroup,
    required this.updatedAt,
    this.title = '',
    this.lastText = '',
    this.lastSenderId = '',
    this.unread = const {},
    this.lastRead = const {},
    this.typing = const {},
    this.spoke = const {},
    this.themeId = '',
    this.vanishAfter,
    this.call,
    this.admin,
    this.photoAt,
    this.pinnedBy = const {},
    this.mutedBy = const {},
    this.archivedBy = const {},
    this.streak,
  });

  final String id;
  final List<String> members;

  /// Display name of every member, by user id.
  final Map<String, String> names;
  final bool isGroup;
  final String title;
  final String lastText;
  final String lastSenderId;
  final DateTime updatedAt;
  final Map<String, int> unread;
  final Map<String, DateTime> lastRead;
  final Map<String, DateTime> typing;

  /// People who have sent a message here. Your story is only shown to people
  /// you have written to, so a stranger can't see it by opening a chat.
  final Set<String> spoke;
  final String themeId;

  /// How long new messages last, or null if they are kept.
  final Duration? vanishAfter;
  final GroupCallInfo? call;

  /// Who can remove people from the group.
  final String? admin;

  /// Changes when the group gets a new photo. Null if it has none.
  final int? photoAt;
  final Set<String> pinnedBy;

  /// People who want no sounds or alerts from this chat.
  final Set<String> mutedBy;
  final Set<String> archivedBy;
  final Streak? streak;

  /// Shown from the second day.
  int get streakNow {
    final count = isGroup ? 0 : streak?.countOn(Streak.today) ?? 0;
    return count < 2 ? 0 : count;
  }

  /// Groups made before admins existed use the first member.
  String get adminId => admin ?? (members.isEmpty ? '' : members.first);

  List<String> othersThan(String myId) =>
      members.where((id) => id != myId).toList();

  /// True for a one-to-one chat with this person that has messages in it.
  bool isChatWith(String userId) =>
      !isGroup && lastText.isNotEmpty && members.contains(userId);

  /// The name you gave them, or the one on their profile.
  String nameOf(String userId) =>
      Nicknames.instance.value[userId] ?? names[userId] ?? 'Someone';

  String shortNameOf(String userId) => shortName(userId, nameOf(userId));

  String titleFor(String myId) {
    if (isGroup && title.isNotEmpty) return title;
    return othersThan(myId).map(nameOf).join(', ');
  }

  /// People who typed in the last few seconds. Old entries are ignored, so a
  /// phone that loses signal does not leave the dots showing forever.
  List<String> typingNow(String myId) => othersThan(myId).where((id) {
        final at = typing[id];
        return at != null &&
            DateTime.now().difference(at).abs() < const Duration(seconds: 10);
      }).toList();

  Conversation copyWith({
    String? lastText,
    String? lastSenderId,
    DateTime? updatedAt,
    Map<String, int>? unread,
    Map<String, DateTime>? lastRead,
    Map<String, DateTime>? typing,
    Set<String>? spoke,
    String? themeId,
    Duration? Function()? vanishAfter,
    List<String>? members,
    Map<String, String>? names,
    String? title,
    String? admin,
    int? Function()? photoAt,
    Set<String>? pinnedBy,
    Set<String>? mutedBy,
    Set<String>? archivedBy,
    Streak? streak,
  }) {
    return Conversation(
      id: id,
      members: members ?? this.members,
      names: names ?? this.names,
      isGroup: isGroup,
      title: title ?? this.title,
      admin: admin ?? this.admin,
      photoAt: photoAt == null ? this.photoAt : photoAt(),
      pinnedBy: pinnedBy ?? this.pinnedBy,
      mutedBy: mutedBy ?? this.mutedBy,
      archivedBy: archivedBy ?? this.archivedBy,
      lastText: lastText ?? this.lastText,
      lastSenderId: lastSenderId ?? this.lastSenderId,
      updatedAt: updatedAt ?? this.updatedAt,
      unread: unread ?? this.unread,
      lastRead: lastRead ?? this.lastRead,
      typing: typing ?? this.typing,
      spoke: spoke ?? this.spoke,
      themeId: themeId ?? this.themeId,
      vanishAfter: vanishAfter == null ? this.vanishAfter : vanishAfter(),
      call: call,
      streak: streak ?? this.streak,
    );
  }
}

class Gif {
  const Gif({required this.url, required this.width, required this.height});

  final String url;
  final double width;
  final double height;
}

/// What a chat needs to draw a voice message. The sound itself is saved apart
/// from it and only downloaded when somebody presses play.
class VoiceNote {
  const VoiceNote({required this.length, required this.bars, this.parts = 1});

  final Duration length;

  /// Heights from 0 to 100.
  final List<int> bars;

  /// Long recordings are saved in several pieces.
  final int parts;
}

class VoiceRecording {
  const VoiceRecording({required this.note, required this.sound});

  final VoiceNote note;
  final Uint8List sound;
}

/// A message that has not been sent yet.
class Draft {
  const Draft({
    this.text = '',
    this.image,
    this.sticker,
    this.gif,
    this.voice,
    this.replyTo,
    this.poll,
    this.event,
    this.play,
    this.isNotice = false,
    this.isOnce = false,
    this.game,
  });

  /// A line in the middle of the chat, such as "changed the chat theme".
  const Draft.notice(String text) : this(text: text, isNotice: true);

  final String text;
  final Uint8List? image;
  final String? sticker;
  final Gif? gif;
  final VoiceRecording? voice;
  final Message? replyTo;
  final Poll? poll;
  final Event? event;
  final PlayInfo? play;
  final bool isNotice;

  /// The photo can be opened one time only.
  final bool isOnce;
  final GameCard? game;

  /// The same message as an answer to another one.
  Draft inReplyTo(Message? message) => Draft(
      text: text,
      image: image,
      sticker: sticker,
      gif: gif,
      voice: voice,
      poll: poll,
      event: event,
      play: play,
      isNotice: isNotice,
      isOnce: isOnce,
      game: game,
      replyTo: message);

  String get preview =>
      game?.previewOf(text) ??
      previewOf(
          text: text,
          hasImage: image != null,
          isOnce: isOnce,
          hasSticker: sticker != null,
          hasGif: gif != null,
          hasVoice: voice != null,
          poll: poll,
          event: event,
          play: play);
}

String previewOf({
  required String text,
  required bool hasImage,
  required bool hasSticker,
  required bool hasGif,
  required bool hasVoice,
  Poll? poll,
  bool isOnce = false,
  Event? event,
  PlayInfo? play,
}) {
  if (play != null) return '${play.kind.emoji} ${play.kind.title}';
  if (event != null) return '📅 ${event.title}';
  if (poll != null) return '📊 ${poll.question}';
  if (text.isNotEmpty) return text;
  if (isOnce) return 'View once photo';
  // Your own stickers have a photo too.
  if (hasSticker) return 'Sticker';
  if (hasImage) return 'Photo';
  if (hasGif) return 'GIF';
  return hasVoice ? 'Voice message' : '';
}

class Message {
  const Message({
    required this.id,
    required this.senderId,
    required this.sentAt,
    this.text = '',
    this.image,
    this.sticker,
    this.gif,
    this.voice,
    this.replyText,
    this.replySenderId,
    this.reactions = const {},
    this.poll,
    this.votes = const {},
    this.event,
    this.play,
    this.isNotice = false,
    this.isEdited = false,
    this.unsent = false,
    this.pending = false,
    this.expiresAt,
    this.isOnce = false,
    this.openedBy = const {},
    this.game,
  });

  final String id;
  final String senderId;
  final DateTime sentAt;
  final String text;
  final Uint8List? image;

  /// The name of a sticker in stickers.dart, or how [image] becomes one.
  final String? sticker;
  final Gif? gif;
  final VoiceNote? voice;
  final String? replyText;
  final String? replySenderId;

  /// One emoji per person, by user id.
  final Map<String, String> reactions;
  final Poll? poll;

  /// Which answer each person chose, by user id.
  final Map<String, int> votes;
  final Event? event;
  final PlayInfo? play;
  final bool isNotice;
  final bool isEdited;
  final bool unsent;

  /// True until the server has confirmed the message.
  final bool pending;

  /// A photo that each person can open one time. It is saved apart from the
  /// message and deleted once everybody has opened it.
  final bool isOnce;
  final Set<String> openedBy;

  /// Set for the cards of Truth or dare.
  final GameCard? game;

  /// When a disappearing message goes away.
  final DateTime? expiresAt;

  bool get isExpired => expiresAt?.isBefore(DateTime.now()) ?? false;

  static const editFor = Duration(minutes: 15);

  bool get canEdit =>
      !unsent &&
      !isNotice &&
      !pending &&
      text.isNotEmpty &&
      game == null &&
      DateTime.now().difference(sentAt) < editFor;

  String get preview => unsent
      ? 'Message unsent'
      : game?.previewOf(text) ??
          previewOf(
              text: text,
              hasImage: image != null,
              isOnce: isOnce,
              hasSticker: sticker != null,
              hasGif: gif != null,
              hasVoice: voice != null,
              poll: poll,
              event: event,
              play: play);

  Message withVotes(Map<String, int> value) =>
      _with(text: text, reactions: reactions, isEdited: isEdited, votes: value);

  Message withReactions(Map<String, String> value) =>
      _with(text: text, reactions: value, isEdited: isEdited);

  Message withOpened(String userId) => Message(
        id: id,
        senderId: senderId,
        sentAt: sentAt,
        text: text,
        replyText: replyText,
        replySenderId: replySenderId,
        reactions: reactions,
        expiresAt: expiresAt,
        isOnce: isOnce,
        openedBy: {...openedBy, userId},
      );

  Message withText(String value) =>
      _with(text: value, reactions: reactions, isEdited: true);

  Message _with({
    required String text,
    required Map<String, String> reactions,
    required bool isEdited,
    Map<String, int>? votes,
  }) =>
      Message(
        id: id,
        senderId: senderId,
        sentAt: sentAt,
        text: text,
        image: image,
        sticker: sticker,
        gif: gif,
        voice: voice,
        replyText: replyText,
        replySenderId: replySenderId,
        reactions: reactions,
        poll: poll,
        votes: votes ?? this.votes,
        event: event,
        play: play,
        isNotice: isNotice,
        isEdited: isEdited,
        unsent: unsent,
        pending: pending,
        expiresAt: expiresAt,
        game: game,
        isOnce: isOnce,
        openedBy: openedBy,
      );

  Message asUnsent() => Message(
      id: id,
      senderId: senderId,
      sentAt: sentAt,
      unsent: true,
      expiresAt: expiresAt);
}

/// A photo or a few words that friends can see for 24 hours.
class Story {
  const Story({
    required this.id,
    required this.ownerId,
    required this.createdAt,
    required this.expiresAt,
    this.text = '',
    this.color = 0,
    this.hasPhoto = false,
  });

  static const lifetime = Duration(hours: 24);

  final String id;
  final String ownerId;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String text;

  /// Which background colour a text story uses.
  final int color;
  final bool hasPhoto;

  bool get isExpired => expiresAt.isBefore(DateTime.now());
}
