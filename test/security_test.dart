import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/utils/security.dart';

void main() {
  group('pairing security', () {
    test('tokens are random and have enough entropy', () {
      final first = randomToken();
      final second = randomToken();

      expect(first, isNot(second));
      expect(first.length, greaterThanOrEqualTo(42));
      expect(tokenHash(first), hasLength(64));
    });

    test('constant-time comparison returns correct result', () {
      expect(constantTimeEquals('1234', '1234'), isTrue);
      expect(constantTimeEquals('1234', '1235'), isFalse);
      expect(constantTimeEquals('1234', '12345'), isFalse);
    });

    test('pair code always has four digits', () {
      for (var i = 0; i < 100; i++) {
        expect(randomPairCode(), matches(RegExp(r'^\d{4}$')));
      }
    });
  });

  group('received file names', () {
    test('removes traversal and Windows special characters', () {
      expect(sanitizeFileName('../../secret?.jpg'), 'secret_.jpg');
      expect(sanitizeFileName(r'C:\temp\photo.png'), 'photo.png');
      expect(sanitizeFileName('...'), 'received-file');
      expect(sanitizeFileName('CON'), '_CON');
    });

    test('limits very long names while keeping extension', () {
      final result = sanitizeFileName('${List.filled(300, 'a').join()}.png');
      expect(result.length, lessThanOrEqualTo(180));
      expect(result, endsWith('.png'));

      final longExtension = sanitizeFileName(
        'a.${List.filled(300, 'x').join()}',
      );
      expect(longExtension.length, lessThanOrEqualTo(180));
    });
  });
}
