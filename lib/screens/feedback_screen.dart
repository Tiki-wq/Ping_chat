import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../feedback.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/emoji_text.dart';
import '../widgets/feedback_button.dart';
import '../widgets/menu.dart';
import 'profile_screen.dart';

/// Everything people sent with the Feedback button. The database only gives
/// it to accounts that are listed under "admins".
class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  late final _notes = widget.service.feedback();
  bool _done = false;

  Future<void> _open(FeedbackNote note) => showPingSheet<void>(
        context,
        title: note.kind.label,
        builder: (sheet) => _Note(service: widget.service, note: note),
      );

  Color _color(FeedbackKind kind) => switch (kind) {
        FeedbackKind.problem => AppColors.danger,
        FeedbackKind.idea => const Color(0xFF1B8549),
        FeedbackKind.other => const Color(0xFF5A6072),
      };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Feedback')),
      body: StreamBuilder<List<FeedbackNote>>(
        stream: _notes,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _notice(colors, 'Could not load the feedback.');
          }
          final all = snapshot.data;
          if (all == null) {
            return const Center(child: CupertinoActivityIndicator());
          }
          final shown = all.where((n) => n.isDone == _done).toList();
          final open = all.where((n) => !n.isDone).length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    ChoicePill(open == 0 ? 'To do' : 'To do  $open',
                        selected: !_done,
                        onTap: () => setState(() => _done = false)),
                    ChoicePill('Done',
                        selected: _done,
                        onTap: () => setState(() => _done = true)),
                  ],
                ),
              ),
              Expanded(
                child: shown.isEmpty
                    ? _notice(
                        colors,
                        _done
                            ? 'Nothing is marked as done yet.'
                            : 'Nothing to do. New feedback shows up here.')
                    : ListView.separated(
                        padding: EdgeInsets.only(
                            bottom: 24 + MediaQuery.paddingOf(context).bottom),
                        itemCount: shown.length,
                        separatorBuilder: (_, __) => Divider(
                            height: 1, indent: 20, color: colors.divider),
                        itemBuilder: (context, i) => _row(colors, shown[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(AppColors colors, FeedbackNote note) => InkWell(
        onTap: () => _open(note),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                        color: _color(note.kind),
                        borderRadius: BorderRadius.circular(10)),
                    child: Text(note.kind.label,
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: EmojiText(note.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: colors.text)),
                  ),
                  if (note.hasPhoto)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(CupertinoIcons.photo,
                          size: 17, color: colors.secondary),
                    ),
                  Text(listTime(note.at),
                      style: TextStyle(fontSize: 13, color: colors.secondary)),
                ],
              ),
              const SizedBox(height: 7),
              EmojiText(note.text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15.5, height: 1.35, color: colors.text)),
            ],
          ),
        ),
      );

  Widget _notice(AppColors colors, String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: colors.secondary)),
        ),
      );
}

class _Note extends StatefulWidget {
  const _Note({required this.service, required this.note});

  final ChatService service;
  final FeedbackNote note;

  @override
  State<_Note> createState() => _NoteState();
}

class _NoteState extends State<_Note> {
  late final Future<Uint8List?>? _photo = widget.note.hasPhoto
      ? widget.service.feedbackPhoto(widget.note.id)
      : null;

  Future<void> _change(Future<void> Function() work) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    navigator.pop();
    try {
      await work();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Future<void> _message() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final user = await widget.service.loadUser(widget.note.from);
      if (!mounted) return;
      if (user != null) {
        await openChatWith(context, widget.service, user);
        return;
      }
    } catch (_) {}
    messenger.showSnackBar(
        const SnackBar(content: Text('This person could not be found.')));
  }

  Future<void> _delete() async {
    final sure = await confirm(context,
        title: 'Delete this feedback?',
        text: 'It is gone for good.',
        action: 'Delete');
    if (!sure || !mounted) return;
    await _change(() => widget.service.deleteFeedback(widget.note));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final note = widget.note;
    final isMine = note.from == widget.service.me?.id;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${note.name} · ${dayLabel(note.at)} ${clock(note.at)}',
              style: TextStyle(fontSize: 14, color: colors.secondary)),
          const SizedBox(height: 10),
          SelectableText(note.text,
              style:
                  TextStyle(fontSize: 16.5, height: 1.4, color: colors.text)),
          if (_photo != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: FutureBuilder(
                future: _photo,
                builder: (context, snapshot) {
                  final bytes = snapshot.data;
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const SizedBox(
                        height: 120,
                        child: Center(child: CupertinoActivityIndicator()));
                  }
                  if (bytes == null) {
                    return Text('The screenshot could not be loaded.',
                        style: TextStyle(color: colors.secondary));
                  }
                  return Semantics(
                    button: true,
                    label: 'Open the screenshot',
                    child: GestureDetector(
                      onTap: () => showPhoto(context, bytes),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.memory(bytes,
                            height: 220,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter),
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 14),
          Text(note.device,
              style: TextStyle(
                  fontSize: 13, height: 1.35, color: colors.secondary)),
          const SizedBox(height: 16),
          BigButton(note.isDone ? 'Move back to do' : 'Mark as done',
              onTap: () => _change(
                  () => widget.service.setFeedbackDone(note, !note.isDone))),
          if (!isMine) ...[
            const SizedBox(height: 10),
            BigButton('Send a message', quiet: true, onTap: _message),
          ],
          TextButton(
            onPressed: _delete,
            child:
                const Text('Delete', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
  }
}
