import 'dart:convert';
import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as path;

import '../models/device_endpoint.dart';
import '../models/local_identity.dart';
import '../models/pair_record.dart';

class PairResult {
  const PairResult({
    required this.token,
    required this.peerId,
    required this.peerName,
    required this.peerPlatform,
  });

  final String token;
  final String peerId;
  final String peerName;
  final String peerPlatform;
}

class TransferClient {
  TransferClient() {
    _client.connectionTimeout = const Duration(seconds: 6);
    _client.idleTimeout = const Duration(seconds: 20);
  }

  final HttpClient _client = HttpClient();

  Future<PairResult> pair(
    DeviceEndpoint peer,
    LocalIdentity local,
    int localPort,
    String code,
  ) async {
    final request = await _client.postUrl(_uri(peer, '/v1/pair'));
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'id': local.id,
        'name': local.name,
        'platform': local.platform,
        'port': localPort,
        'code': code,
      }),
    );
    final response = await request.close().timeout(const Duration(seconds: 12));
    final json = await _readResponse(response);
    return PairResult(
      token: json['token']! as String,
      peerId: json['id']! as String,
      peerName: json['name']! as String,
      peerPlatform: json['platform']! as String,
    );
  }

  Future<void> sendText({
    required DeviceEndpoint peer,
    required PairRecord pair,
    required LocalIdentity local,
    required String text,
  }) async {
    final request = await _client.postUrl(_uri(peer, '/v1/text'));
    _authorize(request, pair, local);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'text': text}));
    final response = await request.close().timeout(const Duration(seconds: 20));
    await _readResponse(response);
  }

  Future<void> sendFile({
    required DeviceEndpoint peer,
    required PairRecord pair,
    required LocalIdentity local,
    required File file,
    required String batchId,
    void Function(int sent, int total)? onProgress,
  }) async {
    final total = await file.length();
    final request = await _client.postUrl(_uri(peer, '/v1/file'));
    _authorize(request, pair, local);
    request.contentLength = total;
    final fileName = path.basename(file.path);
    request.headers.set(
      'x-file-name-b64',
      base64UrlEncode(utf8.encode(fileName)),
    );
    request.headers.set('x-transfer-batch-id', batchId);
    request.headers.contentType = ContentType.parse(
      lookupMimeType(file.path) ?? 'application/octet-stream',
    );

    var sent = 0;
    await for (final chunk in file.openRead()) {
      request.add(chunk);
      sent += chunk.length;
      onProgress?.call(sent, total);
    }
    final response = await request.close().timeout(const Duration(seconds: 30));
    await _readResponse(response);
  }

  void close() => _client.close(force: true);

  Uri _uri(DeviceEndpoint peer, String path) {
    return Uri(scheme: 'http', host: peer.host, port: peer.port, path: path);
  }

  void _authorize(
    HttpClientRequest request,
    PairRecord pair,
    LocalIdentity local,
  ) {
    final token = pair.outgoingToken;
    if (token == null) throw StateError('尚未验证对方设备');
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.headers.set('x-device-id', local.id);
  }

  Future<Map<String, Object?>> _readResponse(
    HttpClientResponse response,
  ) async {
    const maximumResponseBytes = 64 * 1024;
    var length = 0;
    final bytes = <int>[];
    await for (final chunk in response) {
      length += chunk.length;
      if (length > maximumResponseBytes) {
        throw const FormatException('设备返回的数据过大');
      }
      bytes.addAll(chunk);
    }
    final body = utf8.decode(bytes);
    Map<String, Object?> json = {};
    if (body.isNotEmpty) {
      try {
        json = Map<String, Object?>.from(jsonDecode(body) as Map);
      } on Object {
        if (response.statusCode >= 200 && response.statusCode < 300) {
          throw const FormatException('设备返回了无法识别的数据');
        }
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = json['error'] as String? ?? 'HTTP ${response.statusCode}';
      throw TransferException(code, response.statusCode);
    }
    return json;
  }
}

class TransferException implements Exception {
  const TransferException(this.code, this.statusCode);

  final String code;
  final int statusCode;

  @override
  String toString() => code;
}
