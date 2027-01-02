import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'alerts.dart';
import 'appearance.dart';
import 'chat_locks.dart';
import 'config.dart';
import 'data_saver.dart';
import 'drafts.dart';
import 'db/db.dart';
import 'models.dart';
import 'ongoing_call.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/new_password_screen.dart';
import 'screens/splash_screen.dart';
import 'services/chat_service.dart';
import 'referral.dart';
import 'screens/public_profile_screen.dart';
import 'services/demo_chat_service.dart';
import 'services/online_chat_service.dart';
import 'services/screen_watch.dart';
import 'services/updates.dart';
import 'sounds.dart';
import 'supabase_config.dart';
import 'human_native.dart' if (dart.library.js_interop) 'human_web.dart';
import 'screens/updating_screen.dart';
import 'updating.dart';
import 'theme.dart';
import 'wallpapers.dart';
import 'widgets/call_window.dart';

/// The address of the page. Read before Flutter changes it.
Uri? _openedWith;

void main() {
  if (kIsWeb) _openedWith = Uri.base;
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PingStart());
}

/// Plays the splash while everything loads behind it.
class PingStart extends StatefulWidget {
  const PingStart({super.key, this.load = _loadService});

  final Future<ChatService> Function() load;

  /// Kept while trying again, so there is never more than one.
  static OnlineChatService? _online;

  static Future<ChatService> _loadService() async {
    await Future.wait([
      Sounds.instance.load(),
      Appearance.instance.load(),
      Wallpapers.instance.load(),
      Alerts.instance.load(),
      DataSaver.instance.load(),
      Referral.instance.load(_openedWith),
    ]);
    // In case Ping was closed while a view once photo was open.
    ScreenWatch.instance.protect(false).ignore();
    if (!isOnline) return DemoChatService();
    final online = _online ??= () {
      Db.instance = Db(Server(supabaseUrl, supabaseKey,
          prove: turnstileKey.isEmpty ? null : () => proveHuman(turnstileKey)));
      final service = OnlineChatService();
      Updating.instance.ask = service.isUpdating;
      return service;
    }();
    await online.restoreSession(_openedWith);
    _openedWith = null;
    return online;
  }

  @override
  State<PingStart> createState() => _PingStartState();
}

class _PingStartState extends State<PingStart> {
  ChatService? _service;
  String? _error;

  @override
  void initState() {
    super.initState();
    Updating.instance.addListener(_opened);
    _load();
  }

  @override
  void dispose() {
    Updating.instance.removeListener(_opened);
    super.dispose();
  }

  /// Ping could not start while it was closed.
  void _opened() {
    if (!Updating.instance.isOn && _service == null) _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      // A stuck connection should not leave people on the splash.
      final service = await widget.load().timeout(const Duration(seconds: 25));
      if (mounted) setState(() => _service = service);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Ping could not start. Check your connection and try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Updating.instance, OngoingCall.instance]),
        builder: (_, __) {
          final service = _service;
          // A call goes on: it does not need the server.
          if (Updating.instance.isOn && !OngoingCall.instance.isActive) {
            return UpdatingScreen(
                onSignIn: service != null && service.me == null
                    ? () => Updating.instance.isOn = false
                    : null);
          }
          return Splash(
            ready: service != null,
            app: (_) => PingApp(service: service!),
            error: _error,
            onRetry: _load,
          );
        },
      );
}

class PingApp extends StatefulWidget {
  PingApp({super.key, required this.service, Uri? link})
      : link = link ?? (kIsWeb ? Uri.base : null);

  final ChatService service;

  /// The address Ping was opened with.
  final Uri? link;

  @override
  State<PingApp> createState() => _PingAppState();
}

class _PingAppState extends State<PingApp> with WidgetsBindingObserver {
  late final Stream<AppUser?> _auth = widget.service.authChanges;

  /// From the link of a profile or an invitation.
  late final String? _linkUsername =
      widget.link == null ? null : usernameInLink(widget.link!);

  /// Without an account you see the profile first. An invitation goes straight
  /// to making an account.
  late final bool _showsProfile =
      _linkUsername != null && !widget.link!.queryParameters.containsKey('add');

  /// After the profile: whether to make an account (true) or sign in (false).
  bool? _isNew;

  StreamSubscription<AppUser?>? _signedOut;

  final _navigator = GlobalKey<NavigatorState>();
  Timer? _updates;
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    // Before the pages below do the same, so a call gets the back button first.
    WidgetsBinding.instance.addObserver(this);
    _signedOut = widget.service.authChanges.listen((user) {
      if (user != null) return;
      OngoingCall.instance.end();
      Drafts.instance.clear();
      ChatLocks.instance.lock();
    }, onError: (Object _) {});
    _updates = Timer.periodic(
        const Duration(minutes: 30), (_) => Updates.instance.check().ignore());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _leftAt ??= DateTime.now();
      return;
    }
    final left = _leftAt;
    _leftAt = null;
    if (left != null) _update(DateTime.now().difference(left)).ignore();
  }

  /// Opens the newest Ping when you come back to it. Only if there is nothing
  /// to interrupt: otherwise the Chats page offers it.
  Future<void> _update(Duration away) async {
    final back = DateTime.now();
    await Updates.instance.check();
    if (!mounted ||
        !Updates.instance.isReady ||
        away < const Duration(minutes: 1) ||
        DateTime.now().difference(back) > const Duration(seconds: 3) ||
        widget.service.me == null ||
        widget.service.needsPassword.value ||
        OngoingCall.instance.isActive ||
        !Drafts.instance.isEmpty ||
        (_navigator.currentState?.canPop() ?? true)) {
      return;
    }
    Updates.instance.apply();
  }

  @override
  void dispose() {
    _updates?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _signedOut?.cancel();
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async => OngoingCall.instance.handleBack();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Appearance.instance,
      builder: (context, _) => MaterialApp(
        navigatorKey: _navigator,
        themeMode: Appearance.instance.look.mode,
        title: 'Ping',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        builder: (_, child) => CallHost(child: child!),
        home: StreamBuilder<AppUser?>(
          stream: _auth,
          initialData: widget.service.me,
          builder: (context, snapshot) {
            final user = snapshot.data;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: user == null
                  ? _isNew == null && _showsProfile
                      ? PublicProfileScreen(
                          service: widget.service,
                          username: _linkUsername!,
                          onEnter: (isNew) => setState(() => _isNew = isNew))
                      : AuthScreen(service: widget.service, isNew: _isNew)
                  : ValueListenableBuilder(
                      key: ValueKey(user.id),
                      valueListenable: widget.service.needsPassword,
                      builder: (_, needsPassword, __) => needsPassword
                          ? NewPasswordScreen(service: widget.service)
                          : HomeScreen(
                              service: widget.service,
                              addUsername: _linkUsername),
                    ),
            );
          },
        ),
      ),
    );
  }
}
