import 'dart:typed_data';

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.username,
    this.bio = '',
    this.photo,
    this.hidesSeen = false,
    this.hidesFriends = false,
    this.banner = 0,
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

  /// Which colours are behind the photo on your profile.
  final int banner;

  AppUser copyWith({bool? hidesSeen, bool? hidesFriends}) => AppUser(
        id: id,
        name: name,
        username: username,
        bio: bio,
        photo: photo,
        hidesSeen: hidesSeen ?? this.hidesSeen,
        hidesFriends: hidesFriends ?? this.hidesFriends,
        banner: banner,
      );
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

  /// Groups made before admins existed use the first member.
  String get adminId => admin ?? (members.isEmpty ? '' : members.first);

  List<String> othersThan(String myId) =>
      members.where((id) => id != myId).toList();

  /// True for a one-to-one chat with this person that has messages in it.
  bool isChatWith(String userId) =>
      !isGroup && lastText.isNotEmpty && members.contains(userId);

  String nameOf(String userId) => names[userId] ?? 'Someone';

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
    this.isNotice = false,
  });

  /// A line in the middle of the chat, such as "changed the chat theme".
  const Draft.notice(String text) : this(text: text, isNotice: true);

  final String text;
  final Uint8List? image;
  final String? sticker;
  final Gif? gif;
  final VoiceRecording? voice;
  final Message? replyTo;
  final bool isNotice;

  String get preview => previewOf(
      text: text,
      hasImage: image != null,
      hasSticker: sticker != null,
      hasGif: gif != null,
      hasVoice: voice != null);
}

String previewOf({
  required String text,
  required bool hasImage,
  required bool hasSticker,
  required bool hasGif,
  required bool hasVoice,
}) {
  if (text.isNotEmpty) return text;
  if (hasImage) return 'Photo';
  if (hasSticker) return 'Sticker';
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
    this.isNotice = false,
    this.isEdited = false,
    this.unsent = false,
    this.pending = false,
    this.expiresAt,
  });

  final String id;
  final String senderId;
  final DateTime sentAt;
  final String text;
  final Uint8List? image;

  /// The name of a sticker in stickers.dart.
  final String? sticker;
  final Gif? gif;
  final VoiceNote? voice;
  final String? replyText;
  final String? replySenderId;

  /// One emoji per person, by user id.
  final Map<String, String> reactions;
  final bool isNotice;
  final bool isEdited;
  final bool unsent;

  /// True until the server has confirmed the message.
  final bool pending;

  /// When a disappearing message goes away.
  final DateTime? expiresAt;

  bool get isExpired => expiresAt?.isBefore(DateTime.now()) ?? false;

  static const editFor = Duration(minutes: 15);

  bool get canEdit =>
      !unsent &&
      !isNotice &&
      !pending &&
      text.isNotEmpty &&
      DateTime.now().difference(sentAt) < editFor;

  String get preview => unsent
      ? 'Message unsent'
      : previewOf(
          text: text,
          hasImage: image != null,
          hasSticker: sticker != null,
          hasGif: gif != null,
          hasVoice: voice != null);

  Message withReactions(Map<String, String> value) =>
      _with(text: text, reactions: value, isEdited: isEdited);

  Message withText(String value) =>
      _with(text: value, reactions: reactions, isEdited: true);

  Message _with({
    required String text,
    required Map<String, String> reactions,
    required bool isEdited,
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
        isNotice: isNotice,
        isEdited: isEdited,
        unsent: unsent,
        pending: pending,
        expiresAt: expiresAt,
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
