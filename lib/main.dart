import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'appearance.dart';
import 'config.dart';
import 'firebase_options.dart';
import 'models.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'services/chat_service.dart';
import 'services/demo_chat_service.dart';
import 'services/firebase_chat_service.dart';
import 'services/screen_watch.dart';
import 'sounds.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Sounds.instance.load();
  await Appearance.instance.load();
  // In case Ping was closed while a view once photo was open.
  ScreenWatch.instance.protect(false);
  ChatService service;
  if (useFirebase) {
    await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform);
    final firebase = FirebaseChatService();
    await firebase.restoreSession();
    service = firebase;
  } else {
    service = DemoChatService();
  }
  runApp(PingApp(service: service));
}

class PingApp extends StatefulWidget {
  const PingApp({super.key, required this.service});

  final ChatService service;

  @override
  State<PingApp> createState() => _PingAppState();
}

class _PingAppState extends State<PingApp> {
  late final Stream<AppUser?> _auth = widget.service.authChanges;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: Appearance.instance,
      builder: (context, mode, _) => MaterialApp(
        themeMode: mode,
        title: 'Ping',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: StreamBuilder<AppUser?>(
          stream: _auth,
          initialData: widget.service.me,
          builder: (context, snapshot) {
            final user = snapshot.data;
            return user == null
                ? AuthScreen(service: widget.service)
                : HomeScreen(key: ValueKey(user.id), service: widget.service);
          },
        ),
      ),
    );
  }
}
