import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../chat_locks.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/emoji_text.dart';
import 'chat_screen.dart';

/// Messages you kept.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  late final Stream<List<SavedMessage>> _stream =
      widget.service.savedMessages();

  Future<void> _drop(SavedMessage m) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.service.dropSaved(m.id);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Saved messages',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: StreamBuilder<List<SavedMessage>>(
        stream: _stream,
        builder: (context, snapshot) {
          // Hidden and locked chats keep their secrets here too.
          final all = [
            for (final m in snapshot.data ?? const <SavedMessage>[])
              if (!ChatLocks.instance.isPrivate(m.conversationId)) m,
          ];
          if (all.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                    snapshot.hasError
                        ? 'Could not load your saved messages.'
                        : 'Nothing saved yet. Press and hold a message and '
                            'choose Save.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: colors.secondary)),
              ),
            );
          }
          return ListView.separated(
            itemCount: all.length,
            separatorBuilder: (_, __) =>
                Divider(height: 1, indent: 20, color: colors.divider),
            itemBuilder: (_, i) {
              final m = all[i];
              return InkWell(
                onTap: () => Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                        settings:
                            RouteSettings(name: 'chat/${m.conversationId}'),
                        builder: (_) => ChatScreen(
                            service: widget.service,
                            conversationId: m.conversationId))),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 11, 8, 11),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            EmojiText(
                                '${m.from == m.chat ? m.from : '${m.from} in ${m.chat}'}'
                                ' · ${listTime(m.at)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 14, color: colors.secondary)),
                            const SizedBox(height: 3),
                            EmojiText(m.text,
                                maxLines: 6,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 16.5,
                                    height: 1.3,
                                    color: colors.text)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        onPressed: () => _drop(m),
                        icon: Icon(CupertinoIcons.bookmark_fill,
                            size: 21, color: colors.tint),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
