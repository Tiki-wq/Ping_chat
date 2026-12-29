import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'relay.dart';

/// Whether this device can reach the relay, which makes calls work between
/// networks that block each other.
Future<bool> canReachRelay({List<Map<String, dynamic>>? servers}) async {
  final found = Completer<bool>();
  final connection = await rtc.createPeerConnection({
    'iceServers': servers ?? await Relay.instance.servers(),
    'iceTransportPolicy': 'relay', // Only routes through the relay count.
  });
  final timer = Timer(const Duration(seconds: 15), () {
    if (!found.isCompleted) found.complete(false);
  });
  try {
    connection.onIceCandidate = (route) {
      final isRelay = route.candidate?.contains(' relay ') ?? false;
      if (isRelay && !found.isCompleted) found.complete(true);
    };
    await connection.createDataChannel('check', rtc.RTCDataChannelInit());
    await connection.setLocalDescription(await connection.createOffer({}));
    return await found.future;
  } finally {
    timer.cancel();
    await connection.close();
  }
}
