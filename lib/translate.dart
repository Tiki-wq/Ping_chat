import 'translate_native.dart'
    if (dart.library.js_interop) 'translate_web.dart';

/// Turns a message into English, without sending it anywhere: with the
/// browser's own translator where there is one, or else Ping's small Pidgin
/// word list. Null if neither can.
Future<(String text, bool isRough)?> toEnglish(String text) async {
  try {
    final found =
        await translateHere(text, 'en').timeout(const Duration(seconds: 60));
    if (found != null) return (found, false);
  } catch (_) {}
  final rough = pidginToEnglish(text);
  return rough == null ? null : (rough, true);
}

/// Longer phrases come first, because they are tried in this order.
const _pidgin = {
  'how you dey': 'how are you',
  'how una dey': 'how are you all',
  'how far': 'how are things',
  'wetin dey happen': 'what is happening',
  'wetin dey sup': 'what’s up',
  'wetin dey': 'what is going on',
  'wetin be': 'what is',
  'i no sabi': 'I don’t know',
  'i no know': 'I don’t know',
  'no wahala': 'no problem',
  'no vex': 'don’t be angry',
  'no be so': 'isn’t it so',
  'no be': 'is not',
  'no dey': 'is not / does not',
  'e don do': 'that is enough',
  'e choke': 'it is amazing',
  'na so': 'that is so',
  'na lie': 'that is a lie',
  'i dey come': 'I will be back',
  'i dey': 'I am',
  'you dey': 'you are',
  'we dey': 'we are',
  'dem dey': 'they are',
  'una dey': 'you all are',
  'e dey': 'it is',
  'i wan': 'I want to',
  'you wan': 'you want to',
  'make we': 'let us',
  'make i': 'let me',
  'comot': 'leave',
  'chop': 'eat',
  'abeg': 'please',
  'wetin': 'what',
  'una': 'you all',
  'dem': 'they',
  'sabi': 'know',
  'pikin': 'child',
  'oga': 'boss',
  'wahala': 'trouble',
  'vex': 'be angry',
  'waka': 'walk',
  'yarn': 'talk',
  'gist': 'news',
  'sapa': 'being broke',
  'japa': 'move abroad',
  'shey': 'right?',
  'sef': 'even',
  'wey': 'who / that',
  'don': 'has',
  'dey': 'is',
  'fit': 'can',
  'na': 'it is',
  'omo': 'wow',
  'pesin': 'person',
  'moni': 'money',
  'kpai': 'die',
  'tire': 'tired',
};

/// Rough, word by word. Null if there is no Pidgin in it.
String? pidginToEnglish(String text) {
  var changed = false;
  final pattern = RegExp(
      '(?<![\\w’\'])(${_pidgin.keys.map(RegExp.escape).join('|')})(?![\\w’\'])',
      caseSensitive: false);
  final result = text.replaceAllMapped(pattern, (m) {
    changed = true;
    final word = _pidgin[m[0]!.toLowerCase()]!;
    final first = m[0]![0];
    final isStart = first == first.toUpperCase();
    return isStart ? word[0].toUpperCase() + word.substring(1) : word;
  });
  return changed ? result : null;
}
