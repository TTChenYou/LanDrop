class NetworkConstants {
  const NetworkConstants._();

  static const signature = 'LANDROP/1';
  static const transferPort = 40442;
  static const discoveryPort = 40443;

  /// Tried in order when another program already occupies [transferPort].
  /// Peers learn the actual port through discovery.
  static const fallbackTransferPorts = [40444, 40445, 40446];

  static const maximumFileBytes = 4 * 1024 * 1024 * 1024;
  static const maximumTextCharacters = 200000;

  /// A transfer without a single byte of progress for this long is dead.
  static const stallTimeout = Duration(seconds: 45);
}
