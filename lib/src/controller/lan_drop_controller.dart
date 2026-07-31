import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mime/mime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/device_endpoint.dart';
import '../models/local_identity.dart';
import '../models/pair_record.dart';
import '../models/transfer_item.dart';
import '../models/web_portal_models.dart';
import '../services/discovery_service.dart';
import '../services/history_store.dart';
import '../services/identity_service.dart';
import '../services/network_constants.dart';
import '../services/pair_store.dart';
import '../services/storage_service.dart';
import '../services/transfer_client.dart';
import '../services/transfer_server.dart';
import '../utils/security.dart';

class LanDropController extends ChangeNotifier {
  LanDropController() {
    final preferences = SharedPreferencesAsync();
    _identityService = IdentityService(preferences);
    _pairStore = PairStore(const FlutterSecureStorage());
    _historyStore = HistoryStore();
    _server = TransferServer(
      pairStore: _pairStore,
      storage: _storage,
      identityProvider: () => identity,
      pairCodeProvider: () => pairCode,
      webPairKeyProvider: () => webPairKey,
    );
  }

  late final IdentityService _identityService;
  late final PairStore _pairStore;
  late final HistoryStore _historyStore;
  final StorageService _storage = StorageService();
  final DiscoveryService _discovery = DiscoveryService();
  final TransferClient _client = TransferClient();
  late final TransferServer _server;

  late LocalIdentity identity;
  String pairCode = randomPairCode();
  String webPairKey = randomToken();
  List<String> localIpAddresses = const [];
  bool initialized = false;
  bool busy = false;
  String? startupError;
  String? discoveryWarning;
  String? lastNotice;
  String? lastError;
  String? inboxPath;

  final Map<String, DeviceEndpoint> _onlineDevices = {};
  final Map<String, double> transferProgress = {};

  int get serverPort => _server.port;
  List<PairRecord> get pairs => _pairStore.records;
  List<TransferItem> get history => _historyStore.items;
  List<WebClientInfo> get webClients => _server.webClients;
  List<WebShareItem> get webShares => _server.webShares;

  List<DeviceEndpoint> get devices {
    final values = <String, DeviceEndpoint>{..._onlineDevices};
    for (final pair in _pairStore.records) {
      values.putIfAbsent(
        pair.peerId,
        () => DeviceEndpoint(
          id: pair.peerId,
          name: pair.peerName,
          platform: pair.peerPlatform,
          host: pair.lastHost,
          port: pair.lastPort,
          lastSeen: DateTime.fromMillisecondsSinceEpoch(0),
        ),
      );
    }
    final result = values.values.toList()
      ..sort((a, b) {
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return result;
  }

  List<DeviceEndpoint> get sendableDevices =>
      devices.where((device) => pairFor(device.id)?.canSend == true).toList();

  PairRecord? pairFor(String peerId) => _pairStore.get(peerId);

  Future<void> initialize() async {
    startupError = null;
    discoveryWarning = null;
    try {
      identity = await _identityService.load();
      await Future.wait([_pairStore.load(), _historyStore.load()]);
      inboxPath = (await _storage.inboxDirectory()).path;

      _server.onPairChanged = () {
        for (final pair in _pairStore.records) {
          _discovery.rememberAddress(pair.lastHost, pair.lastPort);
        }
        notifyListeners();
      };
      _server.onTransferReceived = (item) {
        unawaited(_recordIncoming(item));
      };
      _server.onWebClientsChanged = notifyListeners;
      _server.onWebSharesChanged = notifyListeners;
      await _server.start();
      localIpAddresses = await _loadLocalAddresses();

      _discovery.onDevicesChanged = _onDevicesChanged;
      for (final pair in _pairStore.records) {
        _discovery.rememberAddress(pair.lastHost, pair.lastPort);
      }
      try {
        await _discovery.start(identity, _server.port);
        discoveryWarning = _discovery.warning;
      } on Object catch (error) {
        discoveryWarning = '自动发现不可用：${friendlyError(error)}。仍可扫码或输入 IP。';
      }
      initialized = true;
    } on Object catch (error) {
      startupError = friendlyError(error);
      initialized = false;
    }
    notifyListeners();
  }

  void regeneratePairCode() {
    pairCode = randomPairCode();
    lastNotice = '已生成新的配对 code';
    notifyListeners();
  }

  void regenerateWebPairing() {
    webPairKey = randomToken();
    _server.revokeWebSessions();
    lastNotice = '已更新扫码配对二维码，旧网页会话已退出';
    notifyListeners();
  }

  String webPortalUrl(String address) {
    return Uri(
      scheme: 'http',
      host: address,
      port: serverPort,
      path: '/',
      fragment: 'pair=$webPairKey',
    ).toString();
  }

  Future<void> handleAppResumed() async {
    _discovery.refreshNow();
    localIpAddresses = await _loadLocalAddresses();
    notifyListeners();
  }

  Future<void> updateDeviceName(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty || normalized.length > 40) {
      throw const FormatException('设备名需为 1–40 个字符');
    }
    await _identityService.saveName(normalized);
    identity = identity.copyWith(name: normalized);
    _discovery.updateIdentity(identity);
    lastNotice = '设备名已保存';
    notifyListeners();
  }

  Future<DeviceEndpoint> addManualHost(String host) async {
    return _run(() async {
      final device = await _discovery.addManualHost(host);
      lastNotice = '已找到 ${device.name}';
      return device;
    });
  }

  Future<void> restartDiscovery() async {
    await _run(() async {
      await _discovery.restart();
      discoveryWarning = _discovery.warning;
      lastNotice = '已重新启动附近设备发现';
    });
  }

  Future<void> pair(DeviceEndpoint peer, String code) async {
    if (!RegExp(r'^\d{4}$').hasMatch(code)) {
      throw const FormatException('请输入 4 位数字 code');
    }
    await _run(() async {
      final currentPeer = _currentPeer(peer);
      final result = await _client.pair(
        currentPeer,
        identity,
        _server.port,
        code,
      );
      if (result.peerId != peer.id) {
        throw const FormatException('设备身份与发现信息不一致');
      }
      final previous = _pairStore.get(peer.id);
      await _pairStore.put(
        PairRecord(
          peerId: peer.id,
          peerName: result.peerName,
          peerPlatform: result.peerPlatform,
          lastHost: currentPeer.host,
          lastPort: currentPeer.port,
          outgoingToken: result.token,
          incomingTokenHash: previous?.incomingTokenHash,
        ),
      );
      _discovery.rememberEndpoint(currentPeer);
      lastNotice = '已验证 ${peer.name}，现在可以向它发送内容';
    });
  }

  Future<void> sendText(DeviceEndpoint peer, String text) async {
    final normalized = text.trim();
    if (normalized.isEmpty) {
      throw const FormatException('文字不能为空');
    }
    if (normalized.length > NetworkConstants.maximumTextCharacters) {
      throw const FormatException('文字过长');
    }
    final pair = _requirePair(peer.id);
    await _run(() async {
      final currentPeer = _currentPeer(peer);
      await _client.sendText(
        peer: currentPeer,
        pair: pair,
        local: identity,
        text: normalized,
      );
      await _historyStore.add(
        TransferItem(
          id: randomId(),
          kind: TransferKind.text,
          direction: TransferDirection.sent,
          peerId: peer.id,
          peerName: currentPeer.name,
          createdAt: DateTime.now(),
          text: normalized,
        ),
      );
      lastNotice = '文字已发送到 ${currentPeer.name}';
    });
  }

  Future<void> sendFiles(DeviceEndpoint peer, Iterable<String> paths) async {
    final pair = _requirePair(peer.id);
    final batchId = randomId();
    for (final value in paths) {
      final file = File(value);
      if (!await file.exists()) {
        throw FileSystemException('文件不存在', value);
      }
      final total = await file.length();
      if (total > NetworkConstants.maximumFileBytes) {
        throw const FormatException('单个文件不能超过 4 GB');
      }
      transferProgress[value] = 0;
      notifyListeners();
      try {
        // File/image pickers temporarily background the mobile app. Always
        // resolve the newest endpoint here instead of using the stale object
        // captured before the system picker opened.
        final currentPeer = _currentPeer(peer);
        await _client.sendFile(
          peer: currentPeer,
          pair: pair,
          local: identity,
          file: file,
          batchId: batchId,
          onProgress: (sent, length) {
            transferProgress[value] = length == 0 ? 1 : sent / length;
            notifyListeners();
          },
        );
        await _historyStore.add(
          TransferItem(
            id: randomId(),
            kind: TransferKind.file,
            direction: TransferDirection.sent,
            peerId: peer.id,
            peerName: currentPeer.name,
            createdAt: DateTime.now(),
            fileName: file.uri.pathSegments.last,
            filePath: file.path,
            mimeType: lookupMimeType(file.path),
            size: total,
            batchId: batchId,
          ),
        );
      } on Object catch (error) {
        lastError = friendlyError(error);
        rethrow;
      } finally {
        transferProgress.remove(value);
        notifyListeners();
      }
    }
    lastNotice = '文件已发送到 ${peer.name}';
    notifyListeners();
  }

  Future<void> shareWebText(String text) async {
    final normalized = text.trim();
    if (normalized.isEmpty) throw const FormatException('文字不能为空');
    if (normalized.length > NetworkConstants.maximumTextCharacters) {
      throw const FormatException('文字过长');
    }
    await _run(() async {
      final share = _server.shareWebText(normalized);
      await _historyStore.add(
        TransferItem(
          id: share.id,
          kind: TransferKind.text,
          direction: TransferDirection.sent,
          peerId: 'web-portal',
          peerName: '局域网页面',
          createdAt: share.createdAt,
          text: share.text,
        ),
      );
      lastNotice = '文字已共享到局域网页面';
    });
  }

  Future<void> shareWebFiles(Iterable<String> paths) async {
    await _run(() async {
      var count = 0;
      final batchId = randomId();
      for (final value in paths) {
        final share = await _server.shareWebFile(File(value), batchId: batchId);
        await _historyStore.add(
          TransferItem(
            id: share.id,
            kind: TransferKind.file,
            direction: TransferDirection.sent,
            peerId: 'web-portal',
            peerName: '局域网页面',
            createdAt: share.createdAt,
            fileName: share.fileName,
            filePath: share.filePath,
            mimeType: share.mimeType,
            size: share.size,
            batchId: batchId,
          ),
        );
        count++;
      }
      if (count > 0) lastNotice = '已共享 $count 个文件到局域网页面';
    });
  }

  void clearWebShares() {
    _server.clearWebShares();
    lastNotice = '已清空网页共享列表';
    notifyListeners();
  }

  Future<void> unpair(String peerId) async {
    await _pairStore.remove(peerId);
    lastNotice = '已解除配对';
    notifyListeners();
  }

  Future<void> clearHistory() async {
    await _historyStore.clear();
    lastNotice = '记录已清空（接收的文件仍保留）';
    notifyListeners();
  }

  Future<List<String>> localAddresses() async {
    if (localIpAddresses.isNotEmpty) return localIpAddresses;
    localIpAddresses = await _loadLocalAddresses();
    return localIpAddresses;
  }

  Future<List<String>> _loadLocalAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final all = interfaces
          .expand((interface) => interface.addresses)
          .map((address) => address.address)
          .toSet()
          .toList();
      final private = all.where(_isPrivateIPv4).toList();
      final result = private.isEmpty ? all : private;
      result.sort((left, right) {
        final score = _addressScore(left).compareTo(_addressScore(right));
        return score != 0 ? score : left.compareTo(right);
      });
      return result;
    } on Object {
      return const [];
    }
  }

  void clearMessages() {
    lastNotice = null;
    lastError = null;
  }

  void consumeMessage(String message) {
    if (lastError == message) lastError = null;
    if (lastNotice == message) lastNotice = null;
  }

  Future<void> _recordIncoming(TransferItem item) async {
    await _historyStore.add(item);
    lastNotice = item.kind == TransferKind.text
        ? '收到来自 ${item.peerName} 的文字'
        : '收到文件 ${item.fileName}';
    notifyListeners();
  }

  PairRecord _requirePair(String peerId) {
    final pair = _pairStore.get(peerId);
    if (pair == null || !pair.canSend) {
      throw StateError('请先输入对方的 code 完成验证');
    }
    return pair;
  }

  DeviceEndpoint _currentPeer(DeviceEndpoint fallback) {
    return _onlineDevices[fallback.id] ?? fallback;
  }

  void _onDevicesChanged(List<DeviceEndpoint> devices) {
    _onlineDevices
      ..clear()
      ..addEntries(devices.map((device) => MapEntry(device.id, device)));
    for (final device in devices) {
      _discovery.rememberEndpoint(device);
      final pair = _pairStore.get(device.id);
      if (pair != null &&
          (pair.lastHost != device.host ||
              pair.lastPort != device.port ||
              pair.peerName != device.name)) {
        unawaited(
          _pairStore.put(
            pair.copyWith(
              peerName: device.name,
              peerPlatform: device.platform,
              lastHost: device.host,
              lastPort: device.port,
            ),
          ),
        );
      }
    }
    notifyListeners();
  }

  Future<T> _run<T>(Future<T> Function() action) async {
    busy = true;
    lastError = null;
    notifyListeners();
    try {
      return await action();
    } on Object catch (error) {
      lastError = friendlyError(error);
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  String friendlyError(Object error) {
    if (error is TransferException) {
      return switch (error.code) {
        'invalid_code' => 'code 不正确',
        'too_many_attempts' => '尝试次数过多，请一分钟后再试',
        'invalid_qr' => '二维码已经失效，请重新扫描',
        'unauthorized' => '认证已失效，请解除配对后重新验证',
        'invalid_file_size' || 'file_too_large' => '文件过大',
        'incomplete_file' => '文件传输中断',
        _ => '对方设备返回错误：${error.code}',
      };
    }
    if (error is SocketException) {
      return '无法连接设备，请确认两端在同一局域网且防火墙已放行';
    }
    if (error is TimeoutException) return '连接超时';
    if (error is FormatException) return error.message.toString();
    if (error is FileSystemException) return error.message;
    if (error is StateError) return error.message;
    return error.toString().replaceFirst('Exception: ', '');
  }

  bool _isPrivateIPv4(String address) {
    final parts = address.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((part) => part == null)) return false;
    final first = parts[0]!;
    final second = parts[1]!;
    return first == 10 ||
        (first == 172 && second >= 16 && second <= 31) ||
        (first == 192 && second == 168);
  }

  int _addressScore(String address) {
    if (address.startsWith('192.168.')) return 0;
    if (address.startsWith('10.')) return 1;
    if (address.startsWith('172.')) return 2;
    return 3;
  }

  @override
  void dispose() {
    unawaited(_discovery.stop());
    unawaited(_server.stop());
    _client.close();
    super.dispose();
  }
}
