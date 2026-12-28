class PairRecord {
  const PairRecord({
    required this.peerId,
    required this.peerName,
    required this.peerPlatform,
    required this.lastHost,
    required this.lastPort,
    this.outgoingToken,
    this.incomingTokenHash,
    this.supportsVerify = false,
  });

  final String peerId;
  final String peerName;
  final String peerPlatform;
  final String lastHost;
  final int lastPort;

  /// Token issued by the peer after this device entered the peer's code.
  final String? outgoingToken;

  /// SHA-256 of the token this device issued after the peer entered our code.
  final String? incomingTokenHash;

  /// The peer has proven its identity once, so it must do so every time.
  final bool supportsVerify;

  bool get canSend => outgoingToken?.isNotEmpty == true;
  bool get peerCanSend => incomingTokenHash?.isNotEmpty == true;
  bool get isMutual => canSend && peerCanSend;

  PairRecord copyWith({
    String? peerName,
    String? peerPlatform,
    String? lastHost,
    int? lastPort,
    String? outgoingToken,
    String? incomingTokenHash,
    bool? supportsVerify,
  }) {
    return PairRecord(
      peerId: peerId,
      peerName: peerName ?? this.peerName,
      peerPlatform: peerPlatform ?? this.peerPlatform,
      lastHost: lastHost ?? this.lastHost,
      lastPort: lastPort ?? this.lastPort,
      outgoingToken: outgoingToken ?? this.outgoingToken,
      incomingTokenHash: incomingTokenHash ?? this.incomingTokenHash,
      supportsVerify: supportsVerify ?? this.supportsVerify,
    );
  }

  Map<String, Object?> toJson() => {
    'peerId': peerId,
    'peerName': peerName,
    'peerPlatform': peerPlatform,
    'lastHost': lastHost,
    'lastPort': lastPort,
    'outgoingToken': outgoingToken,
    'incomingTokenHash': incomingTokenHash,
    'supportsVerify': supportsVerify,
  };

  factory PairRecord.fromJson(Map<String, Object?> json) {
    return PairRecord(
      peerId: json['peerId']! as String,
      peerName: json['peerName']! as String,
      peerPlatform: json['peerPlatform']! as String,
      lastHost: json['lastHost']! as String,
      lastPort: (json['lastPort']! as num).toInt(),
      outgoingToken: json['outgoingToken'] as String?,
      incomingTokenHash: json['incomingTokenHash'] as String?,
      supportsVerify: json['supportsVerify'] == true,
    );
  }
}
