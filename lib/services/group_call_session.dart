import 'dart:async';

import '../data_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'call_media.dart';
import 'group_call_service.dart';
import 'relay.dart';

/// One other person in the call, and the connection to them.
class GroupPeer {
  GroupPeer(this.id, this.joinId);

  final String id;
  final String joinId;
  final view = rtc.RTCVideoRenderer();

  bool connected = false;
  bool muted = false;
  bool cameraOff = false;

  /// True once they appeared in the list of callers.
  bool _listed = false;
  bool _closed = false;
  rtc.RTCPeerConnection? _connection;
  Timer? _giveUp;
  Timer? _sendRoutes;

  /// Routes found but not sent, and routes received too early to use.
  final List<Map<String, dynamic>> _outbox = [];
  final List<rtc.RTCIceCandidate> _early = [];
  bool _canAddRoutes = false;

  /// Connection steps run one after another, never at the same time.
  Future<void> _steps = Future.value();
}

/// A group call. Everyone connects straight to everyone else, so there is no
/// server to pay for, but it also means only a few people can join.
class GroupCallSession extends ChangeNotifier {
  GroupCallSession({
    required this.room,
    required this.myId,
    required this.joinId,
    required this.video,
    required this.isStarting,
  });

  static const maxPeople = 6;

  final GroupCallRoom room;
  final String myId;
  final String joinId;
  final bool video;

  /// True for the person who starts the call.
  final bool isStarting;

  final localView = rtc.RTCVideoRenderer();
  final Map<String, GroupPeer> _peers = {};

  bool joined = false;
  bool isOver = false;
  String? error;
  bool muted = false;
  bool cameraOff = false;
  bool speakerOn = false;

  /// Why you are in a video call without a picture.
  String? cameraProblem;

  rtc.MediaStream? _stream;
  StreamSubscription<Object?>? _callersSub;
  StreamSubscription<Signal>? _signalsSub;
  Timer? _alive;
  bool _viewReady = false;
  bool _announced = false;
  bool _disposed = false;

  /// People whose connection failed, so they are not tried over and over.
  final Set<String> _lost = {};

  /// People in the call that this device could not connect to, by user id.
  final Set<String> unreachable = {};

  List<GroupPeer> get peers => _peers.values.toList();

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    try {
      await localView.initialize();
      _viewReady = true;
      // Small pictures, because everyone sends theirs to everyone.
      final media = await CallMedia.open(
          video: video, camera: DataSaver.instance.groupCamera);
      final stream = media.stream;
      if (isOver) {
        _stop(stream);
        return;
      }
      _stream = stream;
      cameraProblem = media.cameraProblem;
      if (cameraProblem != null) cameraOff = true;
      if (video && cameraProblem == null) localView.srcObject = stream;
      _changed();

      if (isStarting) {
        _announced = true;
        await room.open(video: video);
      } else {
        final now = await room.callers().first;
        if (now.where((c) => c.id != myId).length >= maxPeople) {
          error = 'This call is full. Up to $maxPeople people can join.';
          await _finish();
          return;
        }
      }
      if (isOver) return;
      _signalsSub = room.signals(joinId).listen(_onSignal, onError: _failed);
      _announced = true;
      await room.join(joinId);
      if (isOver) {
        await room.leave();
        return;
      }
      _callersSub = room.callers().listen(_onCallers, onError: _failed);
      _alive = Timer.periodic(const Duration(seconds: 45), (_) => _keepAlive());
      joined = true;
      if (video && !kIsWeb) await setSpeaker(true);
      _changed();
    } catch (e) {
      if (isOver) return;
      final text = e.toString();
      error = text.contains('permission-denied')
          ? 'Firebase refused the call. Publish the new Firestore rules.'
          : text.contains('NotAllowed') || text.contains('ermission')
              ? 'Allow the microphone${video ? ' and camera' : ''} to call.'
              : text.contains('NotFound')
                  ? 'No microphone${video ? ' or camera' : ''} found.'
                  : 'Could not join the call. Please try again.';
      await _finish();
    }
  }

  void _failed(Object _) {
    if (isOver) return;
    error = 'The connection was lost.';
    _finish();
  }

  /// One person keeps the call marked as alive for the others.
  void _keepAlive() {
    final here = [
      myId,
      ..._peers.values.where((p) => p.connected).map((p) => p.id)
    ]..sort();
    if (here.first == myId) room.keepAlive().ignore();
  }

  void _onCallers(List<Caller> callers) {
    if (isOver) return;
    final listed = {for (final c in callers) c.id: c}..remove(myId);
    unreachable.removeWhere((id) => !_lost.contains(listed[id]?.joinId));
    for (final peer in peers) {
      final now = listed[peer.id];
      if (now?.joinId == peer.joinId) continue;
      if (now != null || peer._listed) _remove(peer);
    }
    for (final caller in listed.values) {
      if (_lost.contains(caller.joinId)) continue;
      final isNew = !_peers.containsKey(caller.id);
      final peer = _peers[caller.id] ??= _add(caller.id, caller.joinId);
      peer._listed = true;
      peer.muted = caller.muted;
      peer.cameraOff = caller.cameraOff;
      // Both sides see each other, so the ids decide who calls first.
      if (isNew && joinId.compareTo(caller.joinId) < 0) _offer(peer);
    }
    _changed();
  }

  GroupPeer _add(String id, String peerJoin) {
    final peer = GroupPeer(id, peerJoin);
    peer._giveUp = Timer(const Duration(seconds: 30), () {
      if (!peer.connected) _lose(peer);
    });
    _step(peer, () => _connect(peer));
    return peer;
  }

  void _step(GroupPeer peer, Future<void> Function() work) {
    peer._steps = peer._steps.then((_) async {
      if (isOver || peer._closed) return;
      try {
        await work();
      } catch (_) {
        _lose(peer);
      }
    });
  }

  Future<void> _connect(GroupPeer peer) async {
    await peer.view.initialize();
    final connection = await rtc
        .createPeerConnection({'iceServers': await Relay.instance.servers()});
    if (peer._closed) {
      await connection.close();
      return;
    }
    peer._connection = connection;
    connection.onIceCandidate = (route) {
      if (route.candidate == null || peer._closed) return;
      peer._outbox.add({
        'candidate': route.candidate,
        'sdpMid': route.sdpMid,
        'sdpMLineIndex': route.sdpMLineIndex,
      });
      // Several routes arrive at once, so they are sent together.
      peer._sendRoutes ??= Timer(const Duration(milliseconds: 250), () {
        peer._sendRoutes = null;
        if (peer._closed) return;
        _send(peer, 'routes', {
          'routes': [...peer._outbox]
        }).ignore();
        peer._outbox.clear();
      });
    };
    connection.onTrack = (event) {
      if (peer._closed || event.streams.isEmpty) return;
      peer.view.srcObject = event.streams.first;
      _changed();
    };
    connection.onConnectionState = (state) {
      switch (state) {
        case rtc.RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          peer.connected = true;
          _applySound(peer).ignore();
          unreachable.remove(peer.id);
          peer._giveUp?.cancel();
          _changed();
        case rtc.RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          peer.connected = false;
          _changed();
        case rtc.RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _lose(peer);
        default:
          break;
      }
    };
    final stream = _stream;
    if (stream == null) return;
    for (final track in stream.getTracks()) {
      await connection.addTrack(track, stream);
    }
  }

  Future<void> _send(GroupPeer peer, String kind, Map<String, dynamic> data) =>
      room.send(peer.id, peer.joinId,
          Signal(from: myId, fromJoin: joinId, kind: kind, data: data));

  void _offer(GroupPeer peer) => _step(peer, () async {
        // Without a camera, there must still be room for the other picture.
        if (video && cameraProblem != null) {
          await peer._connection!.addTransceiver(
              kind: rtc.RTCRtpMediaType.RTCRtpMediaTypeVideo,
              init: rtc.RTCRtpTransceiverInit(
                  direction: rtc.TransceiverDirection.RecvOnly));
        }
        final offer = await peer._connection!.createOffer({});
        await peer._connection!.setLocalDescription(offer);
        await _send(peer, 'offer', {'sdp': offer.sdp, 'type': offer.type});
      });

  void _onSignal(Signal signal) {
    if (isOver || _lost.contains(signal.fromJoin)) return;
    var peer = _peers[signal.from];
    if (peer != null && peer.joinId != signal.fromJoin) {
      _remove(peer);
      peer = null;
    }
    final from =
        peer ?? (_peers[signal.from] = _add(signal.from, signal.fromJoin));
    _step(from, () async {
      final connection = from._connection!;
      switch (signal.kind) {
        case 'offer':
          await connection.setRemoteDescription(_description(signal.data));
          final answer = await connection.createAnswer({});
          await connection.setLocalDescription(answer);
          await _send(from, 'answer', {'sdp': answer.sdp, 'type': answer.type});
          await _useEarlyRoutes(from);
        case 'answer':
          await connection.setRemoteDescription(_description(signal.data));
          await _useEarlyRoutes(from);
        case 'routes':
          for (final r in signal.data['routes'] as List) {
            from._early.add(rtc.RTCIceCandidate(
                (r as Map)['candidate'] as String?,
                r['sdpMid'] as String?,
                (r['sdpMLineIndex'] as num?)?.toInt()));
          }
          if (from._canAddRoutes) await _useEarlyRoutes(from);
      }
    });
    _changed();
  }

  rtc.RTCSessionDescription _description(Map<String, dynamic> data) =>
      rtc.RTCSessionDescription(
          data['sdp'] as String?, data['type'] as String?);

  Future<void> _useEarlyRoutes(GroupPeer peer) async {
    peer._canAddRoutes = true;
    final routes = [...peer._early];
    peer._early.clear();
    for (final route in routes) {
      try {
        await peer._connection?.addCandidate(route);
      } catch (_) {
        // One bad route is fine: there are several.
      }
    }
  }

  void _lose(GroupPeer peer) {
    _lost.add(peer.joinId);
    unreachable.add(peer.id);
    _remove(peer);
    _changed();
  }

  void _remove(GroupPeer peer) {
    if (identical(_peers[peer.id], peer)) _peers.remove(peer.id);
    _close(peer);
  }

  Future<void> _close(GroupPeer peer) async {
    if (peer._closed) return;
    peer._closed = true;
    peer._giveUp?.cancel();
    peer._sendRoutes?.cancel();
    // Wait for the step in progress, so nothing is used after it is closed.
    await peer._steps;
    try {
      await peer._connection?.close();
      peer.view.srcObject = null;
      await peer.view.dispose();
    } catch (_) {}
  }

  void _share() {
    if (joined && !isOver) {
      room.join(joinId, muted: muted, cameraOff: cameraOff).ignore();
    }
    _changed();
  }

  void toggleMute() {
    muted = !muted;
    for (final track in _stream?.getAudioTracks() ?? const []) {
      track.enabled = !muted;
    }
    _share();
  }

  void toggleCamera() {
    if (cameraProblem != null) return;
    cameraOff = !cameraOff;
    for (final track in _stream?.getVideoTracks() ?? const []) {
      track.enabled = !cameraOff;
    }
    _share();
  }

  Future<void> flipCamera() async {
    final tracks = _stream?.getVideoTracks() ?? const [];
    if (tracks.isEmpty) return;
    try {
      await rtc.Helper.switchCamera(tracks.first);
    } catch (_) {}
  }

  double volume = 1;
  String? _output;

  /// For people who join after you chose a speaker.
  Future<void> _applySound(GroupPeer peer) async {
    final output = _output;
    try {
      if (output != null) await peer.view.audioOutput(output);
      if (volume != 1) await peer.view.setVolume(volume);
    } catch (_) {}
  }

  Future<void> setVolume(double value) async {
    volume = value;
    _changed();
    for (final peer in peers) {
      try {
        await peer.view.setVolume(value);
      } catch (_) {}
    }
  }

  /// Plays everyone through this speaker or headset. False if this browser
  /// doesn't allow it.
  Future<bool> useOutput(String deviceId) async {
    _output = deviceId;
    var worked = true;
    for (final peer in peers) {
      try {
        worked = await peer.view.audioOutput(deviceId) && worked;
      } catch (_) {
        worked = false;
      }
    }
    return worked;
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

  void hangUp() => _finish();

  Future<void> _finish() async {
    if (isOver) return;
    isOver = true;
    _alive?.cancel();
    _callersSub?.cancel();
    _signalsSub?.cancel();
    for (final peer in peers) {
      _remove(peer);
    }
    final stream = _stream;
    _stream = null;
    if (_viewReady) localView.srcObject = null;
    if (stream != null) _stop(stream);
    _changed();
    if (_announced) {
      try {
        await room.leave();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _finish();
    _disposed = true;
    if (_viewReady) localView.dispose();
    super.dispose();
  }
}
