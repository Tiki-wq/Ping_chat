import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'alerts.dart';
import 'appearance.dart';
import 'config.dart';
import 'firebase_options.dart';
import 'models.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';
import 'services/chat_service.dart';
import 'services/demo_chat_service.dart';
import 'services/firebase_chat_service.dart';
import 'sounds.dart';
import 'theme.dart';
import 'wallpapers.dart';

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
    ]);
    if (!useFirebase) return DemoChatService();
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform);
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
      final service =
          await widget.load().timeout(const Duration(seconds: 25));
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
  const PingApp({super.key, required this.service});

  final ChatService service;

  @override
  State<PingApp> createState() => _PingAppState();
}

class _PingAppState extends State<PingApp> {
  late final Stream<AppUser?> _auth = widget.service.authChanges;

  /// From an invite link, such as ?add=amina.
  final String? _addUsername = kIsWeb ? Uri.base.queryParameters['add'] : null;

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
        home: StreamBuilder<AppUser?>(
          stream: _auth,
          initialData: widget.service.me,
          builder: (context, snapshot) {
            final user = snapshot.data;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: user == null
                  ? AuthScreen(service: widget.service)
                  : HomeScreen(
                      key: ValueKey(user.id),
                      service: widget.service,
                      addUsername: _addUsername),
            );
          },
        ),
      ),
    );
  }
}
