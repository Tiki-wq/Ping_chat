import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../screens/chat_screen.dart';
import '../screens/communities_screen.dart';
import '../screens/new_chat_screen.dart';
import '../screens/story_screens.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import 'menu.dart';
import 'motion.dart';

/// Floats above the feedback button. Opens everything you can start.
class CreateButton extends StatelessWidget {
  const CreateButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Create',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: AppColors.accent,
            shape: BoxShape.circle,
            boxShadow: const [
              BoxShadow(
                  color: Color(0x40000000),
                  blurRadius: 14,
                  offset: Offset(0, 5)),
            ],
          ),
          child: const Icon(CupertinoIcons.add, size: 25, color: Colors.white),
        ),
      ),
    );
  }
}

enum _New { story, note, chat, group, community }

/// [chats] are the ones already loaded, so nothing is read twice.
Future<void> showCreateMenu(
    BuildContext context, ChatService service, List<Conversation> chats) async {
  final choice = await showPingMenu<_New>(context, title: 'Create', items: [
    const MenuItem(_New.story, 'Story', CupertinoIcons.camera),
    const MenuItem(_New.note, 'Note', CupertinoIcons.pencil),
    const MenuItem(_New.chat, 'Chat', CupertinoIcons.chat_bubble),
    const MenuItem(_New.group, 'Group', CupertinoIcons.person_2),
    const MenuItem(_New.community, 'Community', CupertinoIcons.person_3),
  ]);
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case _New.story:
      newStory(context, service, chats);
    case _New.note:
      await editNote(context, service);
    case _New.chat:
      await newChat(context, service, chats);
    case _New.group:
      await newChat(context, service, chats, isGroup: true);
    case _New.community:
      Navigator.of(context).push(CupertinoPageRoute<void>(
          builder: (_) => CommunitiesScreen(service: service, create: true)));
  }
}

void newStory(
    BuildContext context, ChatService service, List<Conversation> chats) {
  Navigator.of(context).push(CupertinoPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => NewStoryScreen(service: service, chats: chats),
  ));
}

Future<void> editNote(BuildContext context, ChatService service) async {
  final messenger = ScaffoldMessenger.of(context);
  final now = service.me?.noteNow ?? '';
  final text = await askForText(context,
      title: 'Your note',
      value: now,
      maxLength: 60,
      message: 'A few words above your photo. Anyone on Ping can see it, '
          'and it goes away after a day.');
  if (text == null || text.trim() == now) return;
  try {
    await service.setNote(text.trim());
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Could not save your note. Please try again.')));
  }
}

Future<void> newChat(
    BuildContext context, ChatService service, List<Conversation> chats,
    {bool isGroup = false}) async {
  final navigator = Navigator.of(context);
  final id = await navigator.push(CupertinoPageRoute<String>(
    fullscreenDialog: true,
    builder: (_) => NewChatScreen(
      service: service,
      isGroup: isGroup,
      // Only read when this page opens, because every person counts.
      suggest: () => service.suggestedPeople(chats),
    ),
  ));
  if (id == null || !navigator.mounted) return;
  navigator.push(CupertinoPageRoute<void>(
    settings: RouteSettings(name: 'chat/$id'),
    builder: (_) => ChatScreen(service: service, conversationId: id),
  ));
}
