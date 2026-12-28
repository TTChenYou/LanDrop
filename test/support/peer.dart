import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/models/device_endpoint.dart';
import 'package:lan_drop/src/models/local_identity.dart';
import 'package:lan_drop/src/models/pair_record.dart';
import 'package:lan_drop/src/models/transfer_item.dart';
import 'package:lan_drop/src/services/pair_store.dart';
import 'package:lan_drop/src/services/server/pairing_guard.dart';
import 'package:lan_drop/src/services/storage_service.dart';
import 'package:lan_drop/src/services/transfer_client.dart';
import 'package:lan_drop/src/services/transfer_server.dart';
import 'package:lan_drop/src/services/transfer_tracker.dart';

/// Call first in `main()`: these tests talk to the real embedded HTTP server,
/// while Flutter's test binding otherwise answers every request with 400.
void useRealNetwork() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  FlutterSecureStorage.setMockInitialValues({});
}

/// One LanDrop device with server, client and inbox on a free loopback port.
class TestPeer {
  TestPeer._(this.identity, this.root, this.server, this.client, this.pairs);

  static Future<TestPeer> start(
    String id, {
    String code = '1234',
    WebAssets webAssets = const {},
    PairingGuard? pairingGuard,
    Duration stallTimeout = const Duration(seconds: 5),
  }) async {
    final root = await Directory.systemTemp.createTemp('landrop-test-');
    final identity = LocalIdentity(id: id, name: 'Name $id', platform: 'test');
    final pairs = PairStore(const FlutterSecureStorage());
    late final TestPeer peer;
    final tracker = TransferTracker();
    final server = TransferServer(
      pairStore: pairs,
      storage: StorageService(
        inbox: await Directory('${root.path}/inbox').create(),
      ),
      tracker: tracker,
      identityProvider: () => identity,
      pairCodeProvider: () => code,
      webPairKeyProvider: () => 'qr-secret',
      webAssets: webAssets,
      ports: const [0],
      pairingGuard: pairingGuard,
      stallTimeout: stallTimeout,
    )..onTransferReceived = (item) => peer.received.add(item);
    peer = TestPeer._(
      identity,
      root,
      server,
      TransferClient(stallTimeout: stallTimeout),
      pairs,
    );
    peer.tracker = tracker;
    await server.start();
    addTearDown(peer._stop);
    return peer;
  }

  final LocalIdentity identity;
  final Directory root;
  final TransferServer server;
  final TransferClient client;
  final PairStore pairs;
  late final TransferTracker tracker;
  final List<TransferItem> received = [];

  Directory get inbox => Directory('${root.path}/inbox');

  DeviceEndpoint get endpoint => endpointAt(server.port);

  DeviceEndpoint endpointAt(int port) => DeviceEndpoint(
    id: identity.id,
    name: identity.name,
    platform: identity.platform,
    host: '127.0.0.1',
    port: port,
  );

  /// Enters [other]'s code on this device.
  Future<PairRecord> pairWith(TestPeer other, {String code = '1234'}) async {
    final result = await client.pair(
      other.endpoint,
      identity,
      server.port,
      code,
    );
    final record = PairRecord(
      peerId: result.peerId,
      peerName: result.peerName,
      peerPlatform: result.peerPlatform,
      lastHost: '127.0.0.1',
      lastPort: other.server.port,
      outgoingToken: result.token,
      supportsVerify: result.supportsVerify,
    );
    await pairs.put(record);
    return record;
  }

  Future<File> createFile(String name, {String? text, int? size}) async {
    final file = File('${root.path}/$name');
    if (text != null) return file.writeAsString(text);
    final handle = await file.open(mode: FileMode.write);
    await handle.truncate(size!);
    await handle.close();
    return file;
  }

  /// Names in the inbox, including hidden partial files.
  List<String> get inboxNames =>
      inbox.listSync().map((item) => item.uri.pathSegments.last).toList()
        ..sort();

  Future<void> _stop() async {
    client.close();
    await server.stop();
    tracker.dispose();
    await root.delete(recursive: true);
  }
}

/// A bare HTTP server that plays a slow, dead or malicious device.
Future<HttpServer> startFakePeer(
  FutureOr<void> Function(HttpRequest request) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    try {
      await handle(request);
    } on Object {
      // The tests break connections on purpose.
    }
  });
  addTearDown(() => server.close(force: true));
  return server;
}

Future<void> reply(
  HttpRequest request,
  Map<String, Object?> body, {
  int statusCode = 200,
}) async {
  request.response
    ..statusCode = statusCode
    ..write(jsonEncode(body));
  await request.response.close();
}

Future<void> waitUntil(bool Function() condition) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > const Duration(seconds: 8)) {
      fail('Condition was not met in time');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
