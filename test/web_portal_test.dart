import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/models/local_identity.dart';
import 'package:lan_drop/src/models/transfer_item.dart';
import 'package:lan_drop/src/services/pair_store.dart';
import 'package:lan_drop/src/services/storage_service.dart';
import 'package:lan_drop/src/services/transfer_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // These are loopback integration tests for the real embedded HTTP server.
  // Flutter's test binding otherwise replaces HttpClient with a fixed 400
  // response implementation.
  HttpOverrides.global = null;

  late TransferServer server;
  late HttpClient client;
  late Completer<TransferItem> received;
  late Directory inbox;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    final pairStore = PairStore(const FlutterSecureStorage());
    await pairStore.load();
    inbox = await Directory.systemTemp.createTemp('landrop-web-test-');
    received = Completer<TransferItem>();
    server = TransferServer(
      pairStore: pairStore,
      storage: StorageService(inbox: inbox),
      identityProvider: () => const LocalIdentity(
        id: 'computer-1',
        name: 'Office PC',
        platform: 'windows',
      ),
      pairCodeProvider: () => '1234',
      webPairKeyProvider: () => 'qr-secret',
    )..onTransferReceived = received.complete;
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
    await inbox.delete(recursive: true);
  });

  test('web page pairs with QR key and transfers text', () async {
    final pageRequest = await client.getUrl(_serverUri(server, '/'));
    final pageResponse = await pageRequest.close();
    final page = await utf8.decodeStream(pageResponse);
    expect(pageResponse.statusCode, HttpStatus.ok);
    expect(page, contains('近传 LanDrop'));
    expect(page, contains('/web/api/pair'));

    final pairJson = await _postJson(client, server.port, '/web/api/pair', {
      'key': 'qr-secret',
      'id': 'browser-1',
      'name': 'iPhone 浏览器',
    });
    final token = pairJson['token']! as String;
    expect(token, isNotEmpty);

    server.shareWebText('from computer');
    final itemsRequest = await client.getUrl(
      _serverUri(server, '/web/api/items'),
    );
    _authorize(itemsRequest, token);
    final itemsResponse = await itemsRequest.close();
    final items = await _readJson(itemsResponse);
    expect(itemsResponse.statusCode, HttpStatus.ok);
    expect(
      (items['items']! as List).single,
      containsPair('text', 'from computer'),
    );

    final textRequest = await client.postUrl(
      _serverUri(server, '/web/api/text'),
    );
    _authorize(textRequest, token);
    textRequest.headers.contentType = ContentType.json;
    textRequest.write(jsonEncode({'text': 'from phone'}));
    final textResponse = await textRequest.close();
    expect(textResponse.statusCode, HttpStatus.ok);
    await textResponse.drain<void>();

    final item = await received.future.timeout(const Duration(seconds: 2));
    expect(item.text, 'from phone');
    expect(item.peerName, 'iPhone 浏览器');
    expect(server.webClients.single.isOnline, isTrue);
  });

  test('invalid QR key is rejected', () async {
    final request = await client.postUrl(_serverUri(server, '/web/api/pair'));
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({'key': 'wrong-key', 'id': 'browser-2', 'name': 'Browser'}),
    );
    final response = await request.close();
    final json = await _readJson(response);
    expect(response.statusCode, HttpStatus.forbidden);
    expect(json['error'], 'invalid_qr');
  });

  test('browser uploads and downloads files', () async {
    final pairJson = await _postJson(client, server.port, '/web/api/pair', {
      'key': 'qr-secret',
      'id': 'browser-1',
      'name': 'iPhone 浏览器',
    });
    final token = pairJson['token']! as String;

    final upload = await client.postUrl(_serverUri(server, '/web/api/upload'));
    _authorize(upload, token);
    upload.headers.contentType = ContentType.text;
    upload.headers.set(
      'x-file-name-b64',
      base64UrlEncode(utf8.encode('手机资料.txt')),
    );
    upload.headers.set('x-transfer-batch-id', 'phone-batch-1');
    upload.add(utf8.encode('hello from phone'));
    final uploadResponse = await upload.close();
    expect(uploadResponse.statusCode, HttpStatus.ok);
    await uploadResponse.drain<void>();

    final receivedFile = await received.future.timeout(
      const Duration(seconds: 2),
    );
    expect(receivedFile.fileName, '手机资料.txt');
    expect(receivedFile.batchId, 'phone-batch-1');
    expect(
      await File(receivedFile.filePath!).readAsString(),
      'hello from phone',
    );

    final sharedFile = File('${inbox.path}${Platform.pathSeparator}电脑资料.txt');
    await sharedFile.writeAsString('hello from computer');
    final share = await server.shareWebFile(
      sharedFile,
      batchId: 'computer-batch-1',
    );
    final download = await client.getUrl(
      _serverUri(server, '/web/api/file/${share.id}'),
    );
    _authorize(download, token);
    final downloadResponse = await download.close();
    expect(downloadResponse.statusCode, HttpStatus.ok);
    expect(await utf8.decodeStream(downloadResponse), 'hello from computer');
  });
}

Future<Map<String, Object?>> _postJson(
  HttpClient client,
  int port,
  String path,
  Map<String, Object?> body,
) async {
  final request = await client.postUrl(
    Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path),
  );
  request.headers.contentType = ContentType.json;
  request.write(jsonEncode(body));
  return _readJson(await request.close());
}

Uri _serverUri(TransferServer server, String path) =>
    Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: path);

void _authorize(HttpClientRequest request, String token) {
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  request.headers.set('x-web-client-id', 'browser-1');
}

Future<Map<String, Object?>> _readJson(HttpClientResponse response) async {
  return Map<String, Object?>.from(
    jsonDecode(await utf8.decodeStream(response)) as Map,
  );
}
