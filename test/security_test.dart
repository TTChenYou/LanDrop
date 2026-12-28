import 'dart:convert';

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

  test('identity proof depends on every input', () {
    String proof({
      String hash = 'hash',
      PeerProofRole role = PeerProofRole.client,
      String nonce = 'nonce',
      String address = '192.168.1.5',
    }) =>
        peerProof(tokenHash: hash, role: role, nonce: nonce, address: address);
    final variants = {
      proof(),
      proof(hash: 'other'),
      proof(role: PeerProofRole.server),
      proof(nonce: 'other'),
      proof(address: '192.168.1.6'),
    };
    expect(variants, hasLength(5));
    expect(proof(), proof());
  });

  group('received file names', () {
    test('respects byte limits without cutting a character in half', () {
      final name = sanitizeFileName('${'文件😀' * 60}.jpeg', maximumBytes: 220);
      expect(utf8.encode(name).length, lessThanOrEqualTo(220));
      expect(name, endsWith('.jpeg'));
      expect(utf8.decode(utf8.encode(name)), name);
    });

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
