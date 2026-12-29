import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show RTCVideoRenderer, RTCVideoView, RTCVideoViewObjectFit;

import '../nicknames.dart';
import '../models.dart';
import '../ongoing_call.dart';
import '../services/call_service.dart';
import '../services/chat_service.dart';
import '../services/group_call_session.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../voice_player.dart';
import '../widgets/audio_sheet.dart';
import '../widgets/avatar.dart';
import '../widgets/call_effects.dart';
import '../widgets/call_window.dart';
import 'call_screen.dart' show CallBar, CallButton;

const _backdrop = Color(0xFF11162A);

/// Starts a group call, or joins the one that is going on.
void openGroupCall(
  BuildContext context,
  ChatService service,
  Conversation chat, {
  required bool video,
}) {
  final groupCalls = service.groupCalls;
  final calls = service.calls;
  if (groupCalls == null || calls == null || calls.busy) return;
  calls.busy = true;
  final going = chat.call;
  final joining = going != null && going.isLive;
  final session = GroupCallSession(
    room: groupCalls.room(chat.id, joining ? going.id : groupCalls.newId()),
    myId: groupCalls.me.id,
    joinId: groupCalls.newId(),
    video: joining ? going.video : video,
    isStarting: !joining,
  );
  if (!joining) {
    service
        .sendMessage(chat,
            Draft.notice('started a group ${video ? 'video' : 'voice'} call'))
        .ignore();
  }
  OngoingCall.instance.show(GroupCallScreen(
    onGames: () => OngoingCall.instance.openGames(chat.id),
    calls: calls,
    session: session,
    title: chat.titleFor(groupCalls.me.id),
    myName: groupCalls.me.name,
    nameOf: chat.nameOf,
  ));
}

/// Rings for a group call. Returns true if you choose to join.
class IncomingGroupCall extends StatefulWidget {
  const IncomingGroupCall({
    super.key,
    required this.title,
    required this.callerName,
    required this.video,
    required this.stillGoing,
  });

  final String title;
  final String callerName;
  final bool video;

  /// Sends false when the call is over.
  final Stream<bool> stillGoing;

  @override
  State<IncomingGroupCall> createState() => _IncomingGroupCallState();
}

class _IncomingGroupCallState extends State<IncomingGroupCall> {
  Timer? _giveUp;
  StreamSubscription<bool>? _sub;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    Sounds.instance.inCall = true;
    Sounds.instance.startRinging();
    _giveUp = Timer(const Duration(seconds: 40), () => _close(false));
    _sub = widget.stillGoing.listen((going) {
      if (!going) _close(false);
    }, onError: (Object _) {});
  }

  void _close(bool join) {
    if (_done || !mounted) return;
    _done = true;
    _quiet();
    Navigator.of(context).pop(join);
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    _sub?.cancel();
    // Already done before joining: by now that call may be going on.
    if (!_done) _quiet();
    super.dispose();
  }

  void _quiet() {
    Sounds.instance.stopRinging();
    Sounds.instance.inCall = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _backdrop,
      body: SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              const Spacer(),
              PingRings(
                size: 128,
                child: Avatar(name: widget.title, size: 128, isGroup: true),
              ),
              const SizedBox(height: 64),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: EmojiText(widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 6),
              EmojiText(
                  '${widget.callerName} started a '
                  '${widget.video ? 'video' : 'voice'} call',
                  textAlign: TextAlign.center,
                  style:
                      const TextStyle(color: Color(0xFFC3CAE0), fontSize: 17)),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  CallButton(CupertinoIcons.phone_down_fill, 'Decline',
                      () => _close(false),
                      color: AppColors.danger),
                  CallButton(
                      widget.video
                          ? CupertinoIcons.video_camera_solid
                          : CupertinoIcons.phone_fill,
                      'Join',
                      () => _close(true),
                      color: const Color(0xFF1E9E55)),
                ],
              ),
              const SizedBox(height: 36),
            ],
          ),
        ),
      ),
    );
  }
}

class GroupCallScreen extends StatefulWidget {
  const GroupCallScreen({
    super.key,
    required this.calls,
    required this.session,
    required this.title,
    required this.myName,
    required this.nameOf,
    this.onGames,
  });

  /// Shared with one-to-one calls, so only one call can be open.
  final CallService? calls;
  final GroupCallSession session;
  final String title;
  final String myName;
  final String Function(String userId) nameOf;
  final VoidCallback? onGames;

  @override
  State<GroupCallScreen> createState() => _GroupCallScreenState();
}

class _GroupCallScreenState extends State<GroupCallScreen> {
  bool _closing = false;

  GroupCallSession get _call => widget.session;

  @override
  void initState() {
    super.initState();
    widget.calls?.busy = true;
    Sounds.instance.inCall = true;
    VoicePlayer.instance.stop();
    OngoingCall.instance.attach(hangUp: _call.hangUp);
    OngoingCall.instance.addListener(_redraw);
    _call.addListener(_changed);
    _call.start();
    _report();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  void _report() => OngoingCall.instance
      .update(canShrink: !_call.isOver, hasPicture: _picture != null);

  /// The first other person with their camera on.
  GroupPeer? get _picture => !_call.video || _call.isOver
      ? null
      : _call.peers.where((p) => p.connected && !p.cameraOff).firstOrNull;

  void _changed() {
    if (mounted) {
      _report();
      setState(() {});
    }
    if (!_call.isOver || _closing) return;
    _closing = true;
    Timer(Duration(milliseconds: _call.error == null ? 400 : 2800), () {
      if (mounted) OngoingCall.instance.close();
    });
  }

  @override
  void dispose() {
    OngoingCall.instance.removeListener(_redraw);
    _call.removeListener(_changed);
    _call.dispose();
    Sounds.instance.inCall = false;
    widget.calls?.busy = false;
    super.dispose();
  }

  String get _status {
    if (_call.error != null) return _call.error!;
    if (_call.isOver) return 'Call ended';
    if (!_call.joined) return 'Joining…';
    if (_call.unreachable.isNotEmpty) {
      final names = _call.unreachable
          .map((id) => widget.nameOf(id).split(' ').first)
          .join(', ');
      return 'Could not connect to $names. Try another network.';
    }
    if (_call.cameraProblem != null) return _call.cameraProblem!;
    final others = _call.peers.length;
    return others == 0 ? 'Waiting for others to join' : '${others + 1} people';
  }

  @override
  Widget build(BuildContext context) {
    if (OngoingCall.instance.isSmall) {
      final peer = _picture;
      return SmallCall(
        name: widget.title,
        status: _status,
        isMuted: _call.muted,
        avatar: Avatar(name: widget.title, size: 44, isGroup: true),
        picture: peer == null
            ? null
            : RTCVideoView(peer.view,
                key: ValueKey(peer.joinId),
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
        onEnd: _call.isOver ? null : _call.hangUp,
      );
    }
    final tiles = [
      _tile(
        key: 'me',
        userId: _call.myId,
        name: widget.myName,
        label: 'You',
        view: _call.localView,
        showVideo: _call.video &&
            !_call.cameraOff &&
            _call.localView.srcObject != null,
        muted: _call.muted,
        mirror: true,
      ),
      for (final peer in _call.peers)
        _tile(
          key: peer.joinId,
          userId: peer.id,
          name: widget.nameOf(peer.id),
          label: peer.connected
              ? shortName(peer.id, widget.nameOf(peer.id))
              : 'Connecting…',
          view: peer.connected ? peer.view : null,
          showVideo: _call.video && peer.connected && !peer.cameraOff,
          muted: peer.muted,
        ),
    ];
    return PopScope(
      // Back puts the call aside, see OngoingCall.handleBack.
      canPop: false,
      child: Scaffold(
        backgroundColor: _backdrop,
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 64),
                    child: EmojiText(widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: EmojiText(_status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Color(0xFFC3CAE0), fontSize: 15)),
                  ),
                  const SizedBox(height: 10),
                  Expanded(child: _grid(tiles)),
                  const SizedBox(height: 14),
                  if (!_call.isOver) _buttons(),
                  const SizedBox(height: 18),
                ],
              ),
              if (!_call.isOver)
                const Positioned(left: 12, top: 8, child: ShrinkButton()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _grid(List<Widget> tiles) {
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth > box.maxHeight;
      final columns = tiles.length <= 2
          ? (wide ? tiles.length : 1)
          : (wide && tiles.length > 4 ? 3 : 2);
      final rows = (tiles.length / columns).ceil();
      const gap = 8.0;
      final width = (box.maxWidth - 20 - gap * (columns - 1)) / columns;
      final height = (box.maxHeight - gap * (rows - 1)) / rows;
      return Center(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles)
              SizedBox(
                  key: tile.key,
                  width: width.floorToDouble(),
                  height: height.floorToDouble(),
                  child: tile),
          ],
        ),
      );
    });
  }

  Widget _tile({
    required String key,
    required String userId,
    required String name,
    required String label,
    required RTCVideoRenderer? view,
    required bool showVideo,
    required bool muted,
    bool mirror = false,
  }) {
    return ClipRRect(
      key: ValueKey(key),
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: const Color(0xFF222A45),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Also there without video, because browsers play the sound
            // through this view.
            if (view != null && (showVideo || !mirror))
              Opacity(
                opacity: showVideo ? 1 : 0,
                child: RTCVideoView(view,
                    mirror: mirror,
                    objectFit:
                        RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
              ),
            if (!showVideo)
              Center(child: Avatar(name: name, size: 76, userId: userId)),
            Positioned(
              left: 10,
              bottom: 10,
              right: 10,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xB3000000),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (muted) ...[
                        const Icon(CupertinoIcons.mic_slash_fill,
                            color: Colors.white,
                            size: 14,
                            semanticLabel: 'Muted'),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: EmojiText(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 14)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _sound() => showAudioSheet(
        context,
        volume: _call.volume,
        onVolume: _call.setVolume,
        onOutput: _call.useOutput,
      );

  Widget _buttons() => CallBar(
        children: [
          if (kIsWeb)
            CallButton(
                _call.volume == 0
                    ? CupertinoIcons.speaker_slash_fill
                    : CupertinoIcons.speaker_3_fill,
                'Speaker',
                _sound,
                on: _call.volume == 0),
          CallButton(
              _call.muted
                  ? CupertinoIcons.mic_slash_fill
                  : CupertinoIcons.mic_fill,
              _call.muted ? 'Unmute' : 'Mute',
              _call.toggleMute,
              on: _call.muted),
          if (_call.video)
            CallButton(
                CupertinoIcons.video_camera_solid,
                _call.cameraOff ? 'Camera on' : 'Camera off',
                _call.toggleCamera,
                on: _call.cameraOff),
          if (_call.video && !kIsWeb)
            CallButton(CupertinoIcons.camera_rotate, 'Flip', _call.flipCamera),
          if (!kIsWeb)
            CallButton(
                _call.speakerOn
                    ? CupertinoIcons.speaker_3_fill
                    : CupertinoIcons.ear,
                _call.speakerOn ? 'Speaker' : 'Earpiece',
                () => _call.setSpeaker(!_call.speakerOn),
                on: _call.speakerOn),
          if (widget.onGames != null)
            CallButton(
                CupertinoIcons.game_controller, 'Games', widget.onGames!),
          CallButton(CupertinoIcons.phone_down_fill, 'Leave', _call.hangUp,
              color: AppColors.danger),
        ],
      );
}
