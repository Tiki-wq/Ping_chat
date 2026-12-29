import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show RTCVideoView, RTCVideoViewObjectFit;

import '../nicknames.dart';
import '../ongoing_call.dart';
import '../services/call_service.dart';
import '../services/call_session.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../widgets/audio_sheet.dart';
import '../widgets/avatar.dart';
import '../widgets/call_effects.dart';
import '../widgets/call_window.dart';
import '../widgets/menu.dart';
import '../widgets/motion.dart';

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

  /// During a video call the buttons go away until you tap.
  bool _showControls = true;
  Timer? _hide;
  bool _fill = true;

  StreamSubscription<CallReaction>? _reactionSub;
  final List<(int, CallReaction)> _floating = [];
  int _nextReaction = 0;

  /// Where your own picture is, from the top right corner.
  Offset _selfAt = const Offset(16, 16);

  CallSession get _call => widget.session;

  @override
  void initState() {
    super.initState();
    widget.calls.busy = true;
    Sounds.instance.inCall = true;
    OngoingCall.instance.attach(hangUp: _call.hangUp, withUser: widget.userId);
    OngoingCall.instance.addListener(_redraw);
    _call.addListener(_changed);
    _reactionSub = _call.reactions.listen((reaction) {
      if (mounted && _floating.length < 12) {
        setState(() => _floating.add((_nextReaction++, reaction)));
      }
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_call.phase == CallPhase.connected) setState(() {});
    });
    if (_call.phase == CallPhase.incoming) {
      Sounds.instance.startRinging();
      _call.watchIncoming();
    } else {
      _call.call();
    }
    _report();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  void _report() => OngoingCall.instance.update(
        canShrink: _call.phase != CallPhase.incoming && !_call.isOver,
        hasPicture: _showPicture,
      );

  bool get _showPicture =>
      _hasVideo && (!_call.otherCameraOff || _call.otherSharing);

  bool get _hasVideo => _call.video && _call.phase == CallPhase.connected;

  void _hideSoon() {
    _hide?.cancel();
    if (!_hasVideo) return;
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted && _hasVideo) setState(() => _showControls = false);
    });
  }

  void _toggleControls() {
    if (!_hasVideo) return;
    setState(() => _showControls = !_showControls);
    if (_showControls) _hideSoon();
  }

  void _sound() => showAudioSheet(
        context,
        volume: _call.volume,
        onVolume: _call.setVolume,
        onOutput: _call.useOutput,
        onMicrophone: _call.useMicrophone,
      );

  Future<void> _more() async {
    final choice = await showPingMenu<String>(
      context,
      header: _reactionRow(),
      items: [
        if (_call.video)
          MenuItem(
              'fill',
              _fill ? 'Show the whole picture' : 'Fill the screen',
              _fill
                  ? CupertinoIcons.arrow_down_right_arrow_up_left
                  : CupertinoIcons.arrow_up_left_arrow_down_right),
        if (_call.video && kIsWeb)
          MenuItem(
              'screen',
              _call.sharingScreen ? 'Stop sharing screen' : 'Share my screen',
              CupertinoIcons.rectangle_on_rectangle),
        const MenuItem('games', 'Play a game', CupertinoIcons.game_controller),
        const MenuItem(
            'sound', 'Speaker and microphone', CupertinoIcons.speaker_2),
      ],
    );
    if (!mounted || _call.isOver) return;
    if (choice == 'fill') setState(() => _fill = !_fill);
    if (choice == 'sound') _sound();
    if (choice == 'games') {
      OngoingCall.instance
          .openGames(([widget.calls.me.id, widget.userId]..sort()).join('_'));
    }
    if (choice == 'screen' && !await _call.toggleScreen() && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Your screen was not shared. Phones and some browsers '
              'can’t do it.')));
    }
  }

  Widget _reactionRow() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final emoji in callReactions)
              Pressable(
                label: 'Send $emoji',
                onTap: () => _call.react(emoji),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: EmojiText(emoji, style: const TextStyle(fontSize: 32)),
                ),
              ),
          ],
        ),
      );

  void _changed() {
    if (_call.phase == CallPhase.connected && _hide == null) _hideSoon();
    if (_call.isOver) _showControls = true;
    if (_call.phase == CallPhase.ringing) {
      Sounds.instance.startRingback();
    } else if (_call.phase != CallPhase.incoming) {
      Sounds.instance.stopRinging();
    }
    if (mounted) {
      _report();
      setState(() {});
    }
    if (!_call.isOver || _closing) return;
    _closing = true;
    widget.onFinished?.call(_call);
    // Leave the reason on screen long enough to read.
    Timer(Duration(milliseconds: _call.error == null ? 700 : 4500), () {
      if (mounted) OngoingCall.instance.close();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _hide?.cancel();
    _reactionSub?.cancel();
    OngoingCall.instance.removeListener(_redraw);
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
    if (OngoingCall.instance.isSmall) {
      return SmallCall(
        name: widget.name,
        status: _status,
        isMuted: _call.muted,
        avatar: Avatar(name: widget.name, size: 44, userId: widget.userId),
        picture: _showPicture
            ? RTCVideoView(_call.remoteView,
                objectFit: _call.otherSharing
                    ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                    : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
            : null,
        onEnd: _call.isOver ? null : _call.hangUp,
      );
    }
    final hasVideo = _hasVideo;
    final showPicture = _showPicture;
    final ringing = _call.phase == CallPhase.incoming ||
        _call.phase == CallPhase.starting ||
        _call.phase == CallPhase.ringing;
    return PopScope(
      // Back puts the call aside, see OngoingCall.handleBack.
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0E1224),
        body: Stack(
          fit: StackFit.expand,
          children: [
            CallBackdrop(color: AppColors.accent),
            // Kept for voice calls too, because browsers play the sound of the
            // call through this view.
            if (_call.phase == CallPhase.connected)
              Opacity(
                opacity: showPicture ? 1 : 0,
                child: RTCVideoView(
                  _call.remoteView,
                  // A shared screen must never be cut off.
                  objectFit: _fill && !_call.otherSharing
                      ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
                      : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                ),
              ),
            // Above the picture, because browsers don't pass taps through it.
            // Swiping down puts the call aside.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: hasVideo ? _toggleControls : null,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) > 300) {
                  OngoingCall.instance.shrink();
                }
              },
            ),
            if (showPicture)
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _showControls ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, 0.25, 0.65, 1],
                        colors: [
                          Color(0xB3000000),
                          Color(0x00000000),
                          Color(0x00000000),
                          Color(0xCC000000),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            SafeArea(
              child: IgnorePointer(
                ignoring: !_showControls,
                child: AnimatedOpacity(
                  opacity: _showControls ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: Column(
                    children: [
                      SizedBox(height: showPicture ? 14 : 36),
                      if (!showPicture) ...[
                        const Spacer(),
                        PingRings(
                          size: 132,
                          active: ringing,
                          child: Avatar(
                              name: widget.name,
                              size: 132,
                              userId: widget.userId),
                        ),
                        SizedBox(height: ringing ? 64 : 24),
                      ],
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: EmojiText(widget.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: showPicture ? 20 : 30,
                                fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_call.phase == CallPhase.connected &&
                                _call.quality != CallQuality.unknown) ...[
                              _QualityBars(_call.quality),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(_status,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      color: Color(0xFFD5DAEA),
                                      fontSize: 17,
                                      fontFeatures: [
                                        FontFeature.tabularFigures()
                                      ])),
                            ),
                          ],
                        ),
                      ),
                      if (_note != null) _pill(_note!),
                      const Spacer(),
                      if (!_call.isOver) _buttons(),
                      const SizedBox(height: 28),
                    ],
                  ),
                ),
              ),
            ),
            if (_call.phase != CallPhase.incoming &&
                !_call.isOver &&
                _showControls)
              const SafeArea(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                      padding: EdgeInsets.all(12), child: ShrinkButton()),
                ),
              ),
            if (_call.video &&
                !_call.isOver &&
                (!_call.cameraOff || _call.sharingScreen) &&
                _call.localView.srcObject != null)
              _self(context),
            for (final (id, reaction) in _floating)
              FloatingEmoji(
                key: ValueKey(id),
                emoji: reaction.emoji,
                fromRight: reaction.isMine,
                seed: id,
                onDone: () {
                  if (mounted) {
                    setState(() => _floating.removeWhere((f) => f.$1 == id));
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  /// What is worth knowing about the other person right now.
  String? get _note {
    if (_call.phase != CallPhase.connected) return null;
    final first = widget.name.split(' ').first;
    if (_call.sharingScreen) return 'You are sharing your screen';
    if (_call.cameraProblem != null) return _call.cameraProblem;
    if (_call.volume == 0) return 'Sound is off';
    if (_call.otherSharing) return '$first is sharing their screen';
    if (_call.otherMuted) return '$first is muted';
    if (_call.video && _call.otherCameraOff) return '$first’s camera is off';
    if (_call.quality == CallQuality.poor) return 'Weak connection';
    return null;
  }

  Widget _pill(String text) => Container(
        margin: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0x99000000),
          borderRadius: BorderRadius.circular(16),
        ),
        child: EmojiText(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 14)),
      );

  /// Your own picture. Drag it out of the way and it moves to a corner.
  Widget _self(BuildContext context) {
    const width = 108.0, height = 152.0;
    final screen = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final maxRight = screen.width - width - 16;
    final maxTop = screen.height - height - safe.vertical - 16;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      right: _selfAt.dx.clamp(16, max(16, maxRight)).toDouble(),
      top: safe.top + _selfAt.dy.clamp(16, max(16, maxTop)).toDouble(),
      width: width,
      height: height,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => setState(() =>
            _selfAt = Offset(_selfAt.dx - d.delta.dx, _selfAt.dy + d.delta.dy)),
        onPanEnd: (_) => setState(() => _selfAt = Offset(
            _selfAt.dx > maxRight / 2 ? maxRight : 16,
            _selfAt.dy > maxTop / 2 ? max(16, maxTop - 190) : 16)),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [
              BoxShadow(color: Color(0x66000000), blurRadius: 18),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: IgnorePointer(
              child: RTCVideoView(_call.localView,
                  mirror: true,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
            ),
          ),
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
    return CallBar(children: [
      kIsWeb
          ? CallButton(
              _call.volume == 0
                  ? CupertinoIcons.speaker_slash_fill
                  : CupertinoIcons.speaker_3_fill,
              'Speaker',
              _sound,
              on: _call.volume == 0)
          : CallButton(
              _call.speakerOn
                  ? CupertinoIcons.speaker_3_fill
                  : CupertinoIcons.ear,
              _call.speakerOn ? 'Speaker' : 'Earpiece',
              () => _call.setSpeaker(!_call.speakerOn),
              on: _call.speakerOn),
      CallButton(
          _call.muted ? CupertinoIcons.mic_slash_fill : CupertinoIcons.mic_fill,
          _call.muted ? 'Unmute' : 'Mute',
          _call.toggleMute,
          on: _call.muted),
      if (_call.video)
        CallButton(CupertinoIcons.video_camera_solid,
            _call.cameraOff ? 'Camera on' : 'Camera off', _call.toggleCamera,
            on: _call.cameraOff),
      if (_call.video && !kIsWeb)
        CallButton(CupertinoIcons.camera_rotate, 'Flip', _call.flipCamera),
      if (_call.phase == CallPhase.connected)
        CallButton(CupertinoIcons.ellipsis, 'More', _more),
      CallButton(CupertinoIcons.phone_down_fill, 'End', _call.hangUp,
          color: AppColors.danger),
    ]);
  }
}

/// The glassy bar that holds the buttons of a call.
class CallBar extends StatelessWidget {
  const CallBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          color: const Color(0x8020263C),
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: const Color(0x26FFFFFF)),
        ),
        child: LayoutBuilder(builder: (context, box) {
          // Closer together on a small phone, so they stay in one row.
          final each = (box.maxWidth / children.length).clamp(58.0, 70.0);
          return Wrap(
            alignment: WrapAlignment.center,
            runSpacing: 12,
            children: [
              for (final child in children) SizedBox(width: each, child: child),
            ],
          );
        }),
      );
}

class _QualityBars extends StatelessWidget {
  const _QualityBars(this.quality);

  final CallQuality quality;

  @override
  Widget build(BuildContext context) {
    final (bars, color, label) = switch (quality) {
      CallQuality.good => (3, const Color(0xFF4CD787), 'Good connection'),
      CallQuality.fair => (2, const Color(0xFFFFC94D), 'Fair connection'),
      _ => (1, const Color(0xFFFF7B72), 'Weak connection'),
    };
    return Semantics(
      label: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 1; i <= 3; i++)
            Container(
              width: 4,
              height: 4.0 + i * 3,
              margin: const EdgeInsets.only(right: 2),
              decoration: BoxDecoration(
                color: i <= bars ? color : Colors.white30,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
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
      child: Pressable(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color ?? (on ? Colors.white : const Color(0x33FFFFFF)),
              ),
              child: Icon(icon,
                  size: 25, color: on ? const Color(0xFF11162A) : Colors.white),
            ),
            const SizedBox(height: 7),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label,
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
            ),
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
