import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../ongoing_call.dart';
import '../services/call_check.dart';
import '../services/relay.dart';
import '../chat_locks.dart';
import '../services/chat_service.dart';
import '../widgets/pin_pad.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../widgets/avatar.dart';

/// Last seen, blocked people, and deleting your account.
class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  late bool _shares = !widget.service.me!.hidesSeen;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Null before the first test.
  String? _callTest;
  bool _testing = false;

  Future<void> _testCalls() async {
    setState(() {
      _testing = true;
      _callTest = 'Testing… this can take 15 seconds.';
    });
    var works = false;
    try {
      works = await canReachRelay();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _testing = false;
      _callTest = works
          ? 'This network works for calls, using '
              '${Relay.instance.isOwn ? 'Ping’s own relay' : 'the free shared relay'}. '
              'Run the test on the other phone too.'
          : 'Ping can’t reach the call relay from here. Calls on the same '
              'Wi-Fi can still work, but calls between different networks may '
              'not. Try another network. If it fails everywhere, '
              '${Relay.instance.isOwn ? 'Ping’s relay may be down.' : 'the free shared relay is probably down.'}';
    });
  }

  Future<void> _setShares(bool value) async {
    setState(() => _shares = value);
    try {
      await widget.service.setHidesSeen(!value);
    } catch (_) {
      if (mounted) setState(() => _shares = !value);
      _say('That did not go through. Please try again.');
    }
  }

  late bool _showsFriends = !widget.service.me!.hidesFriends;

  Future<void> _setShowsFriends(bool value) async {
    setState(() => _showsFriends = value);
    try {
      await widget.service.setHidesFriends(!value);
    } catch (_) {
      if (mounted) setState(() => _showsFriends = !value);
      _say('That did not go through. Please try again.');
    }
  }

  Widget _switch(AppColors colors, String label, bool value,
          ValueChanged<bool> onChanged) =>
      MergeSemantics(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
          decoration: BoxDecoration(
            color: colors.field,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(fontSize: 17, color: colors.text)),
              ),
              CupertinoSwitch(
                value: value,
                activeTrackColor: AppColors.accent,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      );

  Future<void> _changePin() async {
    final had = ChatLocks.instance.hasPin;
    if (had &&
        !await askForPin(context, widget.service, title: 'Your PIN now')) {
      return;
    }
    if (!mounted) return;
    if (await choosePin(context)) _say('Your chat PIN is saved.');
    if (mounted) setState(() {});
  }

  Future<void> _unblock(String id, String name) async {
    try {
      await widget.service.unblock(id);
      _say('$name is unblocked.');
    } catch (_) {
      _say('Could not unblock them. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 26, 4, 10),
          child: Text(text,
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: colors.text)),
        );
    Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(text,
              style: TextStyle(fontSize: 14, color: colors.secondary)),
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
        title: Text('Privacy and account',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          heading('Online and last seen'),
          _switch(colors, 'Share when I’m online', _shares, _setShares),
          note(
              'Friends and people you have messaged can see it, and so can the '
              'admin of Ping. If you turn this off, you won’t see when others '
              'are online either.'),
          heading('Friends'),
          _switch(colors, 'Let friends see my friends', _showsFriends,
              _setShowsFriends),
          note('Used for “friends in common” and quick add.'),
          heading('Blocked people'),
          ValueListenableBuilder<Map<String, String>>(
            valueListenable: widget.service.blocked,
            builder: (_, blocked, __) => blocked.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text('You haven’t blocked anyone.',
                        style:
                            TextStyle(fontSize: 16, color: colors.secondary)),
                  )
                : Column(
                    children: [
                      for (final entry in blocked.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Avatar(
                                  name: entry.value,
                                  size: 40,
                                  userId: entry.key),
                              const SizedBox(width: 12),
                              Expanded(
                                child: EmojiText(entry.value,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 17, color: colors.text)),
                              ),
                              TextButton(
                                onPressed: () =>
                                    _unblock(entry.key, entry.value),
                                child: const Text('Unblock'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          heading('Hidden and locked chats'),
          SizedBox(
            height: 50,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.text,
                side: BorderSide(color: colors.divider),
              ),
              onPressed: _changePin,
              child: Text(
                  ChatLocks.instance.hasPin
                      ? 'Change chat PIN'
                      : 'Choose a chat PIN',
                  style: const TextStyle(fontSize: 17)),
            ),
          ),
          note('Press and hold a chat to hide it or lock it. The PIN keeps '
              'people who borrow your phone out of those chats. It works on '
              'this device only.'),
          heading('Calls'),
          SizedBox(
            height: 50,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.text,
                side: BorderSide(color: colors.divider),
              ),
              onPressed: _testing ? null : _testCalls,
              child: const Text('Test calls', style: TextStyle(fontSize: 17)),
            ),
          ),
          note(_callTest ??
              'If calls get stuck on “Connecting…”, run this on both phones.'),
          heading('Your account'),
          SizedBox(
            height: 50,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                side: BorderSide(color: colors.divider),
              ),
              onPressed: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                      builder: (_) =>
                          DeleteAccountScreen(service: widget.service))),
              child: const Text('Delete my account',
                  style: TextStyle(fontSize: 17)),
            ),
          ),
        ],
      ),
    );
  }
}

class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      OngoingCall.instance.end();
      await widget.service.deleteAccount(_password.text);
      navigator.popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ChatException
            ? e.message
            : 'Could not delete your account. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    Widget line(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(text,
              style: TextStyle(fontSize: 16, height: 1.4, color: colors.text)),
        );
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: colors.background,
          surfaceTintColor: Colors.transparent,
          centerTitle: true,
          leading: IconButton(
            tooltip: 'Back',
            icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
          ),
          title: Text('Delete account',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: colors.text)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            line('This deletes your profile, photo, username and stories, and '
                'takes you out of your groups. It can’t be undone.'),
            line('Messages you already sent stay in other people’s chats, '
                'under the name “Deleted account”. Unsend anything you '
                'don’t want to leave behind first.'),
            const SizedBox(height: 8),
            TextField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Your password',
                filled: true,
                fillColor: colors.field,
                border: UnderlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style: const TextStyle(color: AppColors.danger)),
              ),
            const SizedBox(height: 18),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC62828),
                    foregroundColor: Colors.white),
                onPressed: _busy || _password.text.isEmpty ? null : _delete,
                child: Text(_busy ? 'Deleting…' : 'Delete my account',
                    style: const TextStyle(fontSize: 17)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
