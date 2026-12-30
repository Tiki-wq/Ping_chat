import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'alerts.dart';
import 'appearance.dart';
import 'chat_locks.dart';
import 'config.dart';
import 'data_saver.dart';
import 'database_config.dart';
import 'drafts.dart';
import 'firebase_options.dart';
import 'models.dart';
import 'ongoing_call.dart';
import 'oracle/oracle_firestore.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/profile_screen.dart' show usernameInLink;
import 'screens/public_profile_screen.dart';
import 'screens/splash_screen.dart';
import 'services/chat_service.dart';
import 'services/demo_chat_service.dart';
import 'services/firebase_chat_service.dart';
import 'services/screen_watch.dart';
import 'sounds.dart';
import 'theme.dart';
import 'wallpapers.dart';
import 'widgets/call_window.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PingStart());
}

/// Plays the splash while everything loads behind it.
class PingStart extends StatefulWidget {
  const PingStart({super.key, this.load = _loadService});

  final Future<ChatService> Function() load;

  static Future<ChatService> _loadService() async {
    await Future.wait([
      Sounds.instance.load(),
      Appearance.instance.load(),
      Wallpapers.instance.load(),
      Alerts.instance.load(),
      DataSaver.instance.load(),
    ]);
    // In case Ping was closed while a view once photo was open.
    ScreenWatch.instance.protect(false).ignore();
    if (!useFirebase) return DemoChatService();
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform);
      if (databaseServer.isNotEmpty) OracleFirestore.use(databaseServer);
    }
    final firebase = FirebaseChatService();
    await firebase.restoreSession();
    return firebase;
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
    _load();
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
  Widget build(BuildContext context) => Splash(
        ready: _service != null,
        app: (_) => PingApp(service: _service!),
        error: _error,
        onRetry: _load,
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

  /// From the link of a profile, such as /@amina.
  late final String? _linkUsername =
      widget.link == null ? null : usernameInLink(widget.link!);

  /// Without an account you see the profile first. After that, this says
  /// whether to make an account (true) or sign in (false).
  bool? _isNew;

  StreamSubscription<AppUser?>? _signedOut;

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
  }

  @override
  void dispose() {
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
                  ? _isNew == null && _linkUsername != null
                      ? PublicProfileScreen(
                          service: widget.service,
                          username: _linkUsername,
                          onEnter: (isNew) => setState(() => _isNew = isNew))
                      : AuthScreen(
                          service: widget.service, isNew: _isNew ?? false)
                  : HomeScreen(
                      key: ValueKey(user.id),
                      service: widget.service,
                      addUsername: _linkUsername),
            );
          },
        ),
      ),
    );
  }
}
