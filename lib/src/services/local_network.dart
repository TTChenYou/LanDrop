import 'dart:io';

/// One IPv4 address of this device.
class LocalAddress {
  const LocalAddress({required this.address, required this.interfaceName});

  static final _virtualName = RegExp(
    r'vethernet|virtual|vmware|vmnet|hyper-v|wsl|docker|\btap\b|tailscale|'
    r'zerotier|wireguard|vpn|bluetooth|蓝牙|藍牙|藍芽|^(tun|utun|ppp|wg|br-|veth)',
    caseSensitive: false,
  );

  final String address;
  final String interfaceName;

  /// Adapters of virtual machines and VPNs, which a phone cannot reach.
  bool get isVirtual => _virtualName.hasMatch(interfaceName);

  bool get isLinkLocal => address.startsWith('169.254.');

  bool get isPrivate {
    final parts = address.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.contains(null)) return false;
    return parts[0] == 10 ||
        (parts[0] == 172 && parts[1]! >= 16 && parts[1]! <= 31) ||
        (parts[0] == 192 && parts[1] == 168);
  }

  /// Lower is more likely to be the network shared with the other device.
  int get rank {
    var value = switch (address) {
      _ when address.startsWith('192.168.') => 0,
      _ when address.startsWith('10.') => 1,
      _ when isPrivate => 2,
      _ => 3,
    };
    if (isVirtual) value += 10;
    return value;
  }

  @override
  bool operator ==(Object other) =>
      other is LocalAddress &&
      other.address == address &&
      other.interfaceName == interfaceName;

  @override
  int get hashCode => Object.hash(address, interfaceName);
}

/// Best address first. Empty when there is no network.
Future<List<LocalAddress>> loadLocalAddresses() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return rankLocalAddresses([
      for (final interface in interfaces)
        for (final address in interface.addresses)
          LocalAddress(address: address.address, interfaceName: interface.name),
    ]);
  } on Object {
    return const [];
  }
}

List<LocalAddress> rankLocalAddresses(Iterable<LocalAddress> all) {
  final usable = all.where((item) => !item.isLinkLocal).toList();
  final private = usable.where((item) => item.isPrivate).toList();
  return (private.isEmpty ? usable : private)..sort((a, b) {
    final rank = a.rank.compareTo(b.rank);
    return rank != 0 ? rank : a.address.compareTo(b.address);
  });
}

/// Destinations for discovery broadcasts.
///
/// `255.255.255.255` leaves through one adapter only, usually the wrong one on
/// a PC with VPN or virtual machine adapters, so every subnet is addressed too.
/// Dart does not expose netmasks; /24 covers practically all home networks.
Set<String> broadcastTargets(Iterable<LocalAddress> addresses) => {
  '255.255.255.255',
  for (final item in addresses)
    '${item.address.substring(0, item.address.lastIndexOf('.'))}.255',
};
