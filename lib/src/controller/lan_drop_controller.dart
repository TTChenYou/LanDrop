import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/device_endpoint.dart';
import '../models/local_identity.dart';
import '../models/pair_record.dart';
import '../models/transfer_item.dart';
import '../models/transfer_task.dart';
import '../models/web_portal_models.dart';
import '../services/discovery_service.dart';
import '../services/file_sender.dart';
import '../services/history_store.dart';
import '../services/identity_service.dart';
import '../services/local_network.dart';
import '../services/network_constants.dart';
import '../services/pair_store.dart';
import '../services/settings_store.dart';
import '../services/storage_service.dart';
import '../services/transfer_client.dart';
import '../services/transfer_server.dart';
import '../services/transfer_tracker.dart';
import '../services/web_assets.dart';
import '../utils/friendly_error.dart';
import '../utils/security.dart';

/// A short message for the user, shown as a snack bar.
class AppMessage {
  const AppMessage(this.text, {this.isError = false});

  final String text;
  final bool isError;
}

/// Application state shared by all screens.
///
/// Actions throw on failure and leave showing the error to the caller; things
/// that happen on their own, such as an incoming file, go to [messages].
class LanDropController extends ChangeNotifier {
  LanDropController({
    SharedPreferencesAsync? preferences,
    FlutterSecureStorage secureStorage = const FlutterSecureStorage(),
    StorageService? storage,
    HistoryStore? history,
    DiscoveryService? discovery,
    TransferClient? client,
    List<int>? serverPorts,
  }) : _storage = storage ?? StorageService(),
       _history = history ?? HistoryStore(),
       _discovery = discovery ?? DiscoveryService(),
       _client = client ?? TransferClient(),
       _pairStore = PairStore(secureStorage) {
    final resolvedPreferences = preferences ?? SharedPreferencesAsync();
    _identityService = IdentityService(resolvedPreferences);
    settings = SettingsStore(resolvedPreferences);
    _server = TransferServer(
      pairStore: _pairStore,
      storage: _storage,
      tracker: transfers,
      identityProvider: () => identity,
      pairCodeProvider: () => pairCode,
      webPairKeyProvider: () => _webPairKey,
      ports:
          serverPorts ??
          const [
            NetworkConstants.transferPort,
            ...NetworkConstants.fallbackTransferPorts,
          ],
    );
    _sender = FileSender(
      client: _client,
      tracker: transfers,
      identity: () => identity,
      endpointFor: _onlineEndpoint,
      requirePair: _requirePair,
      onPeerVerified: _markVerified,
      onSent: _addHistory,
    );
  }

  static const _webPeerId = 'web-portal';
  static const _webPeerName = '局域网页面';

  final StorageService _storage;
  final HistoryStore _history;
  final DiscoveryService _discovery;
  final TransferClient _client;
  final PairStore _pairStore;
  late final IdentityService _identityService;
  late final TransferServer _server;
  late final FileSender _sender;
  late final SettingsStore settings;

  /// Notifies separately, so progress does not rebuild the whole app.
  final TransferTracker transfers = TransferTracker();

  final StreamController<AppMessage> _messages = StreamController.broadcast();
  Timer? _housekeepingTimer;
  Map<String, DeviceEndpoint> _onlineDevices = const {};
  Set<String> _onlineWebClients = const {};
  String _webPairKey = randomToken();
  bool _disposed = false;

  late LocalIdentity identity;
  String pairCode = randomPairCode();
  List<LocalAddress> localAddresses = const [];
  bool initialized = false;
  bool busy = false;
  String? startupError;
  String? discoveryWarning;
  String? inboxPath;

  Stream<AppMessage> get messages => _messages.stream;
  int get serverPort => _server.port;
  bool get isPairingLocked => _server.isPairingLocked;
  List<PairRecord> get pairs => _pairStore.records;
  List<TransferItem> get history => _history.items;
  List<WebShareItem> get webShares => _server.webShares;
  List<WebClientInfo> get onlineWebClients =>
      _server.webClients.where((client) => client.isOnline).toList();

  /// Online devices first, then paired devices that are currently offline.
  List<DeviceEndpoint> get devices {
    final offline = [
      for (final pair in _pairStore.records)
        if (!_onlineDevices.containsKey(pair.peerId))
          DeviceEndpoint(
            id: pair.peerId,
            name: pair.peerName,
            platform: pair.peerPlatform,
            host: pair.lastHost,
            port: pair.lastPort,
            isOnline: false,
          ),
    ];
    int byName(DeviceEndpoint a, DeviceEndpoint b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return [
      ..._onlineDevices.values.toList()..sort(byName),
      ...offline..sort(byName),
    ];
  }

  List<DeviceEndpoint> get sendableDevices =>
      devices.where((device) => pairFor(device.id)?.canSend == true).toList();

  PairRecord? pairFor(String peerId) => _pairStore.get(peerId);

  // ---------------------------------------------------------------------------
  // Lifecycle

  Future<void> initialize() async {
    startupError = null;
    discoveryWarning = null;
    try {
      identity = await _identityService.load();
      await Future.wait([_pairStore.load(), _history.load(), settings.load()]);
      await _openInbox();
      await _startServer();
      await _startDiscovery();
      _housekeepingTimer?.cancel();
      _housekeepingTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(_housekeeping()),
      );
      initialized = true;
    } on Object catch (error) {
      startupError = friendlyError(error);
      initialized = false;
    }
    _notify();
  }

  Future<void> _openInbox() async {
    final custom = settings.inboxPath;
    if (custom != null) {
      try {
        inboxPath = (await _storage.useInbox(custom)).path;
      } on FileSystemException {
        // For example a USB drive that is not plugged in today.
        scheduleMicrotask(
          () => _say('接收目录 $custom 不可用，本次改用默认目录', isError: true),
        );
      }
    }
    inboxPath = (await _storage.inboxDirectory()).path;
    unawaited(_storage.removeStalePartials());
  }

  Future<void> _startServer() async {
    _server
      ..webAssets = await loadWebAssets(rootBundle)
      ..onPairChanged = _handlePairChanged
      ..onPairingLocked = _handlePairingLocked
      ..onTransferReceived = _handleReceived
      ..onWebClientsChanged = _notify
      ..onWebSharesChanged = _notify;
    await _server.start();
    localAddresses = await loadLocalAddresses();
  }

  Future<void> _startDiscovery() async {
    _discovery.onDevicesChanged = _handleDevicesChanged;
    _rememberPairedAddresses();
    _discovery.updateLocalAddresses(localAddresses);
    await _discovery.start(identity, _server.port);
    discoveryWarning = _discovery.warning;
  }

  /// Notices network switches and browsers that went away without a request.
  Future<void> _housekeeping() async {
    final addresses = await loadLocalAddresses();
    final clients = onlineWebClients.map((client) => client.id).toSet();
    if (_disposed) return;
    final addressesChanged = !listEquals(addresses, localAddresses);
    if (addressesChanged) {
      localAddresses = addresses;
      _discovery.updateLocalAddresses(addresses);
    }
    if (addressesChanged || !setEquals(clients, _onlineWebClients)) {
      _onlineWebClients = clients;
      _notify();
    }
  }

  Future<void> handleAppResumed() async {
    if (!initialized) return;
    _discovery.refreshNow();
    await _housekeeping();
  }

  // ---------------------------------------------------------------------------
  // Settings

  Future<void> updateDeviceName(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty || normalized.length > 40) {
      throw const FormatException('设备名需为 1–40 个字符');
    }
    await _identityService.saveName(normalized);
    identity = identity.copyWith(name: normalized);
    _discovery.updateIdentity(identity);
    _say('设备名已保存');
    _notify();
  }

  /// Null returns to the default directory. Files already received stay put.
  Future<void> changeInbox(String? directoryPath) async {
    final target = directoryPath ?? await _storage.defaultInboxPath();
    inboxPath = (await _storage.useInbox(target)).path;
    await settings.saveInboxPath(directoryPath);
    _say('以后收到的文件会保存到 $inboxPath');
    _notify();
  }

  Future<void> changeCloseBehavior(CloseBehavior value) async {
    await settings.saveCloseBehavior(value);
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Pairing and discovery

  void regeneratePairCode() {
    pairCode = randomPairCode();
    _server.resetPairingGuard();
    _notify();
  }

  Future<void> addManualHost(String host) => _run(() async {
    final device = await _discovery.addManualHost(host);
    _say('已找到 ${device.name}');
  });

  Future<void> restartDiscovery() => _run(() async {
    await _discovery.restart();
    discoveryWarning = _discovery.warning;
    if (discoveryWarning == null) _say('已重新启动附近设备发现');
  });

  Future<void> pair(DeviceEndpoint peer, String code) async {
    if (!RegExp(r'^\d{4}$').hasMatch(code)) {
      throw const FormatException('请输入 4 位数字 code');
    }
    await _run(() async {
      final endpoint = _onlineEndpoint(peer.id) ?? peer;
      final result = await _client.pair(endpoint, identity, _server.port, code);
      if (result.peerId != peer.id) {
        throw const FormatException('设备身份与发现信息不一致');
      }
      await _pairStore.put(
        PairRecord(
          peerId: peer.id,
          peerName: result.peerName,
          peerPlatform: result.peerPlatform,
          lastHost: endpoint.host,
          lastPort: endpoint.port,
          outgoingToken: result.token,
          incomingTokenHash: _pairStore.get(peer.id)?.incomingTokenHash,
          supportsVerify: result.supportsVerify,
        ),
      );
      _discovery.rememberAddress(endpoint.host, endpoint.port);
      _say('已验证 ${result.peerName}，现在可以向它发送内容');
    });
  }

  Future<void> unpair(String peerId) async {
    await _pairStore.remove(peerId);
    _say('已解除配对');
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Sending to devices

  Future<void> sendText(DeviceEndpoint peer, String text) async {
    final content = _checkedText(text);
    final pair = _requirePair(peer.id);
    await _run(() async {
      final endpoint = _onlineEndpoint(peer.id) ?? peer;
      final verified = await _client.verifyPeer(
        peer: endpoint,
        pair: pair,
        local: identity,
      );
      if (verified && !pair.supportsVerify) await _markVerified(peer.id);
      await _client.sendText(
        peer: endpoint,
        pair: pair,
        local: identity,
        text: content,
      );
      await _addHistory(
        TransferItem(
          id: randomId(),
          kind: TransferKind.text,
          direction: TransferDirection.sent,
          peerId: peer.id,
          peerName: endpoint.name,
          createdAt: DateTime.now(),
          text: content,
        ),
      );
      _say('文字已发送到 ${endpoint.name}');
    });
  }

  /// Completes when the whole batch is done. Failed files stay visible in
  /// [transfers] with their reason and can be retried.
  Future<void> sendFiles(DeviceEndpoint peer, Iterable<String> paths) async =>
      _report(await _sender.send(peer, paths), peer.name);

  Future<void> retryTransfers(Iterable<TransferTask> tasks) async {
    final names = tasks.map((task) => task.peerName).toSet();
    _report(await _sender.retry(tasks), names.join('、'));
  }

  void _report(SendSummary summary, String target) {
    if (summary.failed > 0) {
      final reason = summary.error;
      _say(
        summary.sent == 0
            ? '发送失败：$reason'
            : '已发送 ${summary.sent} 个，${summary.failed} 个失败：$reason',
        isError: true,
      );
    } else if (summary.sent > 0) {
      _say('已发送 ${summary.sent} 个文件到 $target');
    }
  }

  // ---------------------------------------------------------------------------
  // Sharing with browsers

  String webPortalUrl(String address) => Uri(
    scheme: 'http',
    host: address,
    port: serverPort,
    path: '/',
    fragment: 'pair=$_webPairKey',
  ).toString();

  void regenerateWebPairing() {
    _webPairKey = randomToken();
    _server.revokeWebSessions();
    _say('已更新二维码，旧网页会话已退出');
  }

  Future<void> shareWebText(String text) async {
    final share = _server.shareWebText(_checkedText(text));
    await _addHistory(_historyItemFor(share));
    _say('文字已共享到局域网页面');
  }

  Future<void> shareWebFiles(Iterable<String> paths) => _run(() async {
    final batchId = randomId();
    var count = 0;
    for (final value in paths.toSet()) {
      final share = await _server.shareWebFile(File(value), batchId: batchId);
      await _addHistory(_historyItemFor(share));
      count++;
    }
    if (count > 0) _say('已共享 $count 个文件到局域网页面');
  });

  void clearWebShares() => _server.clearWebShares();

  TransferItem _historyItemFor(WebShareItem share) => TransferItem(
    id: share.id,
    kind: share.kind == WebShareKind.text
        ? TransferKind.text
        : TransferKind.file,
    direction: TransferDirection.sent,
    peerId: _webPeerId,
    peerName: _webPeerName,
    createdAt: share.createdAt,
    text: share.text,
    fileName: share.fileName,
    filePath: share.filePath,
    mimeType: share.mimeType,
    size: share.size,
    batchId: share.batchId,
  );

  // ---------------------------------------------------------------------------
  // History

  Future<void> clearHistory() async {
    await _history.clear();
    _say('记录已清空（接收的文件仍保留）');
    _notify();
  }

  Future<void> _addHistory(TransferItem item) async {
    final saved = _history.add(item);
    _notify();
    await saved;
  }

  // ---------------------------------------------------------------------------
  // Events from the services

  void _handleReceived(TransferItem item) {
    unawaited(
      _addHistory(item).then(
        (_) {},
        onError: (Object _) => _say('收到的内容未能写入历史记录', isError: true),
      ),
    );
    _say(
      item.kind == TransferKind.text
          ? '收到来自 ${item.peerName} 的文字'
          : '收到文件 ${item.fileName}',
    );
  }

  void _handlePairChanged() {
    _rememberPairedAddresses();
    _notify();
  }

  void _handlePairingLocked() {
    _say('有设备多次输错 code，配对已暂停 10 分钟。点击“换一个 code”可立即恢复', isError: true);
    _notify();
  }

  void _handleDevicesChanged(List<DeviceEndpoint> devices) {
    _onlineDevices = {for (final device in devices) device.id: device};
    for (final device in devices) {
      final pair = _pairStore.get(device.id);
      if (pair == null ||
          (pair.lastHost == device.host &&
              pair.lastPort == device.port &&
              pair.peerName == device.name)) {
        continue;
      }
      _discovery.rememberAddress(device.host, device.port);
      unawaited(
        _pairStore
            .put(
              pair.copyWith(
                peerName: device.name,
                peerPlatform: device.platform,
                lastHost: device.host,
                lastPort: device.port,
              ),
            )
            .catchError((Object _) {
              // Only a cached address; it is written again on the next change.
            }),
      );
    }
    _notify();
  }

  void _rememberPairedAddresses() {
    for (final pair in _pairStore.records) {
      _discovery.rememberAddress(pair.lastHost, pair.lastPort);
    }
  }

  // ---------------------------------------------------------------------------
  // Helpers

  DeviceEndpoint? _onlineEndpoint(String peerId) => _onlineDevices[peerId];

  PairRecord _requirePair(String peerId) {
    final pair = _pairStore.get(peerId);
    if (pair == null || !pair.canSend) {
      throw StateError('请先输入对方的 code 完成验证');
    }
    return pair;
  }

  Future<void> _markVerified(String peerId) =>
      _pairStore.update(peerId, (pair) => pair.copyWith(supportsVerify: true));

  String _checkedText(String text) {
    final normalized = text.trim();
    if (normalized.isEmpty) throw const FormatException('文字不能为空');
    if (normalized.length > NetworkConstants.maximumTextCharacters) {
      throw const FormatException('文字过长');
    }
    return normalized;
  }

  Future<void> _run(Future<void> Function() action) async {
    busy = true;
    _notify();
    try {
      await action();
    } finally {
      busy = false;
      _notify();
    }
  }

  void _say(String text, {bool isError = false}) {
    if (!_disposed) _messages.add(AppMessage(text, isError: isError));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Stops all network services. Safe to call more than once.
  Future<void> shutDown() async {
    _housekeepingTimer?.cancel();
    transfers.cancelAll();
    _client.close();
    await Future.wait([_discovery.stop(), _server.stop()]);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(shutDown());
    unawaited(_messages.close());
    transfers.dispose();
    super.dispose();
  }
}
