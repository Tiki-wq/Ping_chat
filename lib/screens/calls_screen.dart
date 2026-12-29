import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/avatar.dart';
import '../widgets/call_buttons.dart';

/// The Calls tab: calls you made, got and missed.
class CallsScreen extends StatelessWidget {
  const CallsScreen({
    super.key,
    required this.service,
    required this.history,
    required this.failed,
    required this.chats,
    required this.onOpen,
    required this.onFriends,
  });

  final ChatService service;

  /// Null until they have loaded.
  final List<CallRecord>? history;
  final bool failed;

  /// Your chats by id, for names and photos.
  final Map<String, Conversation> chats;
  final ValueChanged<String> onOpen;
  final VoidCallback onFriends;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 10, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Calls',
                        style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w700,
                            color: colors.text)),
                  ),
                  // Keeps the title level with the other tabs.
                  const SizedBox(height: 48),
                ],
              ),
            ),
            Expanded(child: _list(colors)),
          ],
        ),
      ),
    );
  }

  Widget _list(AppColors colors) {
    if (failed) {
      return Center(child: _text(colors, 'Could not load your calls.'));
    }
    final all = history;
    if (all == null) return const Center(child: CupertinoActivityIndicator());
    final calls = [
      for (final call in all)
        if (chats[call.conversationId] != null) call,
    ];
    if (calls.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            children: [
              _text(colors, 'Calls you make and get show up here.'),
              CupertinoButton(
                color: AppColors.accent,
                onPressed: onFriends,
                child: const Text('Call a friend',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: calls.length,
      itemBuilder: (_, i) =>
          _tile(colors, calls[i], chats[calls[i].conversationId]!),
    );
  }

  Widget _text(AppColors colors, String text) => Padding(
        padding: const EdgeInsets.all(32),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.secondary, fontSize: 16)),
      );

  Widget _tile(AppColors colors, CallRecord call, Conversation chat) {
    final myId = service.me?.id ?? '';
    final color = call.isMissed ? AppColors.danger : colors.secondary;
    return InkWell(
      onTap: () => onOpen(chat.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Row(
          children: [
            Avatar.chat(chat, myId, size: 50),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(chat.titleFor(myId),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color:
                              call.isMissed ? AppColors.danger : colors.text)),
                  const SizedBox(height: 1),
                  Row(
                    children: [
                      Icon(
                          call.isMine
                              ? CupertinoIcons.arrow_up_right
                              : CupertinoIcons.arrow_down_left,
                          size: 14,
                          color: color),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                            '${call.label}, ${call.video ? 'video' : 'voice'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, color: color)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(listTime(call.at),
                style: TextStyle(fontSize: 14, color: colors.secondary)),
            QuickCallButton(service: service, chat: chat, video: call.video),
          ],
        ),
      ),
    );
  }
}
