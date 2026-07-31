import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/models/pair_record.dart';
import 'package:lan_drop/src/models/transfer_item.dart';

void main() {
  test('pair records preserve two independent directions', () {
    const record = PairRecord(
      peerId: 'peer-1',
      peerName: 'Phone',
      peerPlatform: 'android',
      lastHost: '192.168.1.20',
      lastPort: 40442,
      outgoingToken: 'send-token',
      incomingTokenHash: 'receive-token-hash',
    );

    final decoded = PairRecord.fromJson(record.toJson());
    expect(decoded.canSend, isTrue);
    expect(decoded.peerCanSend, isTrue);
    expect(decoded.isMutual, isTrue);
  });

  test('transfer history round trips', () {
    final item = TransferItem(
      id: 'transfer-1',
      kind: TransferKind.file,
      direction: TransferDirection.received,
      peerId: 'peer-1',
      peerName: 'Phone',
      createdAt: DateTime.utc(2026, 7, 29),
      fileName: 'photo.jpg',
      filePath: r'C:\Downloads\photo.jpg',
      mimeType: 'image/jpeg',
      size: 1024,
      batchId: 'batch-1',
    );

    final decoded = TransferItem.fromJson(item.toJson());
    expect(decoded.fileName, 'photo.jpg');
    expect(decoded.size, 1024);
    expect(decoded.direction, TransferDirection.received);
    expect(decoded.batchId, 'batch-1');
  });

  test('older transfer history without batch ID remains compatible', () {
    final decoded = TransferItem.fromJson({
      'id': 'legacy-transfer',
      'kind': 'file',
      'direction': 'received',
      'peerId': 'peer-1',
      'peerName': 'Phone',
      'createdAt': DateTime.utc(2026, 7, 29).toIso8601String(),
      'fileName': 'legacy.jpg',
      'filePath': r'C:\Downloads\legacy.jpg',
      'mimeType': 'image/jpeg',
      'size': 2048,
    });

    expect(decoded.batchId, isNull);
    expect(decoded.fileName, 'legacy.jpg');
  });
}
