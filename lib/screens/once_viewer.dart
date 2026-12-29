import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/screen_watch.dart';

/// Shows a view once photo. It was already deleted or marked as opened, so
/// closing this is the end of it.
class OnceViewer extends StatefulWidget {
  const OnceViewer({super.key, required this.photo});

  final Uint8List photo;

  @override
  State<OnceViewer> createState() => _OnceViewerState();
}

class _OnceViewerState extends State<OnceViewer> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ScreenWatch.instance.protect(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ScreenWatch.instance.protect(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving Ping closes the photo for good.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Gone once you close it',
              style: TextStyle(fontSize: 16)),
        ),
        body: SizedBox.expand(
          child: InteractiveViewer(
            maxScale: 5,
            child: Image.memory(widget.photo,
                gaplessPlayback: true, semanticLabel: 'View once photo'),
          ),
        ),
      );
}
