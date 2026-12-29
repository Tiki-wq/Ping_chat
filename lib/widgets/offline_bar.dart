import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../daily_limit.dart';
import '../services/chat_service.dart';
import '../theme.dart';

/// Says that there is no connection. Waits a moment, so a short gap or the
/// first second after opening Ping doesn't show it.
class OfflineBar extends StatefulWidget {
  const OfflineBar(this.service, {super.key});

  final ChatService service;

  @override
  State<OfflineBar> createState() => _OfflineBarState();
}

class _OfflineBarState extends State<OfflineBar> {
  Timer? _wait;
  bool _shows = false;

  @override
  void initState() {
    super.initState();
    widget.service.offline.addListener(_changed);
    DailyLimit.isReached.addListener(_redraw);
    _changed();
  }

  @override
  void dispose() {
    widget.service.offline.removeListener(_changed);
    DailyLimit.isReached.removeListener(_redraw);
    _wait?.cancel();
    super.dispose();
  }

  void _redraw() {
    // Not during a screen update.
    scheduleMicrotask(() {
      if (mounted) setState(() {});
    });
  }

  void _changed() {
    _wait?.cancel();
    if (widget.service.offline.value) {
      _wait = Timer(const Duration(seconds: 4), () {
        if (!mounted) return;
        setState(() => _shows = true);
        DailyLimit.check(widget.service.checkLimit);
      });
    } else {
      DailyLimit.isReached.value = false;
      if (!_shows) return;
      // Not during a screen update.
      scheduleMicrotask(() {
        if (mounted) setState(() => _shows = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      child: !_shows
          ? const SizedBox(width: double.infinity)
          : Container(
              width: double.infinity,
              color: colors.field,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(
                children: [
                  Icon(
                      DailyLimit.isReached.value
                          ? CupertinoIcons.clock
                          : CupertinoIcons.wifi_slash,
                      size: 18,
                      color: colors.text),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        DailyLimit.isReached.value
                            ? DailyLimit.message
                            : 'No connection. Your messages go out when it is '
                                'back.',
                        style: TextStyle(fontSize: 14.5, color: colors.text)),
                  ),
                ],
              ),
            ),
    );
  }
}
