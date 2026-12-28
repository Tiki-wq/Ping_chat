import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../call_config.dart';
import 'call_service.dart';

enum CallPhase { incoming, starting, ringing, connecting, connected, ended }

/// Runs one call from start to finish and tells the screen when it changes.
class CallSession extends ChangeNotifier {
  CallSession.outgoing({
    required this.calls,
    required this.video,
    required String this.conversationId,
    required String this.calleeId,
  })  : _incoming = null,
        phase = CallPhase.starting;

  CallSession.incoming({required this.calls, required Call call})
      : _incoming = call,
        _callId = call.id,
        video = call.video,
        conversationId = null,
        calleeId = null,
        phase = CallPhase.incoming;

  static const _ringFor = Duration(seconds: 40);

  final CallService calls;
  final bool video;
  final String? conversationId;
  final String? calleeId;
  final Call? _incoming;

  final localView = rtc.RTCVideoRenderer();
  final remoteView = rtc.RTCVideoRenderer();

  CallPhase phase;
  String? error;
  bool muted = false;
  bool cameraOff = false;
  bool speakerOn = false;
  bool reconnecting = false;
  DateTime? connectedAt;
  Duration? length;

  String? _callId;
  rtc.RTCPeerConnection? _peer;
  rtc.MediaStream? _localStream;
  StreamSubscription<Call?>? _callSub;
  StreamSubscription<Map<String, dynamic>>? _candidateSub;
  Timer? _ringTimer;
  Timer? _connectTimer;
  bool _answerApplied = false;
  bool _viewsReady = false;
  bool _disposed = false;
  final List<Future<DocumentReference<Map<String, dynamic>>>> _sent = [];

  bool get isOver => phase == CallPhase.ended;

  /// False if the call failed before it could ring the other person.
  bool get wasPlaced => _callId != null;

  void _set(CallPhase value) {
    if (isOver) return;
    phase = value;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Closes an incoming call if the caller gives up before it is answered.
  void watchIncoming() => _watch();

  Future<void> call() => _guard(() async {
        await _prepare();
        if (isOver) return;
        final offer = await _peer!.createOffer({});
        final id = await calls.create(
          conversationId: conversationId!,
          calleeId: calleeId!,
          video: video,
          offer: {'sdp': offer.sdp, 'type': offer.type},
        );
        _callId = id;
        if (isOver) {
          await calls.finish(id, 'missed'); // Hung up while still starting.
          return;
        }
        _set(CallPhase.ringing);
        _watch();
        // This starts the search for routes, so the call must be saved first.
        await _peer?.setLocalDescription(offer);
        _ringTimer = Timer(_ringFor, () => _finish('missed'));
      });

  Future<void> accept() => _guard(() async {
        _set(CallPhase.connecting);
        _giveUpSoon();
        await _prepare();
        if (isOver) return;
        final offer = _incoming!.offer!;
        await _peer!.setRemoteDescription(rtc.RTCSessionDescription(
            offer['sdp'] as String?, offer['type'] as String?));
        final answer = await _peer!.createAnswer({});
        await _peer!.setLocalDescription(answer);
        if (isOver) return;
        await calls.accept(_callId!, {'sdp': answer.sdp, 'type': answer.type});
        _listenForCandidates();
      });

  /// "Connecting" must never go on for ever.
  void _giveUpSoon() {
    _connectTimer = Timer(const Duration(seconds: 35), () {
      if (connectedAt != null || isOver) return;
      error = _noRoute;
      _finish('ended');
    });
  }

  static const _noRoute = 'The two networks could not connect. Try another '
      'network, or run Test calls in Privacy and account.';

  void hangUp() => _finish(switch (phase) {
        CallPhase.incoming => 'declined',
        CallPhase.starting || CallPhase.ringing => 'missed',
        _ => 'ended',
      });

  Future<void> _guard(Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      if (isOver) return;
      final text = e.toString();
      error = text.contains('NotAllowed') || text.contains('ermission')
          ? (text.contains('permission-denied')
              ? 'Firebase refused the call. Publish the new Firestore rules.'
              : 'Allow the microphone${video ? ' and camera' : ''} to call.')
          : text.contains('NotFound')
              ? 'No microphone${video ? ' or camera' : ''} found.'
              : 'The call could not start. Please try again.';
      await _finish('ended');
    }
  }

  Future<void> _prepare() async {
    await localView.initialize();
    await remoteView.initialize();
    _viewsReady = true;
    final stream = await rtc.navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': video ? {'facingMode': 'user'} : false,
    });
    if (isOver) {
      _stop(stream); // Hung up while the permission box was open.
      return;
    }
    _localStream = stream;
    if (video) localView.srcObject = stream;

    final peer = await rtc.createPeerConnection({'iceServers': iceServers});
    _peer = peer;
    peer.onIceCandidate = (candidate) {
      final id = _callId;
      if (id == null || isOver || candidate.candidate == null) return;
      final sending = calls.addCandidate(id, {
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
      sending.ignore(); // One lost route is fine: there are several.
      _sent.add(sending);
    };
    peer.onTrack = (event) {
      if (isOver || event.streams.isEmpty) return;
      remoteView.srcObject = event.streams.first;
      _changed();
    };
    peer.onConnectionState = (state) {
      switch (state) {
        case rtc.RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          connectedAt ??= DateTime.now();
          _connectTimer?.cancel();
          reconnecting = false;
          _set(CallPhase.connected);
        case rtc.RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          reconnecting = true;
          _changed();
        case rtc.RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          error = connectedAt == null ? _noRoute : 'The connection was lost.';
          _finish('ended');
        default:
          break;
      }
    };
    for (final track in stream.getTracks()) {
      await peer.addTrack(track, stream);
    }
    if (video && !kIsWeb) await setSpeaker(true);
    _changed();
  }

  void _watch() {
    _callSub = calls.watch(_callId!).listen((call) async {
      if (isOver) return;
      if (call == null || call.isOver) {
        if (call?.status == 'declined') error = 'Call declined';
        await _finish(null);
        return;
      }
      final answer = call.answer;
      if (_incoming == null && answer != null && !_answerApplied) {
        _answerApplied = true;
        _ringTimer?.cancel();
        _set(CallPhase.connecting);
        _giveUpSoon();
        await _guard(() async {
          await _peer?.setRemoteDescription(rtc.RTCSessionDescription(
              answer['sdp'] as String?, answer['type'] as String?));
          _listenForCandidates();
        });
      }
    }, onError: (Object _) => _finish('ended'));
  }

  void _listenForCandidates() {
    if (isOver) return;
    _candidateSub = calls.candidates(_callId!).listen((c) {
      _peer
          ?.addCandidate(rtc.RTCIceCandidate(c['candidate'] as String?,
              c['sdpMid'] as String?, (c['sdpMLineIndex'] as num?)?.toInt()))
          .ignore();
    }, onError: (Object _) {});
  }

  void toggleMute() {
    muted = !muted;
    for (final track in _localStream?.getAudioTracks() ?? const []) {
      track.enabled = !muted;
    }
    _changed();
  }

  void toggleCamera() {
    cameraOff = !cameraOff;
    for (final track in _localStream?.getVideoTracks() ?? const []) {
      track.enabled = !cameraOff;
    }
    _changed();
  }

  Future<void> flipCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? const [];
    if (tracks.isEmpty) return;
    try {
      await rtc.Helper.switchCamera(tracks.first);
    } catch (_) {}
  }

  Future<void> setSpeaker(bool on) async {
    speakerOn = on;
    _changed();
    try {
      await rtc.Helper.setSpeakerphoneOn(on);
    } catch (_) {}
  }

  void _stop(rtc.MediaStream stream) {
    for (final track in stream.getTracks()) {
      track.stop();
    }
    stream.dispose().ignore();
  }

  /// Pass null when the other person already ended the call.
  Future<void> _finish(String? status) async {
    if (isOver) return;
    final start = connectedAt;
    if (start != null) length = DateTime.now().difference(start);
    _set(CallPhase.ended);
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _callSub?.cancel();
    _candidateSub?.cancel();

    final stream = _localStream;
    _localStream = null;
    if (_viewsReady) {
      localView.srcObject = null;
      remoteView.srcObject = null;
    }
    if (stream != null) _stop(stream);
    try {
      await _peer?.close();
    } catch (_) {}
    _peer = null;

    final id = _callId;
    try {
      if (id != null && status != null) await calls.finish(id, status);
    } catch (_) {
      // Nothing useful to tell the user: the call is over either way.
    }
    // These include IP addresses, so one failure must not keep the others.
    for (final sending in _sent) {
      try {
        await (await sending).delete();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    if (!isOver) hangUp();
    _disposed = true;
    if (_viewsReady) {
      localView.dispose();
      remoteView.dispose();
    }
    super.dispose();
  }
}
