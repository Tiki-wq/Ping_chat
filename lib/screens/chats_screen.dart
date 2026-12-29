import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/add_to_home.dart';
import '../widgets/chat_tile.dart';
import '../widgets/story_row.dart';
import 'pin_screen.dart';

/// The Chats tab: stories on top, then your chats.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({
    super.key,
    required this.service,
    required this.me,
    required this.chats,
    required this.failed,
    required this.stories,
    required this.nameOf,
    required this.onOpen,
    required this.onNewChat,
    required this.onNewStory,
    required this.onOpenStory,
  });

  final ChatService service;
  final AppUser me;

  /// Null until they have loaded.
  final List<Conversation>? chats;
  final bool failed;
  final List<Story> stories;
  final String Function(String userId) nameOf;
  final ValueChanged<String> onOpen;
  final VoidCallback onNewChat;
  final VoidCallback onNewStory;
  final void Function(String userId, List<Story> stories) onOpenStory;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  String _filter = '';

  AppUser get _me => widget.me;

  Future<void> _hold(Conversation chat) async {
    final pinned = chat.pinnedBy.contains(_me.id);
    final choice = await showCupertinoModalPopup<String>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(chat.titleFor(_me.id)),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, 'pin'),
            child: Text(pinned ? 'Unpin chat' : 'Pin to the top'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, 'hide'),
            child: const Text('Hide chat'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'hide' && !widget.service.hidden.value.hasPin) {
      if (!await unlockHidden(context, widget.service) || !mounted) return;
    }
    try {
      if (choice == 'pin') {
        await widget.service.setPinned(chat.id, !pinned);
        return;
      }
      await widget.service.setChatHidden(chat.id, true);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(
            content: Text('Chat hidden. Find it in Me, under Hidden chats.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  List<Conversation> _visible(List<Conversation> all) {
    final q = _filter.trim().toLowerCase();
    final shown = all.where((c) {
      // A one-to-one chat appears once it has a first message.
      if (!c.isGroup && c.lastText.isEmpty) return false;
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
                    onPressed: widget.onNewChat,
                    icon: const Icon(CupertinoIcons.square_pencil,
                        color: AppColors.accent, size: 27),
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
            if (_filter.isEmpty) const SetupStrip(),
            if (_filter.isEmpty)
              StoryRow(
                me: _me,
                stories: widget.stories
                    .where((s) =>
                        !widget.service.blocked.value.containsKey(s.ownerId))
                    .toList(),
                nameOf: widget.nameOf,
                onAdd: widget.onNewStory,
                onOpen: widget.onOpenStory,
              ),
            Expanded(
              child: _list(colors),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(AppColors colors) {
    if (widget.failed) return _notice(colors, 'Could not load your chats.');
    final all = widget.chats;
    if (all == null) return const Center(child: CupertinoActivityIndicator());
    final chats = _visible(all);
    if (chats.isEmpty) {
      return _notice(
          colors,
          _filter.isEmpty
              ? 'No chats yet. Tap the pencil to start one.'
              : 'No results for “$_filter”.');
    }
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: chats.length,
      separatorBuilder: (_, __) =>
          Divider(height: 1, indent: 88, color: colors.divider),
      itemBuilder: (_, i) => ChatTile(
        chat: chats[i],
        myId: _me.id,
        onTap: () => widget.onOpen(chats[i].id),
        onHold: () => _hold(chats[i]),
      ),
    );
  }

  Widget _notice(AppColors colors, String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.secondary, fontSize: 16)),
        ),
      );
}
