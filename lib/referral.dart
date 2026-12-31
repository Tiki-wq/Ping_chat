import 'package:shared_preferences/shared_preferences.dart';

/// Whose invite link brought somebody here. Kept on this device, because many
/// people look around first and make an account later.
class Referral {
  Referral._();

  static final Referral instance = Referral._();
  static const _key = 'invitedBy';
  static final _name = RegExp(r'^[a-z0-9_]{3,20}$');

  /// The username of the person, or null.
  String? by;

  Future<void> load(Uri? link) async {
    final name = link?.queryParameters['add']?.toLowerCase();
    try {
      final saved = await SharedPreferences.getInstance();
      if (name != null && _name.hasMatch(name)) {
        by = name;
        await saved.setString(_key, name);
      } else {
        by = saved.getString(_key);
      }
    } catch (_) {
      if (name != null && _name.hasMatch(name)) by = name;
    }
  }

  Future<void> clear() async {
    by = null;
    try {
      await (await SharedPreferences.getInstance()).remove(_key);
    } catch (_) {}
  }
}
