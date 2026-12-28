import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/app.dart';
import 'package:lan_drop/src/controller/lan_drop_controller.dart';
import 'package:lan_drop/src/models/device_endpoint.dart';
import 'package:lan_drop/src/models/local_identity.dart';
import 'package:lan_drop/src/models/pair_record.dart';
import 'package:lan_drop/src/models/transfer_item.dart';
import 'package:lan_drop/src/models/transfer_task.dart';
import 'package:lan_drop/src/screens/home_screen.dart';
import 'package:lan_drop/src/services/discovery_service.dart';
import 'package:lan_drop/src/services/history_store.dart';
import 'package:lan_drop/src/services/local_network.dart';
import 'package:lan_drop/src/services/pair_store.dart';
import 'package:lan_drop/src/services/storage_service.dart';
import 'package:lan_drop/src/utils/user_error.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A running app with devices, history and transfers in every state, but
/// without any network discovery.
Future<LanDropController> startDemoController(WidgetTester tester) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  FlutterSecureStorage.setMockInitialValues({});
  final controller = (await tester.runAsync(() async {
    final root = await Directory.systemTemp.createTemp('landrop-ui-');
    addTearDown(() => root.delete(recursive: true));
    final pairs = PairStore(const FlutterSecureStorage());
    await pairs.put(_pair('laptop', 'windows', outgoing: true, incoming: true));
    await pairs.put(_pair('phone', 'android', outgoing: true));
    final history = HistoryStore(directory: root);
    for (final item in _history(root)) {
      await history.add(item);
    }
    final controller = LanDropController(
      preferences: SharedPreferencesAsync(),
      storage: StorageService(
        inbox: await Directory('${root.path}/i').create(),
      ),
      history: history,
      discovery: _DemoDiscovery(),
      serverPorts: const [0],
    );
    await controller.initialize();
    return controller;
  }))!;
  expect(controller.startupError, isNull);
  controller
    ..pairCode = '4827'
    ..localAddresses = const [
      LocalAddress(address: '192.168.1.51', interfaceName: 'Ethernet'),
      LocalAddress(address: '10.0.0.7', interfaceName: 'Wi-Fi'),
    ];
  _addTransfers(controller);
  return controller;
}

/// Unlike `setSurfaceSize` this also reaches `MediaQuery`.
void setWindowSize(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

Widget demoApp(LanDropController controller, {Key? key}) => LocalizedApp(
  controller: controller,
  home: HomeScreen(key: key, controller: controller),
);

PairRecord _pair(
  String id,
  String platform, {
  bool outgoing = false,
  bool incoming = false,
}) => PairRecord(
  peerId: id,
  peerName: _names[id]!,
  peerPlatform: platform,
  lastHost: '192.168.1.${id.length}0',
  lastPort: 40442,
  outgoingToken: outgoing ? 'token' : null,
  incomingTokenHash: incoming ? 'hash' : null,
);

const _names = {
  'laptop': 'DESKTOP-7QK2M · 会议室的笔记本',
  'phone': 'Pixel 9',
  'pad': 'iPad',
};

class _DemoDiscovery extends DiscoveryService {
  @override
  Future<void> start(LocalIdentity identity, int httpPort) async {
    warnings = [(l10n) => l10n.discoverySearchFailed('NsdError')];
    onDevicesChanged?.call([
      for (final (id, platform) in const [
        ('laptop', 'windows'),
        ('pad', 'ios'),
      ])
        DeviceEndpoint(
          id: id,
          name: _names[id]!,
          platform: platform,
          host: '192.168.1.${id.length}0',
          port: 40442,
        ),
    ]);
  }

  @override
  void rememberAddress(String host, int port) {}

  @override
  void updateLocalAddresses(Iterable<LocalAddress> addresses) {}

  @override
  void refreshNow() {}
}

List<TransferItem> _history(Directory root) {
  final now = DateTime(2026, 7, 29, 10, 5);
  TransferItem file(
    String peer,
    String name,
    int minutes, {
    TransferDirection direction = TransferDirection.received,
  }) => TransferItem(
    id: '$peer-$name',
    kind: TransferKind.file,
    direction: direction,
    peerId: peer,
    peerName: _names[peer] ?? 'LAN page',
    createdAt: now.subtract(Duration(minutes: minutes)),
    fileName: name,
    filePath: '${root.path}/$name',
    size: 48 * 1024 * 1024,
    batchId: '$peer-$minutes',
  );
  return [
    file(
      TransferItem.sharedWithBrowsersId,
      'slides.pdf',
      90,
      direction: TransferDirection.sent,
    ),
    for (var batch = 12; batch > 0; batch--)
      file('laptop', 'report-$batch.docx', batch * 5),
    for (var index = 0; index < 4; index++) file('phone', 'IMG_$index.jpg', 3),
    TransferItem(
      id: 'text',
      kind: TransferKind.text,
      direction: TransferDirection.received,
      peerId: 'phone',
      peerName: _names['phone']!,
      createdAt: now,
      text: 'https://example.com/a/long/link?with=parameters',
    ),
  ];
}

void _addTransfers(LanDropController controller) {
  const megabyte = 1024 * 1024;
  final tracker = controller.transfers;
  TransferTask add(String name, {String? from}) => tracker.add(
    direction: from == null
        ? TransferDirection.sent
        : TransferDirection.received,
    peerId: from ?? 'laptop',
    peerName: _names[from ?? 'laptop']!,
    fileName: name,
    total: 700 * megabyte,
  );

  final outgoing = add('holiday-2026-with-a-rather-long-name.mp4');
  tracker.start(outgoing);
  outgoing
    ..transferred = 260 * megabyte
    ..bytesPerSecond = 3.5 * megabyte;
  final incoming = add('scan.pdf', from: 'phone');
  tracker.start(incoming);
  incoming.transferred = 520 * megabyte;
  for (final name in ['old.zip', 'older.zip']) {
    tracker.fail(add(name), UserError((l10n) => l10n.errorPeerOffline));
  }
  for (var index = 0; index < 5; index++) {
    add('photo-$index.jpg');
  }
}
