import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_drop/src/app_info.dart';
import 'package:lan_drop/src/services/transfer_server.dart';
import 'package:lan_drop/src/services/web_assets.dart';

import 'support/peer.dart';

void main() {
  useRealNetwork();

  late TestPeer computer;
  late TransferServer server;
  late HttpClient client;

  setUp(() async {
    computer = await TestPeer.start(
      'computer',
      webAssets: await loadWebAssets(rootBundle),
    );
    server = computer.server;
    client = HttpClient();
    addTearDown(() => client.close(force: true));
  });

  Future<String> pairBrowser() async {
    final json = await _postJson(client, server.port, '/web/api/pair', {
      'key': 'qr-secret',
      'id': 'browser-1',
      'name': 'iPhone 浏览器',
    });
    return json['token']! as String;
  }

  Future<HttpClientResponse> get(
    String path, {
    String? token,
    String? range,
  }) async {
    final request = await client.getUrl(_serverUri(server, path));
    if (token != null) _authorize(request, token);
    if (range != null) request.headers.set('range', range);
    return request.close();
  }

  test('serves the page with a strict content security policy', () async {
    final page = await get('/');
    expect(page.statusCode, HttpStatus.ok);
    expect(
      page.headers.value('content-security-policy'),
      allOf(contains("script-src 'self'"), isNot(contains('unsafe-inline'))),
    );
    final html = await utf8.decodeStream(page);
    expect(html, contains('LanDrop'));
    final links = RegExp('(?:src|href)="(/[^"]+)"').allMatches(html);
    expect(links.length, greaterThanOrEqualTo(5));
    for (final link in links) {
      final response = await get(link[1]!);
      expect(response.statusCode, HttpStatus.ok, reason: link[1]);
      await response.drain<void>();
    }
    final script = await utf8.decodeStream(await get('/web/app.js'));
    expect(script, contains('/web/api/pair'));
  });

  test('offers the Android app without pairing', () async {
    expect(await _readJson(await get('/web/api/android')), isEmpty);
    expect((await get('/web/LanDrop.apk')).statusCode, HttpStatus.notFound);

    server.androidApp = await computer.createFile(
      'LanDrop-Android.apk',
      text: '0123456789',
    );
    final offer = await _readJson(await get('/web/api/android'));
    expect(offer, {
      'url': '/web/LanDrop.apk',
      'version': appVersion,
      'size': 10,
    });
    final download = await get(offer['url']! as String);
    expect(download.statusCode, HttpStatus.ok);
    expect(
      download.headers.contentType?.mimeType,
      'application/vnd.android.package-archive',
    );
    expect(
      download.headers.value('content-disposition'),
      allOf(startsWith('attachment'), contains('LanDrop-$appVersion.apk')),
    );
    expect(await utf8.decodeStream(download), '0123456789');
    final rest = await get(offer['url']! as String, range: 'bytes=6-');
    expect(rest.statusCode, HttpStatus.partialContent);
    expect(await utf8.decodeStream(rest), '6789');
  });

  test('pairs with the QR key and transfers text both ways', () async {
    final token = await pairBrowser();
    server.shareWebText('from computer');
    final items = await _readJson(await get('/web/api/items', token: token));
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

    expect(computer.received.single.text, 'from phone');
    expect(computer.received.single.peerName, 'iPhone 浏览器');
    expect(server.webClients.single.isOnline, isTrue);
  });

  test('invalid QR key is rejected', () async {
    final json = await _postJson(client, server.port, '/web/api/pair', {
      'key': 'wrong-key',
      'id': 'browser-2',
      'name': 'Browser',
    });
    expect(json['error'], 'invalid_qr');
  });

  test('a new QR code ends existing sessions', () async {
    final token = await pairBrowser();
    server.revokeWebSessions();
    final response = await get('/web/api/items', token: token);
    expect(response.statusCode, HttpStatus.unauthorized);
  });

  test('browser uploads and downloads files', () async {
    final token = await pairBrowser();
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

    final receivedFile = computer.received.single;
    expect(receivedFile.fileName, '手机资料.txt');
    expect(receivedFile.batchId, 'phone-batch-1');
    expect(
      await File(receivedFile.filePath!).readAsString(),
      'hello from phone',
    );

    final share = await server.shareWebFile(
      await computer.createFile('电脑资料.txt', text: 'hello from computer'),
      batchId: 'computer-batch-1',
    );
    final download = await get('/web/api/file/${share.id}', token: token);
    expect(download.statusCode, HttpStatus.ok);
    expect(await utf8.decodeStream(download), 'hello from computer');
  });

  test('download links work without headers and can be resumed', () async {
    final token = await pairBrowser();
    final share = await server.shareWebFile(
      await computer.createFile('电脑资料.txt', text: '0123456789'),
      batchId: 'batch',
    );
    final request = await client.postUrl(_serverUri(server, '/web/api/ticket'));
    _authorize(request, token);
    request.write(jsonEncode({'id': share.id}));
    final url = (await _readJson(await request.close()))['url']! as String;

    final full = await get(url);
    expect(full.statusCode, HttpStatus.ok);
    expect(full.contentLength, 10);
    expect(full.headers.value('content-disposition'), startsWith('attachment'));
    expect(await utf8.decodeStream(full), '0123456789');

    final expected = {
      'bytes=4-': '456789',
      'bytes=2-4': '234',
      'bytes=-3': '789',
      'bytes=5-500': '56789',
    };
    for (final MapEntry(key: range, value: content) in expected.entries) {
      final part = await get(url, range: range);
      expect(part.statusCode, HttpStatus.partialContent, reason: range);
      expect(await utf8.decodeStream(part), content, reason: range);
    }
    expect(
      (await get(url, range: 'bytes=10-')).statusCode,
      HttpStatus.requestedRangeNotSatisfiable,
    );

    expect(
      (await get('/web/download/wrong')).statusCode,
      HttpStatus.unauthorized,
    );
    server.revokeWebSessions();
    expect((await get(url)).statusCode, HttpStatus.unauthorized);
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
