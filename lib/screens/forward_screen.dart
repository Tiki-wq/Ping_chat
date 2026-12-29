import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../chat_locks.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/emoji_text.dart';
import '../widgets/menu.dart';

/// Sends a copy of a message to other chats. Returns how many.
class ForwardScreen extends StatefulWidget {
  const ForwardScreen(
      {super.key, required this.service, required this.message});

  final ChatService service;
  final Message message;

  @override
  State<ForwardScreen> createState() => _ForwardScreenState();
}

class _ForwardScreenState extends State<ForwardScreen> {
  /// So nobody can flood everyone at once.
  static const _most = 5;

  late final Stream<List<Conversation>> _stream =
      widget.service.conversations();
  late final String _myId = widget.service.me!.id;
  final Map<String, Conversation> _chosen = {};
  bool _sending = false;

  void _toggle(Conversation chat) => setState(() {
        if (_chosen.remove(chat.id) == null && _chosen.length < _most) {
          _chosen[chat.id] = chat;
        }
      });

  Future<void> _send() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    final m = widget.message;
    final draft = Draft(
        text: m.text,
        image: m.image,
        sticker: m.sticker,
        gif: m.gif,
        poll: m.poll,
        event: m.event);
    final chats = _chosen.values.toList();
    await Future.wait([
      for (final chat in chats)
        widget.service
            .sendMessage(chat, draft)
            // Without a connection it stays queued and is sent later.
            .timeout(const Duration(seconds: 4), onTimeout: () {})
            .then((_) => _chosen.remove(chat.id), onError: (Object _) => null),
    ]);
    final sent = chats.length - _chosen.length;
    if (!mounted) return;
    if (_chosen.isEmpty) {
      navigator.pop(sent);
      return;
    }
    setState(() => _sending = false);
    messenger.showSnackBar(const SnackBar(
        content: Text('It was not sent to the chats still selected.')));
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
          tooltip: 'Close',
          icon: Icon(CupertinoIcons.xmark, size: 22, color: colors.text),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Forward to',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: StreamBuilder<List<Conversation>>(
        stream: _stream,
        builder: (context, snapshot) {
          final chats = [
            for (final c in snapshot.data ?? const <Conversation>[])
              if ((c.isGroup || c.lastText.isNotEmpty) &&
                  (!ChatLocks.instance.isHidden(c.id) ||
                      ChatLocks.instance.hiddenIsOpen))
                c,
          ];
          if (snapshot.hasError || !snapshot.hasData || chats.isEmpty) {
            return Center(
              child: !snapshot.hasError && !snapshot.hasData
                  ? const CupertinoActivityIndicator()
                  : Text(
                      snapshot.hasError
                          ? 'Could not load your chats.'
                          : 'No chats to forward to yet.',
                      style: TextStyle(fontSize: 16, color: colors.secondary)),
            );
          }
          return ListView(
            children: [
              for (final chat in chats)
                InkWell(
                  onTap: _sending ? null : () => _toggle(chat),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                    child: Row(
                      children: [
                        Avatar.chat(chat, _myId, size: 46),
                        const SizedBox(width: 12),
                        Expanded(
                          child: EmojiText(chat.titleFor(_myId),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  TextStyle(fontSize: 17, color: colors.text)),
                        ),
                        Icon(
                          _chosen.containsKey(chat.id)
                              ? CupertinoIcons.checkmark_circle_fill
                              : CupertinoIcons.circle,
                          color: _chosen.containsKey(chat.id)
                              ? iconTint(colors)
                              : colors.divider,
                          semanticLabel: _chosen.containsKey(chat.id)
                              ? 'Selected'
                              : 'Not selected',
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: BigButton(
              _sending
                  ? 'Sending…'
                  : _chosen.isEmpty
                      ? 'Choose up to $_most chats'
                      : 'Send',
              onTap: _sending || _chosen.isEmpty ? null : _send),
        ),
      ),
    );
  }
}
