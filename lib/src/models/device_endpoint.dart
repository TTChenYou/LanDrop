class DeviceEndpoint {
  const DeviceEndpoint({
    required this.id,
    required this.name,
    required this.platform,
    required this.host,
    required this.port,
    required this.lastSeen,
  });

  final String id;
  final String name;
  final String platform;
  final String host;
  final int port;
  final DateTime lastSeen;

  bool get isOnline =>
      DateTime.now().difference(lastSeen) < const Duration(seconds: 12);

  DeviceEndpoint copyWith({
    String? name,
    String? platform,
    String? host,
    int? port,
    DateTime? lastSeen,
  }) {
    return DeviceEndpoint(
      id: id,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      host: host ?? this.host,
      port: port ?? this.port,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}
