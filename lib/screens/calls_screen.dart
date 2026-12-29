import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../nicknames.dart';
import '../start_call.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/person_tile.dart';
import 'profile_screen.dart';

/// Every one-to-one call you made or got.
class CallsScreen extends StatefulWidget {
  const CallsScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  late Stream<List<PastCall>> _calls = widget.service.pastCalls();
  bool _onlyMissed = false;

  bool _notPublished(Object? e) =>
      e is FirebaseException &&
      const {'permission-denied', 'failed-precondition'}.contains(e.code);

  Future<void> _callBack(AppUser user, {required bool video}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await widget.service.openConversation([user]);
      final chat = await widget.service.conversation(id).first;
      startCall(widget.service, chat!, video: video);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Could not start the call. Please try again.')));
    }
  }

  String _describe(PastCall call) {
    final kind = call.video ? 'video' : 'voice';
    final what = call.isMissed
        ? 'Missed $kind call'
        : call.wasMine
            ? switch (call.status) {
                'missed' => 'No answer',
                'declined' => 'Declined',
                _ => 'Outgoing $kind call',
              }
            : call.status == 'declined'
                ? 'You declined'
                : 'Incoming $kind call';
    return '$what · ${dayLabel(call.at)} ${clock(call.at)}';
  }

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
              padding: const EdgeInsets.fromLTRB(20, 10, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Calls',
                        style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            color: colors.text)),
                  ),
                  PillButton(_onlyMissed ? 'Show all' : 'Missed',
                      quiet: !_onlyMissed,
                      onTap: () => setState(() => _onlyMissed = !_onlyMissed)),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<List<PastCall>>(
                stream: _calls,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _notice(
                        colors,
                        _notPublished(snapshot.error)
                            ? 'Your calls can’t be shown yet. The new Firestore '
                                'rules and indexes need to be published first.'
                            : 'Could not load your calls. Check your '
                                'connection.',
                        retry: true);
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CupertinoActivityIndicator());
                  }
                  final calls = [
                    for (final call in snapshot.data!)
                      if ((!_onlyMissed || call.isMissed) &&
                          !widget.service.hidden.value.hidesChatWith(
                              call.otherId, widget.service.me?.id ?? ''))
                        call,
                  ];
                  if (calls.isEmpty) {
                    return _notice(
                        colors,
                        _onlyMissed
                            ? 'No missed calls.'
                            : 'No calls yet. Open a chat and tap the phone to '
                                'start one.');
                  }
                  return ListenableBuilder(
                    listenable:
                        Listenable.merge([People.instance, Nicknames.instance]),
                    builder: (context, _) => ListView.builder(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: calls.length,
                      itemBuilder: (_, i) => _tile(colors, calls[i], i),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(AppColors colors, PastCall call, int i) {
    final user = People.instance.find(call.otherId) ??
        AppUser(
            id: call.otherId,
            name: call.name.isEmpty ? 'Someone' : call.name,
            username: '');
    return FadeSlideIn(
      key: ValueKey(call.id),
      index: i,
      child: PersonTile(
        id: user.id,
        name: user.name,
        detail: _describe(call),
        onTap: () => openProfile(context, widget.service, user),
        trailing: [
          Icon(
              call.wasMine
                  ? CupertinoIcons.phone_arrow_up_right
                  : CupertinoIcons.phone_arrow_down_left,
              size: 18,
              color: call.isMissed ? AppColors.danger : colors.secondary),
          if (widget.service.calls != null)
            IconButton(
              tooltip: 'Call ${user.name}',
              onPressed: () => _callBack(user, video: call.video),
              icon: Icon(
                  call.video
                      ? CupertinoIcons.video_camera_solid
                      : CupertinoIcons.phone_fill,
                  color: colors.tint,
                  size: call.video ? 27 : 22),
            )
          else
            IconButton(
              tooltip: 'Message ${user.name}',
              onPressed: () => openChatWith(context, widget.service, user),
              icon: Icon(CupertinoIcons.chat_bubble_fill,
                  color: iconTint(colors), size: 22),
            ),
        ],
      ),
    );
  }

  Widget _notice(AppColors colors, String text, {bool retry = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.phone, size: 44, color: colors.secondary),
              const SizedBox(height: 14),
              Text(text,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: colors.secondary)),
              if (retry) ...[
                const SizedBox(height: 16),
                PillButton('Try again',
                    onTap: () =>
                        setState(() => _calls = widget.service.pastCalls())),
              ],
            ],
          ),
        ),
      );
}
