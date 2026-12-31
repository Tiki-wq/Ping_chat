import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../announcement.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/announcement_card.dart';
import '../widgets/emoji_text.dart';
import '../widgets/menu.dart';

/// Where the admin writes to everybody. The database refuses anybody else.
class AnnounceScreen extends StatefulWidget {
  const AnnounceScreen(
      {super.key, required this.service, required this.people});

  final ChatService service;

  /// How many will see it.
  final int people;

  @override
  State<AnnounceScreen> createState() => _AnnounceScreenState();
}

class _AnnounceScreenState extends State<AnnounceScreen> {
  final _words = EmojiTextController();
  Announcement? _now;
  bool _busy = false;

  String get _text => _words.text.trim();

  @override
  void initState() {
    super.initState();
    _words.addListener(() => setState(() {}));
    _load().ignore();
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final now = await widget.service.announcement();
    if (mounted) setState(() => _now = now);
  }

  Future<void> _do(Future<void> Function() work, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    var text = done;
    try {
      await work();
      await _load();
      Announcements.instance.load(widget.service.announcement).ignore();
    } catch (_) {
      text = 'That did not go through. Please try again.';
    }
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _send() async {
    final words = _text;
    final sure = await confirm(context,
        title: 'Send this to everybody?',
        text: '${widget.people} people will see it at the top of their chats.',
        action: 'Send to everybody',
        danger: false);
    if (!sure || !mounted) return;
    await _do(() async {
      await widget.service.sendAnnouncement(words);
      _words.clear();
    }, 'Sent to everybody.');
  }

  Future<void> _end() async {
    final sure = await confirm(context,
        title: 'Take it down?',
        text: 'Nobody will see it any more.',
        action: 'Take it down');
    if (!sure || !mounted) return;
    await _do(widget.service.endAnnouncement, 'Taken down.');
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final now = _now;
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 10),
          child: Text(text,
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: colors.text)),
        );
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
        title: Text('Announcement',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: ListView(
        padding:
            EdgeInsets.only(bottom: 28 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (now != null) ...[
            heading('Showing now'),
            AnnouncementCard(now.words),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text('Sent ${agoText(now.at).toLowerCase()}',
                          style:
                              TextStyle(fontSize: 14, color: colors.secondary)),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _end,
                    child: const Text('Take it down',
                        style:
                            TextStyle(fontSize: 16, color: AppColors.danger)),
                  ),
                ],
              ),
            ),
          ],
          heading(now == null ? 'Write to everybody' : 'Write a new one'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _words,
              minLines: 3,
              maxLines: 8,
              maxLength: Announcement.maxLength,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(fontSize: 17, color: colors.text),
              decoration: InputDecoration(
                hintText: 'New in Ping: play Word tiles with a friend!',
                hintStyle: TextStyle(color: colors.secondary),
                filled: true,
                fillColor: colors.field,
                contentPadding: const EdgeInsets.all(16),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          if (_text.isNotEmpty) ...[
            heading('How people see it'),
            AnnouncementCard(_text),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: BigButton(_busy ? 'One moment…' : 'Send to everybody',
                onTap: _busy || _text.isEmpty ? null : _send),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Text(
                'It stays at the top of everybody’s chats for a week, or until '
                'they close it. A new one takes the place of the last. It '
                'doesn’t send a notification.',
                style: TextStyle(
                    fontSize: 14, height: 1.35, color: colors.secondary)),
          ),
        ],
      ),
    );
  }
}
