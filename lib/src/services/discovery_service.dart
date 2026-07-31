import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nsd/nsd.dart';

import '../models/device_endpoint.dart';
import '../models/local_identity.dart';
import 'network_constants.dart';

class DiscoveryService {
  static const serviceType = '_landrop._tcp';
  static const _serviceNamePrefix = 'LanDrop-';
  static const _onlineWindow = Duration(seconds: 12);

  Discovery? _discovery;
  Registration? _registration;
  RawDatagramSocket? _broadcastSocket;
  StreamSubscription<RawSocketEvent>? _broadcastSubscription;
  Timer? _refreshTimer;
  LocalIdentity? _identity;
  int _httpPort = 0;
  bool _probing = false;

  final Map<String, DeviceEndpoint> _bonjourDevices = {};
  final Map<String, DeviceEndpoint> _broadcastDevices = {};
  final Map<String, DeviceEndpoint> _probedDevices = {};
  final Map<String, DeviceEndpoint> _devices = {};
  final Set<String> _knownAddresses = {};

  void Function(List<DeviceEndpoint> devices)? onDevicesChanged;
  String? warning;

  List<DeviceEndpoint> get devices => List.unmodifiable(_devices.values);

  Future<void> start(LocalIdentity identity, int httpPort) async {
    await stop(clearKnownAddresses: false);
    _identity = identity;
    _httpPort = httpPort;
    warning = null;
    final errors = <String>[];

    try {
      await _startBroadcastDiscovery();
    } on Object catch (error) {
      errors.add('UDP 广播不可用：$error');
    }

    try {
      _registration = await register(_localService());
    } on Object catch (error) {
      errors.add('Bonjour 发布失败：$error');
    }

    try {
      _discovery = await startDiscovery(
        serviceType,
        autoResolve: true,
        ipLookupType: IpLookupType.v4,
      );
      _discovery!.addListener(_syncBonjourServices);
    } on Object catch (error) {
      errors.add('Bonjour 搜索失败：$error');
    }

    if (_broadcastSocket == null && _discovery == null) {
      throw StateError(errors.join('；'));
    }
    if (errors.isNotEmpty) warning = errors.join('；');

    _refreshTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refresh(),
    );
    _refresh();
  }

  void updateIdentity(LocalIdentity identity) {
    _identity = identity;
    unawaited(_restartRegistration());
    _announce();
  }

  Future<void> restart() async {
    final identity = _identity;
    if (identity == null || _httpPort == 0) return;
    await start(identity, _httpPort);
  }

  void refreshNow() {
    _refresh();
  }

  void rememberEndpoint(DeviceEndpoint endpoint) {
    _knownAddresses.add('${endpoint.host}:${endpoint.port}');
  }

  void rememberAddress(String host, int port) {
    if (host.trim().isEmpty || port < 1 || port > 65535) return;
    _knownAddresses.add('${host.trim()}:$port');
  }

  Future<DeviceEndpoint> addManualHost(String host) async {
    final normalized = host.trim();
    if (normalized.isEmpty) {
      throw const FormatException('请输入 IP 地址');
    }
    final address = normalized.contains(':')
        ? normalized
        : '$normalized:${NetworkConstants.transferPort}';
    return addManualAddress(address);
  }

  Future<DeviceEndpoint> addManualAddress(String address) async {
    final normalized = _normalizeAddress(address);
    final endpoint = await _probeAddress(normalized);
    _knownAddresses.add(normalized);
    _probedDevices[endpoint.id] = endpoint;
    _rebuildDevices();
    return endpoint;
  }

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
    final socket = _broadcastSocket;
    if (socket == null) return;
    Datagram? datagram;
    while ((datagram = socket.receive()) != null) {
      try {
        final message = Map<String, Object?>.from(
          jsonDecode(utf8.decode(datagram!.data)) as Map,
        );
        if (message['signature'] != NetworkConstants.signature) continue;
        final id = message['id'];
        final name = message['name'];
        final platform = message['platform'];
        final port = (message['port'] as num?)?.toInt();
        if (id is! String ||
            name is! String ||
            platform is! String ||
            port == null ||
            port < 1 ||
            port > 65535 ||
            id == _identity?.id) {
          continue;
        }
        final endpoint = DeviceEndpoint(
          id: id,
          name: name,
          platform: platform,
          host: datagram.address.address,
          port: port,
          lastSeen: DateTime.now(),
        );
        _broadcastDevices[id] = endpoint;
        rememberEndpoint(endpoint);
        _rebuildDevices();
        if (message['kind'] == 'probe') _announce();
      } on Object {
        // Ignore unrelated or malformed UDP traffic on the discovery port.
      }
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
    try {
      socket.send(
        payload,
        InternetAddress('255.255.255.255'),
        NetworkConstants.discoveryPort,
      );
    } on Object {
      // Bonjour and active HTTP probes remain available as fallbacks.
    }
  }

  void _refresh() {
    _syncBonjourServices();
    _announce(probe: true);
    _pruneStaleDevices();
    unawaited(_probeKnownAddresses());
  }

  Future<void> _probeKnownAddresses() async {
    if (_probing || _knownAddresses.isEmpty) return;
    _probing = true;
    try {
      final addresses = _knownAddresses.toList();
      await Future.wait(
        addresses.map((address) async {
          try {
            final endpoint = await _probeAddress(address);
            _probedDevices[endpoint.id] = endpoint;
          } on Object {
            // The previous endpoint remains until its online window expires.
          }
        }),
      );
      _pruneStaleDevices();
    } finally {
      _probing = false;
    }
  }

  Future<DeviceEndpoint> _probeAddress(String address) async {
    final uri = Uri.parse('http://$address/v1/info');
    if (uri.host.isEmpty || !uri.hasPort) {
      throw const FormatException('IP 地址格式不正确');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(
        const Duration(seconds: 3),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('设备返回 ${response.statusCode}');
      }
      const maximumInfoBytes = 16 * 1024;
      var length = 0;
      final bytes = <int>[];
      await for (final chunk in response) {
        length += chunk.length;
        if (length > maximumInfoBytes) {
          throw const FormatException('设备信息过大');
        }
        bytes.addAll(chunk);
      }
      final json = Map<String, Object?>.from(
        jsonDecode(utf8.decode(bytes)) as Map,
      );
      if (json['signature'] != NetworkConstants.signature) {
        throw const FormatException('这不是 LanDrop 设备');
      }
      final endpoint = DeviceEndpoint(
        id: json['id']! as String,
        name: json['name']! as String,
        platform: json['platform']! as String,
        host: uri.host,
        port: (json['port']! as num).toInt(),
        lastSeen: DateTime.now(),
      );
      if (endpoint.id == _identity?.id) {
        throw const FormatException('不能连接本机');
      }
      return endpoint;
    } finally {
      client.close(force: true);
    }
  }

  String _normalizeAddress(String value) {
    var normalized = value.trim();
    if (normalized.startsWith('http://')) {
      normalized = normalized.substring('http://'.length);
    }
    normalized = normalized.split('/').first;
    final uri = Uri.parse('http://$normalized/v1/info');
    if (uri.host.isEmpty) throw const FormatException('IP 地址格式不正确');
    final port = uri.hasPort ? uri.port : NetworkConstants.transferPort;
    return '${uri.host}:$port';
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

  void _syncBonjourServices() {
    final discovery = _discovery;
    if (discovery == null) return;
    final next = <String, DeviceEndpoint>{};
    for (final service in discovery.services) {
      final endpoint = _endpointFromService(service);
      if (endpoint != null) {
        next[endpoint.id] = endpoint;
        rememberEndpoint(endpoint);
      }
    }
    _bonjourDevices
      ..clear()
      ..addAll(next);
    _rebuildDevices();
  }

  DeviceEndpoint? _endpointFromService(Service service) {
    try {
      final txt = service.txt ?? const <String, Uint8List?>{};
      String? text(String key) {
        final bytes = txt[key];
        return bytes == null ? null : utf8.decode(bytes);
      }

      final id =
          text('id') ??
          (service.name?.startsWith(_serviceNamePrefix) == true
              ? service.name!.substring(_serviceNamePrefix.length)
              : null);
      final port = service.port;
      final signature = text('signature');
      if (id == null ||
          id.isEmpty ||
          id == _identity?.id ||
          port == null ||
          port < 1 ||
          (signature != null && signature != NetworkConstants.signature)) {
        return null;
      }

      String? host;
      final addresses = service.addresses ?? const <InternetAddress>[];
      for (final address in addresses) {
        if (address.type == InternetAddressType.IPv4 && !address.isLoopback) {
          host = address.address;
          break;
        }
      }
      host ??= service.host?.replaceFirst(RegExp(r'\.$'), '');
      if (host == null || host.isEmpty) return null;

      return DeviceEndpoint(
        id: id,
        name: text('name') ?? service.name ?? 'LanDrop 设备',
        platform: text('platform') ?? 'unknown',
        host: host,
        port: port,
        lastSeen: DateTime.now(),
      );
    } on Object {
      return null;
    }
  }

  void _pruneStaleDevices() {
    final cutoff = DateTime.now().subtract(_onlineWindow);
    for (final source in [_broadcastDevices, _probedDevices]) {
      source.removeWhere((_, endpoint) => endpoint.lastSeen.isBefore(cutoff));
    }
    _rebuildDevices();
  }

  void _rebuildDevices() {
    final next = <String, DeviceEndpoint>{};
    for (final source in [_bonjourDevices, _broadcastDevices, _probedDevices]) {
      for (final endpoint in source.values) {
        final previous = next[endpoint.id];
        if (previous == null || endpoint.lastSeen.isAfter(previous.lastSeen)) {
          next[endpoint.id] = endpoint;
        }
      }
    }
    if (_sameDevices(_devices, next)) return;
    _devices
      ..clear()
      ..addAll(next);
    final sorted = _devices.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    onDevicesChanged?.call(sorted);
  }

  bool _sameDevices(
    Map<String, DeviceEndpoint> left,
    Map<String, DeviceEndpoint> right,
  ) {
    if (left.length != right.length) return false;
    for (final entry in left.entries) {
      final other = right[entry.key];
      if (other == null ||
          other.name != entry.value.name ||
          other.platform != entry.value.platform ||
          other.host != entry.value.host ||
          other.port != entry.value.port ||
          other.lastSeen != entry.value.lastSeen) {
        return false;
      }
    }
    return true;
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
    if (_identity != null && _httpPort != 0) {
      try {
        _registration = await register(_localService());
      } on Object {
        // UDP announcements still carry the updated device name.
      }
    }
  }

  Future<void> stop({bool clearKnownAddresses = true}) async {
    final discovery = _discovery;
    final registration = _registration;
    _discovery = null;
    _registration = null;
    _refreshTimer?.cancel();
    _refreshTimer = null;

    await _broadcastSubscription?.cancel();
    _broadcastSubscription = null;
    _broadcastSocket?.close();
    _broadcastSocket = null;

    if (discovery != null) {
      discovery.removeListener(_syncBonjourServices);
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

    _bonjourDevices.clear();
    _broadcastDevices.clear();
    _probedDevices.clear();
    _devices.clear();
    if (clearKnownAddresses) _knownAddresses.clear();
  }
}
