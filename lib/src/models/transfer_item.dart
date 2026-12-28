enum TransferKind { text, file }

enum TransferDirection { received, sent }

class TransferItem {
  const TransferItem({
    required this.id,
    required this.kind,
    required this.direction,
    required this.peerId,
    required this.peerName,
    required this.createdAt,
    this.text,
    this.fileName,
    this.filePath,
    this.mimeType,
    this.size,
    this.batchId,
  });

  /// [peerId] of everything that was shared with the browser page.
  static const sharedWithBrowsersId = 'web-portal';

  final String id;
  final TransferKind kind;
  final TransferDirection direction;
  final String peerId;
  final String peerName;
  final DateTime createdAt;
  final String? text;
  final String? fileName;
  final String? filePath;
  final String? mimeType;
  final int? size;

  /// Groups files selected in one picker operation into a single transfer.
  ///
  /// Older history entries don't have this value and remain compatible.
  final String? batchId;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'direction': direction.name,
    'peerId': peerId,
    'peerName': peerName,
    'createdAt': createdAt.toIso8601String(),
    'text': text,
    'fileName': fileName,
    'filePath': filePath,
    'mimeType': mimeType,
    'size': size,
    'batchId': batchId,
  };

  factory TransferItem.fromJson(Map<String, Object?> json) {
    return TransferItem(
      id: json['id']! as String,
      kind: TransferKind.values.byName(json['kind']! as String),
      direction: TransferDirection.values.byName(json['direction']! as String),
      peerId: json['peerId']! as String,
      peerName: json['peerName']! as String,
      createdAt: DateTime.parse(json['createdAt']! as String),
      text: json['text'] as String?,
      fileName: json['fileName'] as String?,
      filePath: json['filePath'] as String?,
      mimeType: json['mimeType'] as String?,
      size: (json['size'] as num?)?.toInt(),
      batchId: json['batchId'] as String?,
    );
  }
}
