import 'package:flutter_test/flutter_test.dart';
import 'package:kora/core/utils/validators.dart';

void main() {
  group('AppValidators.email', () {
    test('accepts standard email addresses', () {
      expect(AppValidators.email('kaushik@example.com'), isNull);
    });

    test('rejects empty and malformed addresses', () {
      expect(AppValidators.email(''), isNotNull);
      expect(AppValidators.email('invalid-email'), isNotNull);
    });
  });

  group('AppValidators.password', () {
    test('accepts passwords with >= 8 chars, letter, and digit', () {
      expect(AppValidators.password('KoraPass1'), isNull);
    });

    test('rejects short or weak passwords', () {
      expect(AppValidators.password('short1'), isNotNull);
      expect(AppValidators.password('onlyletters'), isNotNull);
      expect(AppValidators.password('12345678'), isNotNull);
    });
  });

  group('AppValidators.username', () {
    test('normalizes leading @ and accepts valid handles', () {
      expect(AppValidators.normalizeHandle(' @kaushik '), 'kaushik');
      expect(AppValidators.username('kaushik'), isNull);
      expect(AppValidators.username('@kaushik_k.01'), isNull);
    });

    test('rejects invalid length, symbols, and consecutive separators', () {
      expect(AppValidators.username('ab'), isNotNull);
      expect(AppValidators.username('.kaushik'), isNotNull);
      expect(AppValidators.username('kaushik_'), isNotNull);
      expect(AppValidators.username('kau..shik'), isNotNull);
      expect(AppValidators.username('kau__shik'), isNotNull);
      expect(AppValidators.username('kau shik'), isNotNull);
    });
  });
}
