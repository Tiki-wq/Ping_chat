import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

/// The microphone and camera for a call.
class CallMedia {
  const CallMedia(this.stream, {this.cameraProblem});

  final rtc.MediaStream stream;

  /// Why there is no picture, or null if the camera works.
  final String? cameraProblem;

  /// Opens both. A camera that is blocked or in use must not end the call, so
  /// then only the microphone is used. Throws if that fails too.
  static Future<CallMedia> open(
      {required bool video,
      Map<String, dynamic> camera = const {'facingMode': 'user'}}) async {
    final devices = rtc.navigator.mediaDevices;
    if (!video) {
      return CallMedia(
          await devices.getUserMedia({'audio': true, 'video': false}));
    }
    try {
      return CallMedia(await devices.getUserMedia({
        'audio': true,
        'video': camera,
      }));
    } catch (problem) {
      try {
        return CallMedia(
            await devices.getUserMedia({'audio': true, 'video': false}),
            cameraProblem: cameraText(problem));
      } catch (_) {
        throw problem; // The first one says more.
      }
    }
  }

  static bool isBlocked(Object problem) {
    final text = '$problem';
    return text.contains('NotAllowed') || text.contains('ermission');
  }

  static bool isInUse(Object problem) {
    final text = '$problem';
    return text.contains('NotReadable') ||
        text.contains('TrackStart') ||
        text.contains('Could not start');
  }

  static String cameraText(Object problem) => isBlocked(problem)
      ? 'Your camera is blocked. Allow it in your settings'
      : isInUse(problem)
          ? 'Another app or tab is using your camera'
          : '$problem'.contains('NotFound')
              ? 'No camera found'
              : 'Your camera could not start';
}
