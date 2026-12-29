import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/install.dart';
import '../services/install_way.dart';
import '../services/push.dart';
import '../services/push_state.dart';
import '../theme.dart';

/// Opens the browser's install box, or shows the steps where there is none.
Future<void> addToHomeScreen(BuildContext context) async {
  final way = Install.instance.way;
  if (way == InstallWay.none) return;
  if (way == InstallWay.prompt) {
    await Install.instance.prompt();
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.of(context).background,
    builder: (_) => _Steps(way: way),
  );
}

class _Steps extends StatelessWidget {
  const _Steps({required this.way});

  final InstallWay way;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final steps = switch (way) {
      InstallWay.share => const [
          (
            CupertinoIcons.share,
            'Tap your browser’s Share button. If you can’t see it, tap the '
                'three dots first.'
          ),
          (CupertinoIcons.plus_app, 'Scroll down and tap Add to Home Screen.'),
          (CupertinoIcons.checkmark_alt, 'Tap Add.'),
        ],
      InstallWay.menu => const [
          (Icons.more_vert, 'Tap your browser’s menu button.'),
          (Icons.add_to_home_screen, 'Tap Add to Home screen or Install app.'),
          (CupertinoIcons.checkmark_alt, 'Confirm to add Ping.'),
        ],
      _ => const [
          (
            CupertinoIcons.ellipsis,
            'Tap this app’s menu button, then open the page in your browser.'
          ),
          (
            CupertinoIcons.plus_app,
            'In your browser, tap your picture in Ping, then Add to Home '
                'Screen.'
          ),
        ],
    };
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Add Ping to your Home Screen',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: colors.text)),
            const SizedBox(height: 12),
            for (final (icon, text) in steps)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(icon, color: AppColors.accent, size: 26),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(text,
                          style: TextStyle(
                              fontSize: 16, height: 1.35, color: colors.text)),
                    ),
                  ],
                ),
              ),
            if (way == InstallWay.share)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    'You may need to sign in again the first time you open it.',
                    style: TextStyle(fontSize: 14, color: colors.secondary)),
              ),
            const SizedBox(height: 18),
            CupertinoButton(
              color: AppColors.accent,
              onPressed: () => Navigator.pop(context),
              child: const Text('Got it',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Turns notifications on or off, or explains what is in the way. Must run
/// straight after a tap.
Future<void> changeNotifications(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));
  switch (Push.instance.state) {
    case PushState.needsHome:
      await addToHomeScreen(context);
    case PushState.off:
      try {
        final now = await Push.instance.turnOn();
        if (now == PushState.on) say('Notifications are on.');
        if (now == PushState.denied) say(_deniedText);
      } catch (_) {
        say('Could not turn notifications on. Please try again.');
      }
    case PushState.on:
      await Push.instance.turnOff();
      say('Notifications are off on this device.');
    case PushState.denied:
      say(_deniedText);
    case PushState.unavailable:
      break;
  }
}

const _deniedText = 'Notifications are blocked for Ping. Allow them in the '
    'settings of your phone or browser.';

/// A strip above the chats that offers notifications, or a place on the Home
/// Screen, until it is done or closed.
class SetupStrip extends StatefulWidget {
  const SetupStrip({super.key});

  @override
  State<SetupStrip> createState() => _SetupStripState();
}

class _SetupStripState extends State<SetupStrip> {
  static const _homeKey = 'add_to_home_closed';
  static const _pushKey = 'notifications_closed';

  /// Hidden until the saved choices are known, so it never flashes up.
  bool _homeClosed = true;
  bool _pushClosed = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var home = false;
    var push = false;
    try {
      final saved = await SharedPreferences.getInstance();
      home = saved.getBool(_homeKey) ?? false;
      push = saved.getBool(_pushKey) ?? false;
    } catch (_) {}
    if (mounted) {
      setState(() {
        _homeClosed = home;
        _pushClosed = push;
      });
    }
  }

  Future<void> _close(String key) async {
    setState(() {
      if (key == _pushKey) _pushClosed = true;
      _homeClosed = true;
    });
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setBool(key, true);
      await saved.setBool(_homeKey, true);
    } catch (_) {}
  }

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    await changeNotifications(context);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([Install.instance, Push.instance]),
      builder: (context, _) {
        final push = Push.instance.state;
        if (!_pushClosed && push == PushState.off) {
          return _strip(colors, 'Get notified about messages and calls',
              'Turn on', _busy ? null : _turnOn, _pushKey);
        }
        if (!_pushClosed && push == PushState.needsHome) {
          return _strip(
              colors,
              'To get notifications, add Ping to your Home Screen',
              'Add',
              () => addToHomeScreen(context),
              _pushKey);
        }
        if (!_homeClosed && Install.instance.way != InstallWay.none) {
          return _strip(colors, 'Add Ping to your Home Screen', 'Add',
              () => addToHomeScreen(context), _homeKey);
        }
        return const SizedBox.shrink();
      },
    );
  }

  Widget _strip(AppColors colors, String text, String button,
          VoidCallback? onTap, String key) =>
      Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.fromLTRB(12, 5, 0, 5),
        decoration: BoxDecoration(
          color: colors.field,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset('assets/logo.png', width: 34, height: 34),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: colors.text)),
            ),
            TextButton(
              onPressed: onTap,
              child: Text(button,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: () => _close(key),
              icon:
                  Icon(CupertinoIcons.xmark, size: 17, color: colors.secondary),
            ),
          ],
        ),
      );
}
