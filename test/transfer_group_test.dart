import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/models/transfer_group.dart';
import 'package:lan_drop/src/models/transfer_item.dart';

void main() {
  test('groups transfers by device and explicit picker batch', () {
    final now = DateTime.utc(2026, 7, 29, 10);
    final history = [
      _photo('p1', 'phone-1', 'iPhone', now, batchId: 'batch-a'),
      _photo(
        'p2',
        'phone-1',
        'iPhone',
        now.subtract(const Duration(seconds: 1)),
        batchId: 'batch-a',
      ),
      _photo(
        'p3',
        'phone-1',
        'iPhone',
        now.subtract(const Duration(seconds: 2)),
        batchId: 'batch-a',
      ),
      _photo('p4', 'phone-2', 'Android', now, batchId: 'batch-b'),
    ];

    final groups = groupTransfersByDevice(history);

    expect(groups, hasLength(2));
    final iphone = groups.singleWhere((group) => group.peerId == 'phone-1');
    expect(iphone.batches, hasLength(1));
    expect(iphone.batches.single.items, hasLength(3));
  });

  test('legacy nearby photos group but text starts a separate batch', () {
    final now = DateTime.utc(2026, 7, 29, 10);
    final history = [
      _photo('p1', 'phone-1', 'Phone', now),
      _photo(
        'p2',
        'phone-1',
        'Phone',
        now.subtract(const Duration(seconds: 30)),
      ),
      TransferItem(
        id: 'text',
        kind: TransferKind.text,
        direction: TransferDirection.received,
        peerId: 'phone-1',
        peerName: 'Phone',
        createdAt: now.subtract(const Duration(seconds: 40)),
        text: 'hello',
      ),
      _photo(
        'p3',
        'phone-1',
        'Phone',
        now.subtract(const Duration(seconds: 50)),
      ),
    ];

    final batches = groupTransfersByDevice(history).single.batches;

    expect(batches, hasLength(3));
    expect(batches.first.items, hasLength(2));
    expect(batches[1].items.single.kind, TransferKind.text);
    expect(batches[2].items, hasLength(1));
  });

  test('detects common image extensions when old MIME type is missing', () {
    final item = _photo(
      'p1',
      'phone-1',
      'Phone',
      DateTime.utc(2026, 7, 29),
      includeMime: false,
    );

    expect(isImageTransfer(item), isTrue);
  });
}

TransferItem _photo(
  String id,
  String peerId,
  String peerName,
  DateTime createdAt, {
  String? batchId,
  bool includeMime = true,
}) {
  return TransferItem(
    id: id,
    kind: TransferKind.file,
    direction: TransferDirection.received,
    peerId: peerId,
    peerName: peerName,
    createdAt: createdAt,
    fileName: '$id.jpg',
    filePath: 'C:\\Inbox\\$id.jpg',
    mimeType: includeMime ? 'image/jpeg' : null,
    size: 1024,
    batchId: batchId,
  );
}
