class DeviceEndpoint {
  const DeviceEndpoint({
    required this.id,
    required this.name,
    required this.platform,
    required this.host,
    required this.port,
    this.isOnline = true,
  });

  final String id;
  final String name;
  final String platform;
  final String host;
  final int port;

  /// False for a paired device that discovery does not currently see.
  final bool isOnline;

  String get address => '$host:$port';

  @override
  bool operator ==(Object other) =>
      other is DeviceEndpoint &&
      other.id == id &&
      other.name == name &&
      other.platform == platform &&
      other.host == host &&
      other.port == port &&
      other.isOnline == isOnline;

  @override
  int get hashCode => Object.hash(id, name, platform, host, port, isOnline);
}
