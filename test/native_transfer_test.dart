import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/models/pair_record.dart';
import 'package:lan_drop/src/services/local_network.dart';
import 'package:lan_drop/src/services/server/pairing_guard.dart';
import 'package:lan_drop/src/services/transfer_client.dart';
import 'package:lan_drop/src/utils/cancel_token.dart';
import 'package:lan_drop/src/utils/security.dart';

import 'support/peer.dart';

const _mb = 1024 * 1024;

void main() {
  useRealNetwork();

  test('pairs, verifies and transfers text and files', () async {
    final phone = await TestPeer.start('phone');
    final computer = await TestPeer.start('computer');
    final pair = await phone.pairWith(computer);
    expect(pair.supportsVerify, isTrue);
    expect(computer.pairs.get('phone')!.peerCanSend, isTrue);
    expect(
      await phone.client.verifyPeer(
        peer: computer.endpoint,
        pair: pair,
        local: phone.identity,
        bytes: 1000,
      ),
      isTrue,
    );

    await phone.client.sendText(
      peer: computer.endpoint,
      pair: pair,
      local: phone.identity,
      text: '你好',
    );
    final file = await phone.createFile('照片 1.txt', text: 'content');
    final progress = <int>[];
    await phone.client.sendFile(
      peer: computer.endpoint,
      pair: pair,
      local: phone.identity,
      file: file,
      batchId: 'batch',
      onProgress: (sent, _) => progress.add(sent),
    );

    expect(computer.received.first.text, '你好');
    expect(computer.received.last.fileName, '照片 1.txt');
    expect(computer.received.last.batchId, 'batch');
    expect(
      await File(computer.received.last.filePath!).readAsString(),
      'content',
    );
    expect(progress.last, 7);
    expect(computer.tracker.tasks, isEmpty);
    expect(computer.inboxNames, ['照片 1.txt']);
  });

  test('a larger file arrives byte for byte', () async {
    final phone = await TestPeer.start('phone');
    final computer = await TestPeer.start('computer');
    final pair = await phone.pairWith(computer);
    final bytes = Uint8List.fromList(
      List.generate(
        3 * _mb + 12345,
        (index) => (index * 31 + index ~/ 251) & 255,
      ),
    );
    final file = await phone.createFile('video.bin', size: 0);
    await file.writeAsBytes(bytes);
    await phone.client.sendFile(
      peer: computer.endpoint,
      pair: pair,
      local: phone.identity,
      file: file,
      batchId: 'batch',
    );
    final stored = await File(computer.received.single.filePath!).readAsBytes();
    expect(stored.length, bytes.length);
    expect(listEquals(stored, bytes), isTrue);
  });

  test('an empty file arrives as an empty file', () async {
    final phone = await TestPeer.start('phone');
    final computer = await TestPeer.start('computer');
    final pair = await phone.pairWith(computer);
    await phone.client.sendFile(
      peer: computer.endpoint,
      pair: pair,
      local: phone.identity,
      file: await phone.createFile('empty.bin', size: 0),
      batchId: 'batch',
    );
    expect(await File(computer.received.single.filePath!).length(), 0);
  });

  group('sending', () {
    test('reads the file only as fast as the receiver accepts it', () async {
      final phone = await TestPeer.start('phone');
      final release = Completer<void>();
      var received = 0;
      final slow = await startFakePeer((request) async {
        await for (final chunk in request) {
          received += chunk.length;
          if (!release.isCompleted) await release.future;
        }
        await reply(request, {'ok': true});
      });
      const total = 96 * _mb;
      var sent = 0;
      final done = phone.client.sendFile(
        peer: phone.endpointAt(slow.port),
        pair: _pairWithToken(),
        local: phone.identity,
        file: await phone.createFile('big.bin', size: total),
        batchId: 'batch',
        onProgress: (value, _) => sent = value,
      );
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(sent, greaterThan(0));
      expect(sent, lessThan(total ~/ 2), reason: 'file was read into memory');
      release.complete();
      await done;
      expect(received, total);
      expect(sent, total);
    });

    test('can be cancelled while the receiver is not reading', () async {
      final phone = await TestPeer.start('phone');
      final dead = await startFakePeer((_) => Completer<void>().future);
      final token = CancelToken();
      final result = phone.client.sendFile(
        peer: phone.endpointAt(dead.port),
        pair: _pairWithToken(),
        local: phone.identity,
        file: await phone.createFile('big.bin', size: 64 * _mb),
        batchId: 'batch',
        cancelToken: token,
      );
      Timer(const Duration(milliseconds: 300), token.cancel);
      await expectLater(result, throwsA(isA<TransferCancelled>()));
    });

    test('gives up when a device stops responding', () async {
      final phone = await TestPeer.start(
        'phone',
        stallTimeout: const Duration(milliseconds: 500),
      );
      final dead = await startFakePeer((_) => Completer<void>().future);
      await expectLater(
        phone.client.sendFile(
          peer: phone.endpointAt(dead.port),
          pair: _pairWithToken(),
          local: phone.identity,
          file: await phone.createFile('big.bin', size: 64 * _mb),
          batchId: 'batch',
        ),
        throwsA(isA<TransferStalled>()),
      );
    });
  });

  group('receiving', () {
    test('a dropped connection leaves nothing in the inbox', () async {
      final computer = await TestPeer.start('computer');
      final phone = await TestPeer.start('phone');
      final pair = await phone.pairWith(computer);
      final socket = await Socket.connect('127.0.0.1', computer.server.port);
      socket.write(
        'POST /v1/file HTTP/1.1\r\nHost: x\r\nContent-Length: 1000\r\n'
        'Authorization: Bearer ${pair.outgoingToken}\r\nX-Device-Id: phone\r\n'
        'X-File-Name-B64: ${base64UrlEncode(utf8.encode('cut.bin'))}\r\n\r\n'
        'only a few bytes',
      );
      await socket.flush();
      await waitUntil(() => computer.tracker.tasks.isNotEmpty);
      expect(computer.inboxNames.single, endsWith('.part'));
      socket.destroy();
      await waitUntil(() => computer.inboxNames.isEmpty);
      expect(computer.received, isEmpty);
      expect(computer.tracker.tasks, isEmpty);
    });

    test('a silent sender times out and leaves nothing behind', () async {
      final computer = await TestPeer.start(
        'computer',
        stallTimeout: const Duration(milliseconds: 400),
      );
      final phone = await TestPeer.start('phone');
      final pair = await phone.pairWith(computer);
      final socket = await Socket.connect('127.0.0.1', computer.server.port);
      addTearDown(socket.destroy);
      socket.write(
        'POST /v1/file HTTP/1.1\r\nHost: x\r\nContent-Length: 1000\r\n'
        'Authorization: Bearer ${pair.outgoingToken}\r\nX-Device-Id: phone\r\n'
        'X-File-Name-B64: ${base64UrlEncode(utf8.encode('cut.bin'))}\r\n\r\n'
        'x',
      );
      await waitUntil(() => computer.tracker.tasks.isNotEmpty);
      await waitUntil(() => computer.tracker.tasks.isEmpty);
      expect(computer.inboxNames, isEmpty);
    });

    test('the receiver can cancel', () async {
      final computer = await TestPeer.start('computer');
      final phone = await TestPeer.start('phone');
      final pair = await phone.pairWith(computer);
      computer.tracker.addListener(() {
        for (final task in computer.tracker.active) {
          if (task.transferred > 0) computer.tracker.cancel(task);
        }
      });
      await expectLater(
        phone.client.sendFile(
          peer: computer.endpoint,
          pair: pair,
          local: phone.identity,
          file: await phone.createFile('big.bin', size: 400 * _mb),
          batchId: 'batch',
        ),
        throwsA(anyOf(isA<TransferInterrupted>(), isA<TransferException>())),
      );
      await waitUntil(() => computer.inboxNames.isEmpty);
      expect(computer.received, isEmpty);
    });
  });

  group('identity check', () {
    test('an impostor without the token gets nothing', () async {
      final phone = await TestPeer.start('phone');
      final computer = await TestPeer.start('computer');
      final pair = await phone.pairWith(computer);
      final seen = <String>[];
      final impostor = await startFakePeer((request) async {
        seen.add('${request.method} ${request.uri.path}');
        expect(request.headers.value('authorization'), isNull);
        await request.drain<void>();
        await reply(request, {'ok': true, 'proof': 'x' * 64});
      });
      await expectLater(
        phone.client.verifyPeer(
          peer: computer.endpointAt(impostor.port),
          pair: pair,
          local: phone.identity,
        ),
        throwsA(isA<PeerIdentityException>()),
      );
      expect(seen, ['POST /v1/verify']);
    });

    test('a verified device cannot be downgraded', () async {
      final phone = await TestPeer.start('phone');
      final computer = await TestPeer.start('computer');
      final pair = await phone.pairWith(computer);
      final impostor = await startFakePeer(
        (request) => reply(request, {'error': 'not_found'}, statusCode: 404),
      );
      await expectLater(
        phone.client.verifyPeer(
          peer: computer.endpointAt(impostor.port),
          pair: pair,
          local: phone.identity,
        ),
        throwsA(isA<PeerIdentityException>()),
      );
    });

    test('LanDrop 0.5 devices without the check still work', () async {
      final phone = await TestPeer.start('phone');
      final old = await startFakePeer((request) async {
        if (request.uri.path == '/v1/ping') {
          expect(request.headers.value('authorization'), 'Bearer token');
          await reply(request, {'ok': true});
        } else {
          await reply(request, {'error': 'not_found'}, statusCode: 404);
        }
      });
      expect(
        await phone.client.verifyPeer(
          peer: phone.endpointAt(old.port),
          pair: _pairWithToken(),
          local: phone.identity,
        ),
        isFalse,
      );
    });

    test('a proof is refused for an address of another machine', () async {
      final own = (await loadLocalAddresses()).firstOrNull;
      if (own == null) return markTestSkipped('needs a network address');
      final phone = await TestPeer.start('phone');
      final computer = await TestPeer.start('computer');
      final pair = await phone.pairWith(computer);
      final hash = tokenHash(pair.outgoingToken!);
      Future<int> verify(String claimed) async {
        final nonce = randomToken();
        final request = await HttpClient().postUrl(
          Uri.parse('http://${own.address}:${computer.server.port}/v1/verify'),
        );
        request.headers.set('x-device-id', 'phone');
        request.write(
          jsonEncode({
            'nonce': nonce,
            'address': claimed,
            'proof': peerProof(
              tokenHash: hash,
              role: PeerProofRole.client,
              nonce: nonce,
              address: claimed,
            ),
          }),
        );
        final response = await request.close();
        await response.drain<void>();
        return response.statusCode;
      }

      expect(await verify(own.address), HttpStatus.ok);
      expect(await verify('203.0.113.7'), HttpStatus.conflict);
    });
  });

  group('pairing', () {
    test('stops after repeated wrong codes until the guard is reset', () async {
      final phone = await TestPeer.start('phone');
      final computer = await TestPeer.start(
        'computer',
        pairingGuard: PairingGuard(perSourceLimit: 100, failureLimit: 3),
      );
      var locked = 0;
      computer.server.onPairingLocked = () => locked++;
      for (var attempt = 0; attempt < 3; attempt++) {
        await expectLater(
          phone.pairWith(computer, code: '0000'),
          throwsA(_transferError('invalid_code')),
        );
      }
      expect(locked, 1);
      await expectLater(
        phone.pairWith(computer),
        throwsA(_transferError('pairing_locked')),
      );
      computer.server.resetPairingGuard();
      expect((await phone.pairWith(computer)).canSend, isTrue);
    });

    test('requests from other web sites are rejected', () async {
      final computer = await TestPeer.start('computer');
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:${computer.server.port}/v1/pair'),
      );
      request.headers.set('origin', 'http://evil.example');
      request.write('{}');
      final response = await request.close();
      expect(response.statusCode, HttpStatus.forbidden);
      expect(await utf8.decodeStream(response), contains('foreign_origin'));
    });

    test('content is refused without a valid token', () async {
      final phone = await TestPeer.start('phone');
      final computer = await TestPeer.start('computer');
      await phone.pairWith(computer);
      await expectLater(
        phone.client.sendText(
          peer: computer.endpoint,
          pair: _pairWithToken(),
          local: phone.identity,
          text: 'x',
        ),
        throwsA(_transferError('unauthorized')),
      );
      expect(computer.received, isEmpty);
    });
  });
}

PairRecord _pairWithToken() => const PairRecord(
  peerId: 'peer',
  peerName: 'Peer',
  peerPlatform: 'test',
  lastHost: '127.0.0.1',
  lastPort: 1,
  outgoingToken: 'token',
);

Matcher _transferError(String code) =>
    isA<TransferException>().having((error) => error.code, 'code', code);
