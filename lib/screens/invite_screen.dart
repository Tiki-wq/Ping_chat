import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../share_native.dart' if (dart.library.js_interop) '../share_web.dart';
import '../theme.dart';
import '../widgets/card_list.dart';
import '../widgets/menu.dart';
import '../widgets/person_tile.dart';
import 'profile_screen.dart';

void openInvite(BuildContext context, ChatService service) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (_) => InviteScreen(service: service)));

/// Your own link, and everyone who joined Ping with it.
class InviteScreen extends StatefulWidget {
  const InviteScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  late Future<List<String>> _joined = widget.service.referrals();

  String get _link => profileLink(widget.service.me?.username ?? '');

  Future<void> _share() async {
    final text = 'Join me on Ping! We can chat, call and share stories: $_link';
    if (canShare) {
      await shareText(text);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(
          content: Text('Invitation copied. Paste it to a friend.')));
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
        title: Text('Invite friends',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: ListView(
        padding:
            EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            decoration: BoxDecoration(
                color: colors.field, borderRadius: BorderRadius.circular(28)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Ping is better with your friends',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: colors.text)),
                const SizedBox(height: 6),
                Text(
                    'Send them your link. When they make an account with it, '
                    'they show up here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 15.5, height: 1.35, color: colors.secondary)),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                  decoration: BoxDecoration(
                      color: colors.background,
                      borderRadius: BorderRadius.circular(24)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(_link.replaceFirst('https://', ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, color: colors.text)),
                      ),
                      IconButton(
                        tooltip: 'Copy my link',
                        onPressed: () => copyProfileLink(
                            context, widget.service.me?.username ?? ''),
                        icon: Icon(CupertinoIcons.doc_on_doc,
                            size: 20, color: colors.tint),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                BigButton('Invite a friend', onTap: _share),
              ],
            ),
          ),
          FutureBuilder<List<String>>(
            future: _joined,
            builder: (context, found) {
              if (found.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    children: [
                      _note(colors, 'Could not load who joined.'),
                      const SizedBox(height: 14),
                      PillButton('Try again',
                          onTap: () => setState(
                              () => _joined = widget.service.referrals())),
                    ],
                  ),
                );
              }
              final ids = found.data;
              if (ids == null) {
                return const Padding(
                    padding: EdgeInsets.all(28),
                    child: CupertinoActivityIndicator());
              }
              if (ids.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(28),
                  child: _note(colors, 'Nobody has joined with your link yet.'),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                    child: Text(
                        ids.length == 1
                            ? '1 friend joined with your link'
                            : '${ids.length} friends joined with your link',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.text)),
                  ),
                  ListenableBuilder(
                    listenable: People.instance,
                    builder: (context, _) =>
                        CardGroup(children: [for (final id in ids) _tile(id)]),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _tile(String id) {
    final user =
        People.instance.find(id) ?? AppUser(id: id, name: '…', username: '');
    return PersonTile(
      key: ValueKey(id),
      id: id,
      name: user.name,
      detail: user.username.isEmpty ? '' : '@${user.username}',
      onTap: () => openProfile(context, widget.service, user),
      trailing: [FriendButton(service: widget.service, user: user)],
    );
  }

  Widget _note(AppColors colors, String text) => Text(text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 15.5, color: colors.secondary));
}
