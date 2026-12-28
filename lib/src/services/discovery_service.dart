import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nsd/nsd.dart';

import '../l10n/l10n.dart';
import '../models/device_endpoint.dart';
import '../models/local_identity.dart';
import '../utils/user_error.dart';
import 'address_book.dart';
import 'local_network.dart';
import 'network_constants.dart';
import 'presence.dart';

/// Finds other LanDrop devices.
///
/// Bonjour and UDP broadcasts tell us where a device might be; an HTTP probe of
/// `/v1/info` confirms it. Bonjour entries alone never count as online because
/// the system keeps them for up to two hours after a device disappeared.
class DiscoveryService {
  static const serviceType = '_landrop._tcp';
  static const _serviceNamePrefix = 'LanDrop-';
  static const _interval = Duration(seconds: 3);

  final Presence _presence = Presence();
  final AddressBook _addresses = AddressBook();

  Discovery? _discovery;
  Registration? _registration;
  RawDatagramSocket? _broadcastSocket;
  StreamSubscription<RawSocketEvent>? _broadcastSubscription;
  Timer? _refreshTimer;
  HttpClient? _probeClient;
  LocalIdentity? _identity;
  int _httpPort = 0;
  bool _probing = false;
  Set<String> _broadcastTargets = broadcastTargets(const []);
  List<DeviceEndpoint> _devices = const [];

  void Function(List<DeviceEndpoint> devices)? onDevicesChanged;

  /// Discovery methods that could not be started, with the reason.
  List<LocalizedText> warnings = const [];

  List<DeviceEndpoint> get devices => _devices;

  Future<void> start(LocalIdentity identity, int httpPort) async {
    await stop();
    _identity = identity;
    _httpPort = httpPort;
    _probeClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2)
      ..idleTimeout = const Duration(seconds: 15);
    final failures = <LocalizedText>[];

    try {
      await _startBroadcastDiscovery();
    } on Object catch (error) {
      failures.add((l10n) => l10n.discoveryBroadcastFailed('$error'));
    }
    try {
      _registration = await register(_localService());
    } on Object catch (error) {
      failures.add((l10n) => l10n.discoveryPublishFailed('$error'));
    }
    try {
      _discovery = await startDiscovery(
        serviceType,
        autoResolve: true,
        ipLookupType: IpLookupType.v4,
      );
      _discovery!.addListener(_collectBonjourAddresses);
    } on Object catch (error) {
      failures.add((l10n) => l10n.discoverySearchFailed('$error'));
    }

    warnings = failures;

    // Known addresses are still probed, so this runs even if all else failed.
    _refreshTimer = Timer.periodic(_interval, (_) => refreshNow());
    refreshNow();
  }

  Future<void> restart() async {
    final identity = _identity;
    if (identity == null || _httpPort == 0) return;
    await start(identity, _httpPort);
  }

  void updateIdentity(LocalIdentity identity) {
    _identity = identity;
    unawaited(_restartRegistration());
    _announce();
  }

  /// Call when this device got another address, so waiting peers are retried.
  void updateLocalAddresses(Iterable<LocalAddress> addresses) {
    final targets = broadcastTargets(addresses);
    if (setEquals(targets, _broadcastTargets)) return;
    _broadcastTargets = targets;
    _addresses.retryAllNow();
    refreshNow();
  }

  void refreshNow() {
    _collectBonjourAddresses();
    _announce(probe: true);
    _publish();
    unawaited(_probeDueAddresses());
  }

  /// Keeps looking for a paired device under its last known address.
  void rememberAddress(String host, int port) =>
      _addresses.remember(host, port, pinned: true);

  Future<DeviceEndpoint> addManualHost(String input) async {
    final address = normalizeAddress(input);
    final endpoint = await _probe(address);
    _addresses.remember(endpoint.host, endpoint.port, pinned: true);
    _presence.seen(endpoint, reachable: true);
    _publish();
    return endpoint;
  }

  /// Accepts `192.168.1.5`, `192.168.1.5:40442` and pasted `http://` links.
  @visibleForTesting
  static String normalizeAddress(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) throw UserError((l10n) => l10n.errorIpEmpty);
    final uri = Uri.tryParse(
      trimmed.contains('://') ? trimmed : 'http://$trimmed',
    );
    if (uri == null || uri.host.isEmpty || uri.host.contains(' ')) {
      throw UserError((l10n) => l10n.errorIpInvalid);
    }
    final port = uri.hasPort && uri.port != 0
        ? uri.port
        : NetworkConstants.transferPort;
    return '${uri.host}:$port';
  }

  // ---------------------------------------------------------------------------
  // UDP broadcast

  Future<void> _startBroadcastDiscovery() async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      NetworkConstants.discoveryPort,
      reuseAddress: true,
    );
    socket.broadcastEnabled = true;
    _broadcastSocket = socket;
    _broadcastSubscription = socket.listen(
      _handleBroadcastEvent,
      onError: (_) {},
    );
  }

  void _handleBroadcastEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    var answer = false;
    var changed = false;
    while (true) {
      final datagram = _broadcastSocket?.receive();
      if (datagram == null) break;
      final message = _parseAnnouncement(datagram);
      if (message == null) continue;
      final (endpoint, isProbe) = message;
      _addresses.remember(endpoint.host, endpoint.port, justHeard: true);
      _presence.seen(endpoint, reachable: false);
      changed = true;
      answer |= isProbe;
    }
    if (changed) _publish();
    if (answer) _announce();
  }

  (DeviceEndpoint, bool)? _parseAnnouncement(Datagram datagram) {
    try {
      final message = Map<String, Object?>.from(
        jsonDecode(utf8.decode(datagram.data)) as Map,
      );
      final endpoint = _parseEndpoint(message, datagram.address.address);
      return endpoint == null ? null : (endpoint, message['kind'] == 'probe');
    } on Object {
      // Unrelated or malformed traffic on the discovery port.
      return null;
    }
  }

  void _announce({bool probe = false}) {
    final identity = _identity;
    final socket = _broadcastSocket;
    if (identity == null || socket == null || _httpPort == 0) return;
    final payload = utf8.encode(
      jsonEncode({
        'signature': NetworkConstants.signature,
        'kind': probe ? 'probe' : 'announce',
        'id': identity.id,
        'name': identity.name,
        'platform': identity.platform,
        'port': _httpPort,
      }),
    );
    for (final target in _broadcastTargets) {
      try {
        socket.send(
          payload,
          InternetAddress(target),
          NetworkConstants.discoveryPort,
        );
      } on Object {
        // An adapter may just have disappeared; the others still work.
      }
    }
  }

  // ---------------------------------------------------------------------------
  // HTTP probes

  Future<void> _probeDueAddresses() async {
    if (_probing) return;
    final due = _addresses.due();
    if (due.isEmpty) return;
    _probing = true;
    try {
      await Future.wait(
        due.map((address) async {
          try {
            final endpoint = await _probe(address);
            _presence.seen(endpoint, reachable: true);
            _addresses.succeeded(address);
          } on Object {
            _addresses.failed(address);
          }
        }),
      );
      _publish();
    } finally {
      _probing = false;
    }
  }

  Future<DeviceEndpoint> _probe(String address) async {
    final client = _probeClient;
    if (client == null) {
      throw UserError((l10n) => l10n.errorDiscoveryNotStarted);
    }
    final request = await client.getUrl(Uri.parse('http://$address/v1/info'));
    final response = await request.close().timeout(const Duration(seconds: 3));
    if (response.statusCode != HttpStatus.ok) {
      throw UserError((l10n) => l10n.errorNotLanDrop);
    }
    const maximumInfoBytes = 16 * 1024;
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 3))) {
      bytes.addAll(chunk);
      if (bytes.length > maximumInfoBytes) {
        throw UserError((l10n) => l10n.errorNotLanDrop);
      }
    }
    final Map<String, Object?> json;
    try {
      json = Map<String, Object?>.from(jsonDecode(utf8.decode(bytes)) as Map);
    } on Object {
      throw UserError((l10n) => l10n.errorNotLanDrop);
    }
    if (json['id'] == _identity?.id) {
      throw UserError((l10n) => l10n.errorSelf);
    }
    // Host names are replaced by the address that really answered, because the
    // identity check before a transfer is bound to it.
    final host =
        response.connectionInfo?.remoteAddress.address ??
        Uri.parse('http://$address').host;
    return _parseEndpoint(json, host) ??
        (throw UserError((l10n) => l10n.errorNotLanDrop));
  }

  // ---------------------------------------------------------------------------
  // Bonjour

  void _collectBonjourAddresses() {
    for (final service in _discovery?.services ?? const <Service>[]) {
      final port = service.port;
      if (port == null ||
          service.name?.endsWith(_identity?.id ?? '-') == true) {
        continue;
      }
      final addresses = (service.addresses ?? const <InternetAddress>[])
          .where(
            (item) => item.type == InternetAddressType.IPv4 && !item.isLoopback,
          )
          .map((item) => item.address)
          .toList();
      final hostName = service.host?.replaceFirst(RegExp(r'\.$'), '');
      if (addresses.isEmpty && hostName != null) addresses.add(hostName);
      for (final address in addresses) {
        _addresses.remember(address, port);
      }
    }
  }

  Service _localService() {
    final identity = _identity!;
    Uint8List value(String text) => Uint8List.fromList(utf8.encode(text));
    return Service(
      name: '$_serviceNamePrefix${identity.id}',
      type: serviceType,
      port: _httpPort,
      txt: {
        'id': value(identity.id),
        'name': value(identity.name),
        'platform': value(identity.platform),
        'signature': value(NetworkConstants.signature),
      },
    );
  }

  Future<void> _restartRegistration() async {
    final previous = _registration;
    _registration = null;
    if (previous != null) {
      try {
        await unregister(previous);
      } on Object {
        // Continue and try to publish the updated identity.
      }
    }
    if (_identity == null || _httpPort == 0) return;
    try {
      _registration = await register(_localService());
    } on Object {
      // UDP announcements still carry the updated device name.
    }
  }

  // ---------------------------------------------------------------------------

  DeviceEndpoint? _parseEndpoint(Map<String, Object?> json, String host) {
    final id = json['id'];
    final name = json['name'];
    final platform = json['platform'];
    final port = json['port'];
    if (json['signature'] != NetworkConstants.signature ||
        id is! String ||
        id.isEmpty ||
        id.length > 128 ||
        id == _identity?.id ||
        name is! String ||
        platform is! String ||
        port is! int ||
        port < 1 ||
        port > 65535) {
      return null;
    }
    return DeviceEndpoint(
      id: id,
      name: name.length > 80 ? name.substring(0, 80) : name,
      platform: platform,
      host: host,
      port: port,
    );
  }

  void _publish() {
    final next = _presence.online();
    if (listEquals(next, _devices)) return;
    _devices = List.unmodifiable(next);
    onDevicesChanged?.call(_devices);
  }

  Future<void> stop() async {
    final discovery = _discovery;
    final registration = _registration;
    _discovery = null;
    _registration = null;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _probeClient?.close(force: true);
    _probeClient = null;

    await _broadcastSubscription?.cancel();
    _broadcastSubscription = null;
    _broadcastSocket?.close();
    _broadcastSocket = null;

    if (discovery != null) {
      discovery.removeListener(_collectBonjourAddresses);
      try {
        await stopDiscovery(discovery);
      } on Object {
        // Continue so an active registration is still released.
      }
    }
    if (registration != null) {
      try {
        await unregister(registration);
      } on Object {
        // Native discovery state is best-effort during app shutdown.
      }
    }
    _presence.clear();
    _publish();
  }
}
