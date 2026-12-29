import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show RTCVideoView;

import '../nicknames.dart';
import '../services/call_service.dart';
import '../services/call_session.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/avatar.dart';

/// Shows a ringing, active or finished call. Closes itself when it ends.
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.calls,
    required this.session,
    required this.name,
    required this.userId,
    this.onFinished,
  });

  final CallService calls;
  final CallSession session;
  final String name;
  final String userId;

  /// Called once the call is over.
  final ValueChanged<CallSession>? onFinished;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Timer? _clock;
  bool _closing = false;

  CallSession get _call => widget.session;

  @override
  void initState() {
    super.initState();
    widget.calls.busy = true;
    Sounds.instance.inCall = true;
    _call.addListener(_changed);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_call.phase == CallPhase.connected) setState(() {});
    });
    if (_call.phase == CallPhase.incoming) {
      Sounds.instance.startRinging();
      _call.watchIncoming();
    } else {
      _call.call();
    }
  }

  void _changed() {
    if (_call.phase == CallPhase.ringing) {
      Sounds.instance.startRingback();
    } else if (_call.phase != CallPhase.incoming) {
      Sounds.instance.stopRinging();
    }
    if (mounted) setState(() {});
    if (!_call.isOver || _closing) return;
    _closing = true;
    widget.onFinished?.call(_call);
    // Leave the reason on screen long enough to read.
    Timer(Duration(milliseconds: _call.error == null ? 700 : 4500), () {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _call.removeListener(_changed);
    _call.dispose();
    Sounds.instance.stopRinging();
    Sounds.instance.inCall = false;
    widget.calls.busy = false;
    super.dispose();
  }

  String get _status {
    final kind = _call.video ? 'video' : 'voice';
    switch (_call.phase) {
      case CallPhase.incoming:
        return 'Incoming $kind call';
      case CallPhase.starting:
        return 'Starting…';
      case CallPhase.ringing:
        return 'Calling…';
      case CallPhase.connecting:
        return 'Connecting…';
      case CallPhase.connected:
        return _call.reconnecting
            ? 'Reconnecting…'
            : callLength(DateTime.now().difference(_call.connectedAt!));
      case CallPhase.ended:
        return _call.error ?? 'Call ended';
    }
  }

  @override
  Widget build(BuildContext context) {
    final showVideo = _call.video && _call.phase == CallPhase.connected;
    return PopScope(
      canPop: _call.isOver,
      child: Scaffold(
        backgroundColor: const Color(0xFF11162A),
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Kept for voice calls too, because browsers play the sound of the
            // call through this view.
            if (_call.phase == CallPhase.connected)
              Opacity(
                opacity: showVideo ? 1 : 0,
                child: RTCVideoView(_call.remoteView),
              ),
            SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 36),
                  if (!showVideo) ...[
                    const Spacer(),
                    Avatar(name: widget.name, size: 128, userId: widget.userId),
                    const SizedBox(height: 22),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(widget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: showVideo ? 20 : 30,
                            fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(_status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Color(0xFFC3CAE0), fontSize: 17)),
                  ),
                  const Spacer(),
                  if (!_call.isOver) _buttons(),
                  const SizedBox(height: 36),
                ],
              ),
            ),
            if (_call.video &&
                !_call.isOver &&
                !_call.cameraOff &&
                _call.localView.srcObject != null)
              Positioned(
                right: 16,
                top: MediaQuery.paddingOf(context).top + 16,
                width: 104,
                height: 148,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: RTCVideoView(_call.localView, mirror: true),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buttons() {
    if (_call.phase == CallPhase.incoming) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          CallButton(CupertinoIcons.phone_down_fill, 'Decline', _call.hangUp,
              color: AppColors.danger),
          CallButton(
              _call.video
                  ? CupertinoIcons.video_camera_solid
                  : CupertinoIcons.phone_fill,
              'Accept',
              _call.accept,
              color: const Color(0xFF1E9E55)),
        ],
      );
    }
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 18,
      runSpacing: 14,
      children: [
        CallButton(
            _call.muted
                ? CupertinoIcons.mic_slash_fill
                : CupertinoIcons.mic_fill,
            _call.muted ? 'Unmute' : 'Mute',
            _call.toggleMute,
            on: _call.muted),
        if (_call.video)
          CallButton(CupertinoIcons.video_camera_solid,
              _call.cameraOff ? 'Camera on' : 'Camera off', _call.toggleCamera,
              on: _call.cameraOff),
        if (_call.video && !kIsWeb)
          CallButton(CupertinoIcons.camera_rotate, 'Flip', _call.flipCamera),
        if (!kIsWeb)
          CallButton(CupertinoIcons.speaker_3_fill, 'Speaker',
              () => _call.setSpeaker(!_call.speakerOn),
              on: _call.speakerOn),
        CallButton(CupertinoIcons.phone_down_fill, 'End', _call.hangUp,
            color: AppColors.danger),
      ],
    );
  }
}

/// A round button with its name under it.
class CallButton extends StatelessWidget {
  const CallButton(this.icon, this.label, this.onTap,
      {super.key, this.color, this.on = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final bool on;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color ?? (on ? Colors.white : const Color(0xFF39415E)),
              ),
              child: Icon(icon,
                  size: 27, color: on ? const Color(0xFF11162A) : Colors.white),
            ),
            const SizedBox(height: 7),
            Text(label,
                style: const TextStyle(color: Colors.white, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

/// Owns the session of an incoming call, so rebuilding the page can't make a
/// second one.
class IncomingCall extends StatefulWidget {
  const IncomingCall({super.key, required this.calls, required this.call});

  final CallService calls;
  final Call call;

  @override
  State<IncomingCall> createState() => _IncomingCallState();
}

class _IncomingCallState extends State<IncomingCall> {
  late final _session =
      CallSession.incoming(calls: widget.calls, call: widget.call);

  @override
  Widget build(BuildContext context) => CallScreen(
        calls: widget.calls,
        session: _session,
        name: Nicknames.instance.value[widget.call.callerId] ??
            widget.call.callerName,
        userId: widget.call.callerId,
      );
}

/// "2:05" or "1:02:05".
String callLength(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final seconds = two(d.inSeconds % 60);
  return d.inHours > 0
      ? '${d.inHours}:${two(d.inMinutes % 60)}:$seconds'
      : '${d.inMinutes}:$seconds';
}
