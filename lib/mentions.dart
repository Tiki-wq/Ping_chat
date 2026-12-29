/// Calling people by name in a group, such as "@Amina" or "@everyone".
library;

const everyone = 'everyone';

/// What stands after the @ for somebody.
String mentionName(String fullName) =>
    fullName.trim().split(RegExp(r'\s+')).first;

final _letter = RegExp(r'[\p{L}\p{N}_]', unicode: true);

/// Where people are mentioned in a text. [names] are first names.
List<(int start, int end)> mentionsIn(String text, Iterable<String> names) {
  if (!text.contains('@')) return const [];
  final low = text.toLowerCase();
  // The longest first, so "@Ann" doesn't hide "@Anna".
  final all = {everyone, ...names.map((n) => n.toLowerCase())}
      .where((n) => n.isNotEmpty)
      .toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final found = <(int, int)>[];
  // Some letters change length when they are made small.
  if (low.length != text.length) return const [];
  for (var i = low.indexOf('@'); i >= 0; i = low.indexOf('@', i + 1)) {
    // Not in the middle of an email address.
    if (i > 0 && _letter.hasMatch(low[i - 1])) continue;
    for (final name in all) {
      final end = i + 1 + name.length;
      if (!low.startsWith(name, i + 1)) continue;
      if (end < low.length && _letter.hasMatch(low[end])) continue;
      found.add((i, end));
      break;
    }
  }
  return found;
}

bool isMentioned(String text, String fullName) =>
    mentionsIn(text, [mentionName(fullName)]).isNotEmpty;

/// The name being typed after an @ in front of the cursor, or null.
String? typingMention(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  final match =
      RegExp(r'(^|\s)@([^\s@]{0,20})$').firstMatch(text.substring(0, cursor));
  return match?.group(2);
}
