import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/avatar.dart';
import '../widgets/call_buttons.dart';

/// The Friends tab: everyone you have written to, in order of name.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({
    super.key,
    required this.service,
    required this.chats,
    required this.loaded,
    required this.failed,
    required this.onOpen,
    required this.onAdd,
  });

  final ChatService service;

  /// Your one-to-one chat with each friend.
  final List<Conversation> chats;
  final bool loaded;
  final bool failed;
  final ValueChanged<String> onOpen;
  final VoidCallback onAdd;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  String _filter = '';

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
                    child: Text('Friends',
                        style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w700,
                            color: colors.text)),
                  ),
                  IconButton(
                    tooltip: 'Find a friend',
                    onPressed: widget.onAdd,
                    icon: const Icon(CupertinoIcons.person_add,
                        color: AppColors.accent, size: 27),
                  ),
                ],
              ),
            ),
            if (widget.chats.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: CupertinoSearchTextField(
                  placeholder: 'Search your friends',
                  onChanged: (value) => setState(() => _filter = value),
                  backgroundColor: colors.field,
                  style: TextStyle(color: colors.text, fontSize: 17),
                ),
              ),
            Expanded(child: _list(colors)),
          ],
        ),
      ),
    );
  }

  Widget _list(AppColors colors) {
    if (widget.failed && !widget.loaded) {
      return _notice(colors, 'Could not load your friends.');
    }
    if (!widget.loaded) {
      return const Center(child: CupertinoActivityIndicator());
    }
    if (widget.chats.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            children: [
              _notice(colors,
                  'People you message show up here. Find someone by their username to start.'),
              CupertinoButton(
                color: AppColors.accent,
                onPressed: widget.onAdd,
                child: const Text('Find a friend',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      );
    }
    final myId = widget.service.me?.id ?? '';
    final q = _filter.trim().toLowerCase();
    final friends = [
      for (final c in widget.chats)
        if (c.titleFor(myId).toLowerCase().contains(q)) c,
    ]..sort((a, b) => a
        .titleFor(myId)
        .toLowerCase()
        .compareTo(b.titleFor(myId).toLowerCase()));
    if (friends.isEmpty) {
      return _notice(colors, 'No friends match “$_filter”.');
    }
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: friends.length,
      itemBuilder: (_, i) => _FriendTile(
        key: ValueKey(friends[i].id),
        service: widget.service,
        chat: friends[i],
        myId: myId,
        onOpen: () => widget.onOpen(friends[i].id),
      ),
    );
  }

  Widget _notice(AppColors colors, String text) => Center(
        heightFactor: widget.chats.isEmpty && widget.loaded ? 1 : null,
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.secondary, fontSize: 16)),
        ),
      );
}

class _FriendTile extends StatefulWidget {
  const _FriendTile({
    super.key,
    required this.service,
    required this.chat,
    required this.myId,
    required this.onOpen,
  });

  final ChatService service;
  final Conversation chat;
  final String myId;
  final VoidCallback onOpen;

  @override
  State<_FriendTile> createState() => _FriendTileState();
}

class _FriendTileState extends State<_FriendTile> {
  StreamSubscription<Presence?>? _sub;
  Timer? _refresh;
  Presence? _presence;

  @override
  void initState() {
    super.initState();
    final friend = widget.chat.othersThan(widget.myId).first;
    // They share it once they have written to you, and only if you share
    // yours too.
    if ((widget.service.me?.hidesSeen ?? true) ||
        !widget.chat.spoke.contains(friend)) {
      return;
    }
    _sub = widget.service.presence(friend).listen(
        (value) => setState(() => _presence = value),
        onError: (Object _) => setState(() => _presence = null));
    // "Online" gets old when nothing new arrives.
    _refresh =
        Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final presence = _presence;
    final online = presence?.isOnline ?? false;
    return InkWell(
      onTap: widget.onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Row(
          children: [
            Stack(
              children: [
                Avatar.chat(widget.chat, widget.myId, size: 50),
                if (online)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 15,
                      height: 15,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E9E55),
                        shape: BoxShape.circle,
                        border:
                            Border.all(color: colors.background, width: 2.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.chat.titleFor(widget.myId),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: colors.text)),
                  if (presence != null)
                    Text(seenText(presence),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 14, color: colors.secondary)),
                ],
              ),
            ),
            QuickCallButton(
                service: widget.service, chat: widget.chat, video: false),
            QuickCallButton(
                service: widget.service, chat: widget.chat, video: true),
          ],
        ),
      ),
    );
  }
}
