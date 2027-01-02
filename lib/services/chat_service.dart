import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;

import '../admin.dart';
import '../announcement.dart';
import '../feedback.dart';
import '../hidden_chats.dart';
import '../models.dart';
import '../own_stickers.dart';
import 'call_service.dart';
import 'community_service.dart';
import 'game_service.dart';
import 'group_call_service.dart';

/// Everything the screens need from a backend. The app has two versions:
/// DemoChatService (sample data) and FirebaseChatService (the real thing).
abstract class ChatService {
  bool get isDemo;

  /// Voice and video calls, or null where they are not available.
  CallService? get calls;
  GroupCallService? get groupCalls;
  GameService get games;
  CommunityService get communities;

  /// True while there is no connection.
  ValueListenable<bool> get offline;

  /// True after opening the link from a "forgot password" email.
  ValueListenable<bool> get needsPassword;
  Future<void> changePassword(String password);

  /// The signed-in user, or null.
  AppUser? get me;
  Stream<AppUser?> get authChanges;

  Future<void> signUp({
    required String name,
    required String username,
    required String email,
    required String password,
  });
  Future<void> signIn({required String email, required String password});
  Future<void> signOut();

  /// For the sign-up page, so it works before there is an account.
  Future<bool> isUsernameTaken(String username);

  /// Emails a link for choosing a new password.
  Future<void> resetPassword(String email);

  /// Deletes your account for good. Asks for the password again, so nobody
  /// can do it on a phone you left open.
  Future<void> deleteAccount(String password);

  /// Throws a [ChatException] if this is not your account's password.
  Future<void> checkPassword(String password);

  /// Names of the people you blocked, by user id.
  ValueListenable<Map<String, String>> get blocked;
  Future<void> block(AppUser user);
  Future<void> unblock(String userId);
  Future<void> report({
    required String userId,
    required String reason,
    String conversationId = '',
    Message? message,
  });

  // Feedback about Ping. Everyone can send it, only its maker can read it.

  Future<void> sendFeedback(NewFeedback note);

  /// How much is still to do, or null if this account may not read it.
  Future<int?> openFeedback();
  Stream<List<FeedbackNote>> feedback();
  Future<Uint8List?> feedbackPhoto(String id);
  Future<void> setFeedbackDone(FeedbackNote note, bool done);
  Future<void> deleteFeedback(FeedbackNote note);

  // For the admin page. The server refuses everybody else.
  Future<AdminView> adminView();

  /// What the admin wants everybody to know now, or null.
  Future<Announcement?> announcement();

  /// Only for the admin.
  Future<void> sendAnnouncement(String words);
  Future<void> endAnnouncement();

  /// Whether Ping is closed to everybody but the admins.
  Future<bool> isUpdating();
  Future<void> setUpdating(bool value);

  /// A hundred people at most, after the first [skip].
  Future<List<AdminPerson>> adminEveryone(String search, int skip);

  /// One of the numbers of [AdminPeople.activity] for each of the last seven
  /// days, today last.
  Future<List<int>> adminWeek(String what);
  Future<void> setVerified(String userId, bool value);
  Future<void> setReportDone(String id, bool done);

  // Friends.

  ValueListenable<Friends> get friends;

  /// Asks somebody to be friends, or accepts if they asked you already.
  Future<void> addFriend(String userId);

  /// Turns down their request, or takes back yours.
  Future<void> dropRequest(String userId);
  Future<void> removeFriend(String userId);

  // Followers. Anyone can follow anyone who did not block them.

  ValueListenable<Follows> get follows;
  Future<void> follow(String userId);
  Future<void> unfollow(String userId);
  Future<void> removeFollower(String userId);

  /// How many people follow somebody, and how many they follow.
  Future<(int followers, int following)> followCounts(String userId);

  /// Some of the people who follow somebody, or who they follow.
  Future<List<String>> followList(String userId, {required bool followers});

  /// Shows a few words above your photo for a day. Empty takes them away.
  Future<void> setNote(String note);

  /// Month and day, such as "07-24". Empty takes it away.
  Future<void> setBirthday(String birthday);

  /// Messages you kept, newest first. Only you can see them.
  Stream<List<SavedMessage>> savedMessages();
  Future<void> saveMessage(Conversation chat, Message message);
  Future<void> dropSaved(String messageId);

  /// Friends you have in common with somebody, by user id.
  Future<List<String>> mutualsWith(String userId);

  /// People you may know: friends of friends first, then people from your
  /// groups and chats, then others on Ping.
  Future<List<Suggestion>> quickAdd(List<Conversation> mine);

  /// People who made their account with your link, the newest first.
  Future<List<String>> referrals();

  /// Your latest calls, newest first.
  Stream<List<PastCall>> pastCalls();

  /// Tells others whether you are using Ping right now.
  Future<void> setOnline(bool online);
  Future<void> setHidesSeen(bool hides);
  Future<void> setHidesFriends(bool hides);

  /// Connects again and checks for anything new. Throws if there is no
  /// connection.
  Future<void> refresh();

  /// Null if they don't share it with you.
  Stream<Presence?> presence(String userId);

  Stream<List<Conversation>> conversations();
  Stream<Conversation?> conversation(String id);

  /// Newest message first.
  Stream<List<Message>> messages(String conversationId, {required int limit});

  Future<AppUser?> loadUser(String userId);

  /// Saves your profile and updates your name in all your chats. A null photo
  /// removes the one you had.
  Future<void> updateProfile({
    required String name,
    required String bio,
    required Uint8List? photo,
    int banner = 0,
  });

  /// Finds people by the start of their username or their name.
  Future<List<AppUser>> searchUsers(String query);
  Future<AppUser?> findByUsername(String username);

  /// Lets anyone with the link see your profile, or only people on Ping.
  Future<void> setPublic(bool isPublic);

  /// A public profile, also for somebody who is not signed in. Null if there
  /// is none with that name, or if it is not public.
  Future<AppUser?> publicProfile(String username);

  /// The pictures on a profile, newest first. Only for public profiles, your
  /// friends and yourself.
  Future<List<ProfilePicture>> pictures(String userId);
  Future<void> addPicture(Uint8List bytes);
  Future<void> removePicture(String pictureId);

  /// People you have not chatted with yet: those who share a group with you
  /// come first, then others who use the app.
  Future<List<Suggestion>> suggestedPeople(List<Conversation> mine);

  /// Opens the existing chat with one person, or creates a chat or group.
  /// Returns the conversation id.
  Future<String> openConversation(List<AppUser> others, {String title = ''});

  Future<void> sendMessage(Conversation conversation, Draft draft);

  /// Downloads the packed sound of a voice message.
  Future<Uint8List> loadVoice(String conversationId, Message message);

  /// Opens a view once photo. After this it can't be opened again.
  Future<Uint8List> openOnce(Conversation conversation, Message message);

  /// Your own name for somebody. An empty one goes back to theirs.
  Future<void> setNickname(String userId, String name);

  /// Your own photo behind a chat, which nobody else sees.
  Future<Uint8List?> loadWallpaper(String conversationId);

  /// Null goes back to the theme.
  Future<void> setWallpaper(String conversationId, Uint8List? photo);

  Future<void> setTheme(String conversationId, String themeId);

  /// Sets how long new messages last. Null keeps them.
  Future<void> setVanishAfter(String conversationId, Duration? value);

  /// Deletes disappearing messages whose time is up.
  Future<void> clearExpired(String conversationId, List<Message> messages);

  /// Pass null to remove your reaction.
  Future<void> react(String conversationId, Message message, String? emoji);

  /// Pass null to take back your vote.
  Future<void> vote(String conversationId, Message message, int? option);
  Future<void> unsend(
    String conversationId,
    Message message, {
    required bool isLatest,
  });
  Future<void> markRead(String conversationId);
  Future<void> editMessage(
    Conversation conversation,
    Message message,
    String text, {
    required bool isLatest,
  });

  /// Older messages for searching, newest first.
  Future<List<Message>> history(String conversationId,
      {Message? before, required int count});
  Future<void> setPinned(String conversationId, bool pinned);
  Future<void> setMuted(String conversationId, bool muted);
  Future<void> setArchived(String conversationId, bool archived);

  /// The chats you hid, on all your devices.
  ValueListenable<HiddenChats> get hidden;
  Future<void> setChatHidden(String conversationId, bool hide);

  /// Keeps it in the list, but asks for the PIN before it opens.
  Future<void> setChatLocked(String conversationId, bool lock);
  Future<void> setHiddenPin(String pin);

  Future<void> renameGroup(Conversation group, String title);
  Future<void> setGroupPhoto(Conversation group, Uint8List? photo);
  Future<Uint8List?> loadGroupPhoto(String conversationId);
  Future<void> addToGroup(Conversation group, List<AppUser> people);
  Future<void> removeFromGroup(Conversation group, String userId);
  Future<void> leaveGroup(Conversation group);
  Future<void> setTyping(String conversationId, bool typing);

  /// Stories from the last 24 hours, yours included, oldest first.
  Stream<List<Story>> stories(Set<String> people);
  Future<void> postStory(
    List<Conversation> chats, {
    String text = '',
    int color = 0,
    Uint8List? photo,
  });
  Future<Uint8List?> loadStoryPhoto(Story story);
  Future<void> deleteStory(Story story);
  Future<void> markStorySeen(Story story);

  /// The ids of the stories you watched lately, on any device.
  Future<List<String>> seenStories();

  /// The stickers you made or kept, the newest first.
  Future<List<OwnSticker>> loadStickers();
  Future<void> saveSticker(OwnSticker sticker);
  Future<void> deleteSticker(String id);

  /// Names of the people who saw your story.
  Future<List<String>> storyViewers(Story story);
}

/// An error with a message that is safe to show to the user.
class ChatException implements Exception {
  const ChatException(this.message);

  final String message;

  @override
  String toString() => message;
}
