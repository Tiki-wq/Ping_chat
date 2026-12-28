/// Why the microphone could not be used, in words for the user.
class MicException implements Exception {
  const MicException(this.message);

  final String message;

  @override
  String toString() => message;
}
