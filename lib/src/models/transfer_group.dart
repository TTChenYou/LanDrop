import 'transfer_item.dart';

class DeviceTransferGroup {
  DeviceTransferGroup({
    required this.peerId,
    required this.peerName,
    required this.batches,
  });

  final String peerId;
  final String peerName;
  final List<TransferBatch> batches;

  int get itemCount =>
      batches.fold(0, (total, batch) => total + batch.items.length);
  DateTime get latest => batches.first.latest;
}

class TransferBatch {
  TransferBatch({
    required this.key,
    required this.items,
    required this.isLegacyImageBatch,
  });

  final String key;
  final List<TransferItem> items;
  final bool isLegacyImageBatch;

  DateTime get latest => items
      .map((item) => item.createdAt)
      .reduce((left, right) => left.isAfter(right) ? left : right);
}

List<DeviceTransferGroup> groupTransfersByDevice(List<TransferItem> history) {
  final byDevice = <String, List<TransferItem>>{};
  for (final item in history) {
    byDevice.putIfAbsent(item.peerId, () => []).add(item);
  }

  final groups = <DeviceTransferGroup>[];
  for (final entry in byDevice.entries) {
    final items = entry.value
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final batches = <TransferBatch>[];
    final explicitBatches = <String, TransferBatch>{};

    for (final item in items) {
      final explicitId = item.batchId;
      if (explicitId != null && explicitId.isNotEmpty) {
        final key = '${item.direction.name}:$explicitId';
        final existing = explicitBatches[key];
        if (existing != null) {
          existing.items.add(item);
        } else {
          final batch = TransferBatch(
            key: key,
            items: [item],
            isLegacyImageBatch: false,
          );
          explicitBatches[key] = batch;
          batches.add(batch);
        }
        continue;
      }

      final previous = batches.lastOrNull;
      final canJoinLegacyImages =
          isImageTransfer(item) &&
          previous != null &&
          previous.isLegacyImageBatch &&
          previous.items.first.direction == item.direction &&
          previous.latest.difference(item.createdAt).abs() <=
              const Duration(minutes: 2);
      if (canJoinLegacyImages) {
        previous.items.add(item);
      } else {
        batches.add(
          TransferBatch(
            key: 'legacy:${item.id}',
            items: [item],
            isLegacyImageBatch: isImageTransfer(item),
          ),
        );
      }
    }

    for (final batch in batches) {
      batch.items.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    batches.sort((a, b) => b.latest.compareTo(a.latest));
    groups.add(
      DeviceTransferGroup(
        peerId: entry.key,
        peerName: items.first.peerName,
        batches: batches,
      ),
    );
  }
  groups.sort((a, b) => b.latest.compareTo(a.latest));
  return groups;
}

bool isImageTransfer(TransferItem item) {
  if (item.kind != TransferKind.file) return false;
  if (item.mimeType?.startsWith('image/') == true) return true;
  final name = (item.fileName ?? '').toLowerCase();
  return RegExp(
    r'\.(jpg|jpeg|png|gif|webp|bmp|heic|heif|avif)$',
  ).hasMatch(name);
}
