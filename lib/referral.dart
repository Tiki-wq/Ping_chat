import 'package:shared_preferences/shared_preferences.dart';

/// Whose profile a link opens, or null: /@amina is a profile, and an
/// invitation ends in ?add=amina.
String? usernameInLink(Uri link) {
  final last = link.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
  final name = last != null && last.startsWith('@')
      ? last.substring(1)
      : link.queryParameters['add'];
  return name == null || name.isEmpty ? null : name.toLowerCase();
}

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
    final name = link == null ? null : usernameInLink(link);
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
