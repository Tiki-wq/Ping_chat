/// How hard a password is to guess.
enum PasswordStrength {
  weak('Weak. Try a few words, or add numbers.'),
  okay('Okay. Longer is better.'),
  strong('Strong');

  const PasswordStrength(this.label);

  final String label;
}

const _common = {
  'password', 'passw0rd', 'qwertyui', 'qwertyuiop', 'iloveyou', 'sunshine', //
  'princess', 'football', 'baseball', 'superman', 'trustno1', 'letmein',
  'welcome', 'abcdefgh', 'asdfghjk', 'asdfghjkl', 'zxcvbnm', 'nigeria', 'jesus',
};

/// True for passwords that are among the first anybody would try.
bool isTooCommon(String password) {
  final plain = password.toLowerCase();
  // "Password123!" is as easy as "password".
  final word = plain.replaceAll(RegExp(r'^[^a-z]+|[^a-z]+$'), '');
  final rest = plain.length - word.length;
  if (rest <= 5 && (_common.contains(word) || _common.contains(plain))) {
    return true;
  }
  return plain.isNotEmpty &&
      (plain.split('').toSet().length <= 2 || _isRun(plain));
}

/// 12345678 or 87654321, with or without the 0 at the end.
bool _isRun(String text) =>
    text.length >= 6 &&
    ('01234567890123456789'.contains(text) ||
        '98765432109876543210'.contains(text));

PasswordStrength strengthOf(String password,
    {Iterable<String> own = const []}) {
  final plain = password.toLowerCase();
  if (password.length < 8 || isTooCommon(password)) {
    return PasswordStrength.weak;
  }
  // Your own name is easy to guess, so it does not count.
  var length = password.length;
  for (final word in own) {
    final part = word.trim().toLowerCase();
    if (part.length >= 3 && plain.contains(part)) length -= part.length;
  }
  final kinds = [
    RegExp('[a-z]'),
    RegExp('[A-Z]'),
    RegExp('[0-9]'),
    RegExp('[^a-zA-Z0-9]'),
  ].where((kind) => kind.hasMatch(password)).length;
  final score = length + (kinds - 1) * 2;
  if (score >= 16) return PasswordStrength.strong;
  return score >= 10 ? PasswordStrength.okay : PasswordStrength.weak;
}
