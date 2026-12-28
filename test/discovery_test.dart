import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/models/device_endpoint.dart';
import 'package:lan_drop/src/services/address_book.dart';
import 'package:lan_drop/src/services/discovery_service.dart';
import 'package:lan_drop/src/services/local_network.dart';
import 'package:lan_drop/src/services/presence.dart';
import 'package:lan_drop/src/services/server/pairing_guard.dart';
import 'package:lan_drop/src/utils/user_error.dart';

void main() {
  var now = DateTime.utc(2026);
  DateTime clock() => now;
  void advance(int seconds) => now = now.add(Duration(seconds: seconds));

  setUp(() => now = DateTime.utc(2026));

  group('address book', () {
    test('backs off from dead addresses and forgets overheard ones', () {
      final book = AddressBook(clock: clock)
        ..remember('10.0.0.1', 1, pinned: true)
        ..remember('10.0.0.2', 1);
      for (var round = 0; round < 5; round++) {
        advance(60);
        expect(book.due(), contains('10.0.0.1:1'));
        for (final address in book.due()) {
          book.failed(address);
        }
        expect(book.due(), isEmpty);
      }
      expect(book.addresses, ['10.0.0.1:1']);
      book.retryAllNow();
      expect(book.due(), ['10.0.0.1:1']);
    });

    test('probes a device again as soon as it is heard', () {
      final book = AddressBook(clock: clock)..remember('10.0.0.1', 1);
      book.failed('10.0.0.1:1');
      expect(book.due(), isEmpty);
      book.remember('10.0.0.1', 1, justHeard: true);
      expect(book.due(), ['10.0.0.1:1']);
    });

    test('stays bounded but never drops paired devices', () {
      final book = AddressBook(clock: clock)
        ..remember('paired', 1, pinned: true);
      for (var index = 0; index < 500; index++) {
        book.remember('10.0.${index ~/ 250}.${index % 250}', 1);
      }
      expect(book.addresses.length, lessThanOrEqualTo(64));
      expect(book.addresses, contains('paired:1'));
    });
  });

  group('presence', () {
    test('a device goes offline after the window', () {
      final presence = Presence(clock: clock)
        ..seen(_device('10.0.0.1'), reachable: true);
      expect(presence.online(), hasLength(1));
      advance(13);
      expect(presence.online(), isEmpty);
    });

    test('keeps a working address instead of flipping between two', () {
      final presence = Presence(clock: clock);
      for (var round = 0; round < 5; round++) {
        presence.seen(_device('10.0.0.1'), reachable: true);
        expect(presence.online().single.host, '10.0.0.1');
        advance(1);
        presence.seen(_device('10.0.0.2'), reachable: true);
        expect(presence.online().single.host, '10.0.0.1');
        advance(2);
      }
      advance(11);
      presence.seen(_device('10.0.0.2'), reachable: true);
      expect(presence.online().single.host, '10.0.0.2');
    });

    test('a broadcast cannot replace an address that answers', () {
      final presence = Presence(clock: clock)
        ..seen(_device('10.0.0.1'), reachable: true);
      advance(1);
      presence.seen(_device('10.0.0.66'), reachable: false);
      expect(presence.online().single.host, '10.0.0.1');
    });
  });

  group('pairing guard', () {
    test('limits attempts per source and minute', () {
      final guard = PairingGuard(clock: clock);
      for (var attempt = 0; attempt < 6; attempt++) {
        expect(guard.allow('a'), isTrue);
      }
      expect(guard.allow('a'), isFalse);
      expect(guard.allow('b'), isTrue);
      advance(61);
      expect(guard.allow('a'), isTrue);
    });

    test('locks for everyone and unlocks by itself', () {
      final guard = PairingGuard(failureLimit: 2, clock: clock);
      expect(guard.recordFailure(), isFalse);
      expect(guard.recordFailure(), isTrue);
      expect(guard.isLocked, isTrue);
      advance(601);
      expect(guard.isLocked, isFalse);
    });
  });

  group('local addresses', () {
    test('virtual adapters come after the real network', () {
      final ranked = rankLocalAddresses(const [
        LocalAddress(
          address: '192.168.56.1',
          interfaceName: 'VirtualBox Host-Only Network',
        ),
        LocalAddress(address: '172.20.0.1', interfaceName: 'vEthernet (WSL)'),
        LocalAddress(address: '169.254.3.4', interfaceName: '以太网 2'),
        LocalAddress(address: '10.1.2.3', interfaceName: 'WLAN'),
      ]);
      expect(ranked.map((item) => item.address), [
        '10.1.2.3',
        '192.168.56.1',
        '172.20.0.1',
      ]);
    });

    test('broadcasts reach every subnet', () {
      expect(
        broadcastTargets(const [
          LocalAddress(address: '192.168.1.51', interfaceName: 'WLAN'),
          LocalAddress(address: '10.1.2.3', interfaceName: 'VPN'),
        ]),
        {'255.255.255.255', '192.168.1.255', '10.1.2.255'},
      );
    });
  });

  test('manual addresses are accepted in the forms people paste', () {
    String normalize(String value) => DiscoveryService.normalizeAddress(value);
    expect(normalize(' 192.168.1.5 '), '192.168.1.5:40442');
    expect(normalize('192.168.1.5:40444'), '192.168.1.5:40444');
    expect(normalize('http://192.168.1.5:40442/#pair=x'), '192.168.1.5:40442');
    expect(() => normalize('  '), throwsA(isA<UserError>()));
    expect(() => normalize('http://'), throwsA(isA<UserError>()));
  });
}

DeviceEndpoint _device(String host) => DeviceEndpoint(
  id: 'phone',
  name: 'Phone',
  platform: 'android',
  host: host,
  port: 40442,
);
