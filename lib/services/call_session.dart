import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../data_saver.dart';
import 'call_media.dart';
import 'call_service.dart';
import 'relay.dart';

/// Emojis you can send during a call. Anything else is ignored.
const callReactions = ['❤️', '😂', '👏', '🔥', '👍', '😮'];

/// How well the connection is doing.
enum CallQuality { unknown, poor, fair, good }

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

  /// What the other person told us over the call itself.
  bool otherMuted = false;
  bool otherCameraOff = false;
  bool otherSharing = false;

  /// True while they see your screen instead of your camera.
  bool sharingScreen = false;

  /// 0 is silent, 1 is full volume.
  double volume = 1;
  CallQuality quality = CallQuality.unknown;

  final _reactions = StreamController<CallReaction>.broadcast();

  /// Reactions from both sides, as they happen.
  Stream<CallReaction> get reactions => _reactions.stream;

  rtc.RTCDataChannel? _channel;
  rtc.MediaStream? _screen;
  rtc.RTCRtpSender? _videoSender;
  rtc.RTCRtpSender? _audioSender;
  Timer? _qualityTimer;
  DateTime? connectedAt;
  Duration? length;

  String? _callId;
  rtc.RTCPeerConnection? _peer;
  rtc.MediaStream? _localStream;

  /// Why your camera is off although you did not turn it off.
  String? cameraProblem;
  bool _retrying = false;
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
  void watchIncoming() {
    Relay.instance.servers().ignore(); // Ready by the time you answer.
    _watch();
    // The caller's phone may have died, and then nobody else would stop it.
    _ringTimer =
        Timer(_ringFor + const Duration(seconds: 10), () => _finish('missed'));
  }

  Future<void> call() => _guard(() async {
        await _prepare();
        if (isOver) return;
        // Older versions of Ping don't know this channel and ignore it.
        _useChannel(
            await _peer!.createDataChannel('ping', rtc.RTCDataChannelInit()));
        final offer = await _peer!.createOffer({});
        final creating = calls.create(
          conversationId: conversationId!,
          calleeId: calleeId!,
          video: video,
          offer: {'sdp': offer.sdp, 'type': offer.type},
        );
        final id =
            await creating.timeout(const Duration(seconds: 15), onTimeout: () {
          // If it still gets through later, it must not ring.
          creating.then((late) => calls.finish(late, 'missed')).ignore();
          throw TimeoutException('No answer from the server');
        });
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
        _ringTimer?.cancel();
        _set(CallPhase.connecting);
        _giveUpSoon();
        await _prepare();
        if (isOver) return;
        final offer = _incoming!.offer!;
        await _peer!.setRemoteDescription(rtc.RTCSessionDescription(
            offer['sdp'] as String?, offer['type'] as String?));
        if (video && _videoSender == null) await _keepRoomForCamera();
        final answer = await _peer!.createAnswer({});
        await _peer!.setLocalDescription(answer);
        if (isOver) return;
        try {
          await calls
              .accept(_callId!, {'sdp': answer.sdp, 'type': answer.type});
        } on FirebaseException catch (e) {
          if (e.code != 'permission-denied') rethrow;
          // Answered on another device, which must not lose the call.
          error = 'This call was already answered or is over.';
          await _finish(null);
          return;
        }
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
              : CallMedia.isInUse(e)
                  ? 'Another app is using your microphone${video ? ' or camera' : ''}.'
                  : e is TimeoutException || text.contains('unavailable')
                      ? 'No connection. Please try again.'
                      : 'The call could not start. Please try again.';
      await _finish('ended');
    }
  }

  Future<void> _prepare() async {
    final servers = Relay.instance.servers();
    await localView.initialize();
    await remoteView.initialize();
    _viewsReady = true;
    final media =
        await CallMedia.open(video: video, camera: DataSaver.instance.camera);
    final stream = media.stream;
    if (isOver) {
      _stop(stream); // Hung up while the permission box was open.
      return;
    }
    _localStream = stream;
    cameraProblem = media.cameraProblem;
    if (cameraProblem != null) cameraOff = true;
    if (video && cameraProblem == null) localView.srcObject = stream;

    final peer = await rtc.createPeerConnection({'iceServers': await servers});
    if (isOver) {
      await peer.close();
      return;
    }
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
      if (isOver) return;
      final shown = remoteView.srcObject;
      if (event.streams.isNotEmpty) {
        remoteView.srcObject = event.streams.first;
      } else if (shown != null && event.track.kind == 'video') {
        // Room kept for a camera that can still be turned on later.
        shown.addTrack(event.track).then((_) {
          if (!isOver) remoteView.srcObject = shown;
        }).ignore();
      }
      _changed();
    };
    peer.onDataChannel = _useChannel;
    peer.onConnectionState = (state) {
      switch (state) {
        case rtc.RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          connectedAt ??= DateTime.now();
          _connectTimer?.cancel();
          reconnecting = false;
          _set(CallPhase.connected);
          _qualityTimer ??= Timer.periodic(
              const Duration(seconds: 3), (_) => _measure().ignore());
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
      final sender = await peer.addTrack(track, stream);
      track.kind == 'video' ? _videoSender = sender : _audioSender = sender;
    }
    // Without a camera, there must still be room for the other one's picture.
    if (video && _videoSender == null && _incoming == null) {
      final place = await peer.addTransceiver(
          kind: rtc.RTCRtpMediaType.RTCRtpMediaTypeVideo,
          init: rtc.RTCRtpTransceiverInit(
              direction: rtc.TransceiverDirection.SendRecv, streams: [stream]));
      _videoSender = place.sender;
    }
    if (video && !kIsWeb) await setSpeaker(true);
    _changed();
  }

  /// So that the camera can be turned on during the call after all.
  Future<void> _keepRoomForCamera() async {
    try {
      for (final place in await _peer!.getTransceivers()) {
        if (place.receiver.track?.kind != 'video') continue;
        await place.setDirection(rtc.TransceiverDirection.SendRecv);
        _videoSender = place.sender;
      }
    } catch (_) {
      // The call works without it.
    }
  }

  void _watch() {
    _callSub = calls.watch(_callId!).listen((call) async {
      if (isOver) return;
      if (call == null || call.isOver) {
        if (call?.status == 'declined') error = 'Call declined';
        await _finish(null);
        return;
      }
      if (_incoming != null &&
          phase == CallPhase.incoming &&
          call.status == 'accepted') {
        await _finish(null); // You answered on another device.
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

  // ------------------------------------------- messages inside the call

  void _useChannel(rtc.RTCDataChannel channel) {
    _channel = channel;
    channel.onMessage = (message) {
      if (!isOver && !message.isBinary) _received(message.text);
    };
    channel.onDataChannelState = (state) {
      if (state == rtc.RTCDataChannelState.RTCDataChannelOpen) _sendState();
    };
    if (channel.state == rtc.RTCDataChannelState.RTCDataChannelOpen) {
      _sendState();
    }
  }

  void _received(String text) {
    try {
      final data = jsonDecode(text) as Map<String, dynamic>;
      final emoji = data['react'];
      if (emoji != null) {
        if (callReactions.contains(emoji)) {
          if (!_disposed)
            _reactions.add(CallReaction(emoji as String, isMine: false));
        }
        return;
      }
      otherMuted = data['muted'] == true;
      otherCameraOff = data['cameraOff'] == true;
      otherSharing = data['sharing'] == true;
      _changed();
    } catch (_) {
      // Something this version doesn't understand.
    }
  }

  void _tell(Map<String, Object> data) {
    final channel = _channel;
    if (channel?.state != rtc.RTCDataChannelState.RTCDataChannelOpen) return;
    channel!.send(rtc.RTCDataChannelMessage(jsonEncode(data))).ignore();
  }

  void _sendState() => _tell({
        'muted': muted,
        'cameraOff': cameraOff && !sharingScreen,
        'sharing': sharingScreen,
      });

  void react(String emoji) {
    if (isOver) return;
    _tell({'react': emoji});
    _reactions.add(CallReaction(emoji, isMine: true));
  }

  // --------------------------------------------------- sound and picture

  Future<void> setVolume(double value) async {
    volume = value;
    _changed();
    try {
      await remoteView.setVolume(value);
    } catch (_) {}
  }

  /// Plays the call through this speaker or headset. False if this browser
  /// doesn't allow it.
  Future<bool> useOutput(String deviceId) async {
    try {
      return await remoteView.audioOutput(deviceId);
    } catch (_) {
      return false;
    }
  }

  /// Switches to another microphone without ending the call.
  Future<bool> useMicrophone(String deviceId) async {
    final stream = _localStream;
    final sender = _audioSender;
    if (stream == null || sender == null) return false;
    rtc.MediaStream? fresh;
    try {
      fresh = await rtc.navigator.mediaDevices.getUserMedia({
        'audio': {
          'deviceId': {'exact': deviceId}
        },
        'video': false,
      });
      final track = fresh.getAudioTracks().first;
      track.enabled = !muted;
      if (!isOver) await sender.replaceTrack(track);
      if (isOver) {
        _stop(fresh);
        return false;
      }
      for (final old in stream.getAudioTracks()) {
        await stream.removeTrack(old);
        await old.stop();
      }
      await stream.addTrack(track);
      return true;
    } catch (_) {
      if (fresh != null) _stop(fresh);
      return false;
    }
  }

  /// False if it was not allowed, or this browser can't do it.
  Future<bool> toggleScreen() async {
    if (sharingScreen) {
      await _stopScreen();
      return true;
    }
    final sender = _videoSender;
    if (sender == null) return false;
    rtc.MediaStream? screen;
    try {
      screen = await rtc.navigator.mediaDevices
          .getDisplayMedia({'video': true, 'audio': false});
      final track = screen.getVideoTracks().first;
      if (isOver) {
        _stop(screen);
        return false;
      }
      // The browser has its own "Stop sharing" button.
      track.onEnded = () => _stopScreen().ignore();
      _screen = screen; // So that hanging up now also stops it.
      await sender.replaceTrack(track);
      if (isOver || _screen == null) return false;
      sharingScreen = true;
      _sendState();
      _changed();
      return true;
    } catch (_) {
      _screen = null;
      if (screen != null) _stop(screen);
      return false;
    }
  }

  Future<void> _stopScreen() async {
    final screen = _screen;
    if (screen == null) return;
    _screen = null;
    sharingScreen = false;
    final camera = _localStream?.getVideoTracks() ?? const [];
    try {
      await _videoSender?.replaceTrack(camera.isEmpty ? null : camera.first);
    } catch (_) {}
    _stop(screen);
    if (isOver) return;
    _sendState();
    _changed();
  }

  /// The time a sound needs to go there and back says most about a call.
  Future<void> _measure() async {
    final reports = await _peer?.getStats() ?? const [];
    double? seconds;
    for (final report in reports) {
      final time = report.values['currentRoundTripTime'];
      if (report.type == 'candidate-pair' && time is num && time > 0) {
        seconds = time.toDouble();
      }
    }
    final now = seconds == null
        ? CallQuality.unknown
        : seconds < 0.2
            ? CallQuality.good
            : seconds < 0.45
                ? CallQuality.fair
                : CallQuality.poor;
    if (now == quality || isOver) return;
    quality = now;
    _changed();
  }

  void toggleMute() {
    muted = !muted;
    for (final track in _localStream?.getAudioTracks() ?? const []) {
      track.enabled = !muted;
    }
    _sendState();
    _changed();
  }

  void toggleCamera() {
    if (cameraProblem != null) {
      _retryCamera().ignore();
      return;
    }
    cameraOff = !cameraOff;
    for (final track in _localStream?.getVideoTracks() ?? const []) {
      track.enabled = !cameraOff;
    }
    _sendState();
    _changed();
  }

  /// It may be allowed or free by now.
  Future<void> _retryCamera() async {
    final sender = _videoSender;
    final stream = _localStream;
    if (_retrying || sender == null || stream == null) return;
    _retrying = true;
    rtc.MediaStream? fresh;
    try {
      fresh = await rtc.navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {'facingMode': 'user'},
      });
      if (isOver) {
        _stop(fresh);
        return;
      }
      final track = fresh.getVideoTracks().first;
      if (!sharingScreen) await sender.replaceTrack(track);
      await stream.addTrack(track);
      if (isOver) {
        _stop(fresh);
        return;
      }
      localView.srcObject = stream;
      cameraProblem = null;
      cameraOff = false;
      _sendState();
    } catch (e) {
      if (fresh != null) _stop(fresh);
      cameraProblem = CallMedia.cameraText(e);
    } finally {
      _retrying = false;
      _changed();
    }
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
    _qualityTimer?.cancel();
    _callSub?.cancel();
    _candidateSub?.cancel();

    final screen = _screen;
    _screen = null;
    if (screen != null) _stop(screen);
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
    _reactions.close();
    if (_viewsReady) {
      localView.dispose();
      remoteView.dispose();
    }
    super.dispose();
  }
}

class CallReaction {
  const CallReaction(this.emoji, {required this.isMine});

  final String emoji;
  final bool isMine;
}
