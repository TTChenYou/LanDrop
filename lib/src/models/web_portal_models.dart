enum WebShareKind { text, file }

class WebClientInfo {
  const WebClientInfo({
    required this.id,
    required this.name,
    required this.host,
    required this.lastSeen,
  });

  /// The page polls every three seconds while it is visible.
  static const onlineWindow = Duration(seconds: 15);

  final String id;
  final String name;
  final String host;
  final DateTime lastSeen;

  bool get isOnline => DateTime.now().difference(lastSeen) < onlineWindow;
}

class WebShareItem {
  const WebShareItem({
    required this.id,
    required this.kind,
    required this.createdAt,
    this.text,
    this.fileName,
    this.filePath,
    this.mimeType,
    this.size,
    this.batchId,
  });

  final String id;
  final WebShareKind kind;
  final DateTime createdAt;
  final String? text;
  final String? fileName;
  final String? filePath;
  final String? mimeType;
  final int? size;
  final String? batchId;

  Map<String, Object?> toPublicJson() => {
    'id': id,
    'kind': kind.name,
    'createdAt': createdAt.toIso8601String(),
    'text': text,
    'fileName': fileName,
    'mimeType': mimeType,
    'size': size,
    'batchId': batchId,
  };
}
