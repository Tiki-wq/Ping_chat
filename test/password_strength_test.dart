import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/password_strength.dart';

void main() {
  test('tells weak passwords from strong ones', () {
    for (final p in ['', 'short1!', 'password', 'Password123!', '12345678']) {
      expect(strengthOf(p), PasswordStrength.weak);
    }
    expect(strengthOf('aaaaaaaaaaaa'), PasswordStrength.weak);
    expect(strengthOf('mangoes7'), PasswordStrength.okay);
    expect(strengthOf('rice yam kettle moon'), PasswordStrength.strong);
    expect(strengthOf('Blue7!kettle'), PasswordStrength.strong);
    expect(strengthOf('oluwapelumi1', own: ['Oluwapelumi']),
        PasswordStrength.weak);
  });

  test('refuses only what everybody tries first', () {
    expect(isTooCommon('Password123'), true);
    expect(isTooCommon('87654321'), true);
    expect(isTooCommon('11111111'), true);
    expect(isTooCommon('mangoes7'), false);
    expect(isTooCommon('football in the rain'), false);
  });
}
