import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// The chats you hid, and the PIN that opens them. Saved in your account
/// where only you can read it.
class HiddenChats {
  const HiddenChats(
      {this.ids = const {},
      this.locked = const {},
      this.salt = '',
      this.pinHash = '',
      this.isLoaded = true});

  /// Until this has loaded, no chats are shown at all, so a hidden one can't
  /// flash up.
  static const loading = HiddenChats(isLoaded: false);

  final Set<String> ids;

  /// Still in the list, but closed until the PIN is typed.
  final Set<String> locked;
  final String salt;
  final String pinHash;
  final bool isLoaded;

  /// True if your one-to-one chat with this person is hidden.
  bool hidesChatWith(String userId, String myId) =>
      ids.contains(([userId, myId]..sort()).join('_'));

  bool get hasPin => pinHash.isNotEmpty;

  bool matches(String pin) => hasPin && hashPin(pin, salt) == pinHash;

  static String newSalt() {
    final random = Random.secure();
    return base64Encode([for (var i = 0; i < 16; i++) random.nextInt(256)]);
  }

  static String hashPin(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();
}
