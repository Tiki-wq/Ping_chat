import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../hidden_chats.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/chat_tile.dart';
import '../widgets/menu.dart';
import 'chat_screen.dart';

/// Your hidden chats. Only opened after the PIN.
class HiddenChatsScreen extends StatefulWidget {
  const HiddenChatsScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<HiddenChatsScreen> createState() => _HiddenChatsScreenState();
}

class _HiddenChatsScreenState extends State<HiddenChatsScreen>
    with WidgetsBindingObserver {
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Locks again if you were away for a minute.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    if (state != AppLifecycleState.resumed) {
      _leftAt ??= DateTime.now();
      return;
    }
    final left = _leftAt;
    _leftAt = null;
    if (left != null &&
        DateTime.now().difference(left) >= const Duration(minutes: 1)) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  late final _chats = widget.service.conversations();
  late final String _myId = widget.service.me!.id;

  Future<void> _unhide(Conversation chat) async {
    final sure = await showPingMenu<bool>(context,
        title: chat.titleFor(_myId),
        items: const [MenuItem(true, 'Stop hiding', CupertinoIcons.eye)]);
    if (sure != true) return;
    try {
      await widget.service.setChatHidden(chat.id, false);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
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
        title: Text('Hidden chats',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: ValueListenableBuilder<HiddenChats>(
        valueListenable: widget.service.hidden,
        builder: (context, hidden, _) => StreamBuilder<List<Conversation>>(
          stream: _chats,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: CupertinoActivityIndicator());
            }
            final chats = [
              for (final c in snapshot.data!)
                if (hidden.ids.contains(c.id)) c,
            ];
            if (chats.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                      'No hidden chats. To hide one, hold it down in your '
                      'chat list.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.secondary, fontSize: 16)),
                ),
              );
            }
            return Column(
              children: [
                Expanded(
                  child: ListView.separated(
                    itemCount: chats.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, indent: 88, color: colors.divider),
                    itemBuilder: (_, i) => ChatTile(
                      chat: chats[i],
                      myId: _myId,
                      onTap: () =>
                          Navigator.of(context).push(CupertinoPageRoute<void>(
                        builder: (_) => ChatScreen(
                            service: widget.service,
                            conversationId: chats[i].id),
                      )),
                      onHold: () => _unhide(chats[i]),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('Hold a chat down to stop hiding it.',
                        style:
                            TextStyle(fontSize: 14, color: colors.secondary)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
