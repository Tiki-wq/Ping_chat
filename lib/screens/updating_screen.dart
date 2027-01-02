import 'dart:async';

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../theme.dart';
import '../updating.dart';

/// What everybody sees while an admin has closed Ping. It goes away by itself.
class UpdatingScreen extends StatefulWidget {
  const UpdatingScreen({super.key, this.onSignIn});

  /// The way in for an admin who is signed out.
  final VoidCallback? onSignIn;

  @override
  State<UpdatingScreen> createState() => _UpdatingScreenState();
}

class _UpdatingScreenState extends State<UpdatingScreen> {
  late final Timer _timer = Timer.periodic(
      const Duration(seconds: 20), (_) => Updating.instance.check().ignore());

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Ping',
        debugShowCheckedModeBanner: false,
        themeMode: Appearance.instance.look.mode,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: Builder(builder: _page),
      );

  Widget _page(BuildContext context) {
    final colors = AppColors.of(context);
    Widget line(String text) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 17, height: 1.4, color: colors.secondary)),
        );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                children: [
                  Image.asset('assets/logo.png',
                      width: 92, height: 92, excludeFromSemantics: true),
                  const SizedBox(height: 22),
                  Semantics(
                    header: true,
                    child: Text('Ping is getting an update',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 27,
                            fontWeight: FontWeight.w700,
                            color: colors.text)),
                  ),
                  line('We will be back soon. Your chats, friends and photos '
                      'are safe.'),
                  line('This page opens Ping by itself when it is ready.'),
                  if (widget.onSignIn != null) ...[
                    const SizedBox(height: 26),
                    TextButton(
                      onPressed: widget.onSignIn,
                      child: Text('Sign in as an admin',
                          style:
                              TextStyle(fontSize: 15, color: colors.secondary)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
