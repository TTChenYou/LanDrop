import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as path;

import '../models/local_identity.dart';
import '../models/pair_record.dart';
import '../models/transfer_item.dart';
import '../models/web_portal_models.dart';
import '../utils/security.dart';
import 'network_constants.dart';
import 'pair_store.dart';
import 'storage_service.dart';
import 'web_portal_page.dart';

typedef IdentityProvider = LocalIdentity Function();
typedef PairCodeProvider = String Function();
typedef WebPairKeyProvider = String Function();

class TransferServer {
  TransferServer({
    required PairStore pairStore,
    required StorageService storage,
    required IdentityProvider identityProvider,
    required PairCodeProvider pairCodeProvider,
    required WebPairKeyProvider webPairKeyProvider,
  }) : _pairStore = pairStore,
       _storage = storage,
       _identityProvider = identityProvider,
       _pairCodeProvider = pairCodeProvider,
       _webPairKeyProvider = webPairKeyProvider;

  final PairStore _pairStore;
  final StorageService _storage;
  final IdentityProvider _identityProvider;
  final PairCodeProvider _pairCodeProvider;
  final WebPairKeyProvider _webPairKeyProvider;
  final Map<String, List<DateTime>> _pairAttempts = {};
  final Map<String, _WebSession> _webSessions = {};
  final List<WebShareItem> _webShares = [];

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _subscription;

  void Function(TransferItem item)? onTransferReceived;
  void Function()? onPairChanged;
  void Function()? onWebClientsChanged;
  void Function()? onWebSharesChanged;

  int get port => _server?.port ?? 0;

  List<WebClientInfo> get webClients {
    _pruneWebSessions();
    final latest = <String, WebClientInfo>{};
    for (final session in _webSessions.values) {
      final item = WebClientInfo(
        id: session.id,
        name: session.name,
        host: session.host,
        lastSeen: session.lastSeen,
      );
      final previous = latest[item.id];
      if (previous == null || item.lastSeen.isAfter(previous.lastSeen)) {
        latest[item.id] = item;
      }
    }
    return latest.values.toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
  }

  List<WebShareItem> get webShares => List.unmodifiable(_webShares);

  Future<int> start() async {
    await stop();
    _server = await HttpServer.bind(
      InternetAddress.anyIPv4,
      NetworkConstants.transferPort,
      shared: false,
    );
    _subscription = _server!.listen(
      (request) => unawaited(_handleRequest(request)),
      onError: (_) {},
    );
    return _server!.port;
  }

  Future<void> stop() async {
    await _subscription?.cancel();
    await _server?.close(force: true);
    _subscription = null;
    _server = null;
    _webSessions.clear();
    _webShares.clear();
  }

  WebShareItem shareWebText(String text) {
    final item = WebShareItem(
      id: randomId(),
      kind: WebShareKind.text,
      createdAt: DateTime.now(),
      text: text,
    );
    _addWebShare(item);
    return item;
  }

  Future<WebShareItem> shareWebFile(
    File file, {
    required String batchId,
  }) async {
    if (!await file.exists()) {
      throw FileSystemException('文件不存在', file.path);
    }
    final size = await file.length();
    if (size > NetworkConstants.maximumFileBytes) {
      throw const FormatException('单个文件不能超过 4 GB');
    }
    final item = WebShareItem(
      id: randomId(),
      kind: WebShareKind.file,
      createdAt: DateTime.now(),
      fileName: path.basename(file.path),
      filePath: file.path,
      mimeType: lookupMimeType(file.path) ?? 'application/octet-stream',
      size: size,
      batchId: batchId,
    );
    _addWebShare(item);
    return item;
  }

  void clearWebShares() {
    _webShares.clear();
    onWebSharesChanged?.call();
  }

  void revokeWebSessions() {
    _webSessions.clear();
    onWebClientsChanged?.call();
  }

  void _addWebShare(WebShareItem item) {
    _webShares.insert(0, item);
    if (_webShares.length > 50) {
      _webShares.removeRange(50, _webShares.length);
    }
    onWebSharesChanged?.call();
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final path = request.uri.path;
      if (request.method == 'GET' && (path == '/' || path == '/web')) {
        await _handleWebPage(request);
      } else if (request.method == 'GET' && path == '/favicon.ico') {
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
      } else if (request.method == 'POST' && path == '/web/api/pair') {
        await _handleWebPair(request);
      } else if (request.method == 'GET' && path == '/web/api/info') {
        await _handleWebInfo(request);
      } else if (request.method == 'GET' && path == '/web/api/items') {
        await _handleWebItems(request);
      } else if (request.method == 'POST' && path == '/web/api/text') {
        await _handleWebText(request);
      } else if (request.method == 'POST' && path == '/web/api/upload') {
        await _handleWebUpload(request);
      } else if (request.method == 'GET' && path.startsWith('/web/api/file/')) {
        await _handleWebDownload(request);
      } else if (request.method == 'GET' && path == '/v1/info') {
        await _handleInfo(request);
      } else if (request.method == 'POST' && path == '/v1/pair') {
        await _handlePair(request);
      } else if (request.method == 'POST' && path == '/v1/text') {
        await _handleText(request);
      } else if (request.method == 'POST' && path == '/v1/file') {
        await _handleFile(request);
      } else if (request.method == 'GET' && path == '/v1/ping') {
        final peer = _authenticate(request);
        if (peer == null) {
          await _jsonResponse(request, HttpStatus.unauthorized, {
            'error': 'unauthorized',
          });
        } else {
          await _jsonResponse(request, HttpStatus.ok, {'ok': true});
        }
      } else {
        await _jsonResponse(request, HttpStatus.notFound, {
          'error': 'not_found',
        });
      }
    } on _RequestFailure catch (error) {
      await _safeJsonResponse(request, error.statusCode, {
        'error': error.message,
      });
    } on Object {
      await _safeJsonResponse(request, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  Future<void> _handleWebPage(HttpRequest request) async {
    final response = request.response;
    response.statusCode = HttpStatus.ok;
    response.headers.contentType = ContentType.html;
    response.headers.set('cache-control', 'no-store');
    response.headers.set('x-content-type-options', 'nosniff');
    response.headers.set('referrer-policy', 'no-referrer');
    response.headers.set(
      'content-security-policy',
      "default-src 'self'; style-src 'unsafe-inline'; "
          "script-src 'unsafe-inline'; connect-src 'self'; "
          "img-src 'self' blob: data:",
    );
    response.write(webPortalPage);
    await response.close();
  }

  Future<void> _handleWebPair(HttpRequest request) async {
    final host =
        request.connectionInfo?.remoteAddress.address ?? 'unknown-address';
    if (!_allowPairAttempt('web:$host')) {
      throw const _RequestFailure(
        HttpStatus.tooManyRequests,
        'too_many_attempts',
      );
    }
    final body = await _readJson(request, maximumBytes: 16 * 1024);
    final key = _requiredString(body, 'key', maximumLength: 128);
    final id = _requiredString(body, 'id', maximumLength: 128);
    final name = _requiredString(body, 'name', maximumLength: 80);
    if (!constantTimeEquals(key, _webPairKeyProvider())) {
      throw const _RequestFailure(HttpStatus.forbidden, 'invalid_qr');
    }

    _pruneWebSessions();
    if (_webSessions.length >= 16) {
      final oldest = _webSessions.entries.reduce(
        (left, right) =>
            left.value.lastSeen.isBefore(right.value.lastSeen) ? left : right,
      );
      _webSessions.remove(oldest.key);
    }

    final token = randomToken();
    _webSessions[tokenHash(token)] = _WebSession(
      id: id,
      name: name,
      host: host,
      lastSeen: DateTime.now(),
    );
    onWebClientsChanged?.call();
    await _jsonResponse(request, HttpStatus.ok, {
      'ok': true,
      'token': token,
      'name': _identityProvider().name,
    });
  }

  Future<void> _handleWebInfo(HttpRequest request) async {
    _requireWebSession(request);
    final identity = _identityProvider();
    await _jsonResponse(request, HttpStatus.ok, {
      'signature': NetworkConstants.signature,
      'name': identity.name,
      'platform': identity.platform,
    });
  }

  Future<void> _handleWebItems(HttpRequest request) async {
    _requireWebSession(request);
    await _jsonResponse(request, HttpStatus.ok, {
      'items': _webShares.map((item) => item.toPublicJson()).toList(),
    });
  }

  Future<void> _handleWebText(HttpRequest request) async {
    final session = _requireWebSession(request);
    final body = await _readJson(
      request,
      maximumBytes: NetworkConstants.maximumTextCharacters * 6 + 1024,
    );
    final text = _requiredString(
      body,
      'text',
      maximumLength: NetworkConstants.maximumTextCharacters,
    );
    final item = TransferItem(
      id: randomId(),
      kind: TransferKind.text,
      direction: TransferDirection.received,
      peerId: 'web:${session.id}',
      peerName: session.name,
      createdAt: DateTime.now(),
      text: text,
    );
    onTransferReceived?.call(item);
    await _jsonResponse(request, HttpStatus.ok, {'ok': true, 'id': item.id});
  }

  Future<void> _handleWebUpload(HttpRequest request) async {
    final session = _requireWebSession(request);
    final item = await _receiveFile(
      request,
      peerId: 'web:${session.id}',
      peerName: session.name,
      requireContentLength: false,
    );
    onTransferReceived?.call(item);
    await _jsonResponse(request, HttpStatus.ok, {
      'ok': true,
      'id': item.id,
      'fileName': item.fileName,
    });
  }

  Future<void> _handleWebDownload(HttpRequest request) async {
    _requireWebSession(request);
    final id = request.uri.pathSegments.last;
    WebShareItem? item;
    for (final candidate in _webShares) {
      if (candidate.id == id) {
        item = candidate;
        break;
      }
    }
    if (item == null ||
        item.kind != WebShareKind.file ||
        item.filePath == null) {
      throw const _RequestFailure(HttpStatus.notFound, 'file_not_found');
    }
    final file = File(item.filePath!);
    if (!await file.exists()) {
      throw const _RequestFailure(HttpStatus.notFound, 'file_not_found');
    }

    final response = request.response;
    response.statusCode = HttpStatus.ok;
    response.headers.contentType = ContentType.parse(
      item.mimeType ?? 'application/octet-stream',
    );
    response.contentLength = await file.length();
    response.headers.set('cache-control', 'no-store');
    response.headers.set(
      'content-disposition',
      "attachment; filename*=UTF-8''${Uri.encodeComponent(item.fileName!)}",
    );
    await response.addStream(file.openRead());
    await response.close();
  }

  Future<void> _handleInfo(HttpRequest request) async {
    final identity = _identityProvider();
    await _jsonResponse(request, HttpStatus.ok, {
      'signature': NetworkConstants.signature,
      'id': identity.id,
      'name': identity.name,
      'platform': identity.platform,
      'port': port,
      'web': true,
    });
  }

  Future<void> _handlePair(HttpRequest request) async {
    final host =
        request.connectionInfo?.remoteAddress.address ?? 'unknown-address';
    if (!_allowPairAttempt(host)) {
      throw const _RequestFailure(
        HttpStatus.tooManyRequests,
        'too_many_attempts',
      );
    }

    final body = await _readJson(request, maximumBytes: 16 * 1024);
    final peerId = _requiredString(body, 'id', maximumLength: 128);
    final peerName = _requiredString(body, 'name', maximumLength: 80);
    final peerPlatform = _requiredString(body, 'platform', maximumLength: 32);
    final code = _requiredString(body, 'code', maximumLength: 4);
    final peerPort = (body['port'] as num?)?.toInt() ?? 0;
    if (peerPort < 1 || peerPort > 65535) {
      throw const _RequestFailure(HttpStatus.badRequest, 'invalid_port');
    }
    if (peerId == _identityProvider().id) {
      throw const _RequestFailure(HttpStatus.badRequest, 'self_pairing');
    }
    if (!constantTimeEquals(code, _pairCodeProvider())) {
      throw const _RequestFailure(HttpStatus.forbidden, 'invalid_code');
    }

    final token = randomToken();
    final previous = _pairStore.get(peerId);
    final updated = PairRecord(
      peerId: peerId,
      peerName: peerName,
      peerPlatform: peerPlatform,
      lastHost: host,
      lastPort: peerPort,
      outgoingToken: previous?.outgoingToken,
      incomingTokenHash: tokenHash(token),
    );
    await _pairStore.put(updated);
    onPairChanged?.call();

    final identity = _identityProvider();
    await _jsonResponse(request, HttpStatus.ok, {
      'token': token,
      'id': identity.id,
      'name': identity.name,
      'platform': identity.platform,
    });
  }

  Future<void> _handleText(HttpRequest request) async {
    final peer = _authenticate(request);
    if (peer == null) {
      throw const _RequestFailure(HttpStatus.unauthorized, 'unauthorized');
    }
    final body = await _readJson(
      request,
      maximumBytes: NetworkConstants.maximumTextCharacters * 6 + 1024,
    );
    final text = _requiredString(
      body,
      'text',
      maximumLength: NetworkConstants.maximumTextCharacters,
    );
    final item = TransferItem(
      id: randomId(),
      kind: TransferKind.text,
      direction: TransferDirection.received,
      peerId: peer.peerId,
      peerName: peer.peerName,
      createdAt: DateTime.now(),
      text: text,
    );
    onTransferReceived?.call(item);
    await _jsonResponse(request, HttpStatus.ok, {'ok': true, 'id': item.id});
  }

  Future<void> _handleFile(HttpRequest request) async {
    final peer = _authenticate(request);
    if (peer == null) {
      throw const _RequestFailure(HttpStatus.unauthorized, 'unauthorized');
    }
    final item = await _receiveFile(
      request,
      peerId: peer.peerId,
      peerName: peer.peerName,
      requireContentLength: true,
    );
    onTransferReceived?.call(item);
    await _jsonResponse(request, HttpStatus.ok, {
      'ok': true,
      'id': item.id,
      'fileName': item.fileName,
    });
  }

  Future<TransferItem> _receiveFile(
    HttpRequest request, {
    required String peerId,
    required String peerName,
    required bool requireContentLength,
  }) async {
    final contentLength = request.contentLength;
    if ((requireContentLength && contentLength < 0) ||
        contentLength > NetworkConstants.maximumFileBytes) {
      throw const _RequestFailure(
        HttpStatus.requestEntityTooLarge,
        'invalid_file_size',
      );
    }
    final encodedName = request.headers.value('x-file-name-b64');
    if (encodedName == null || encodedName.length > 1024) {
      throw const _RequestFailure(HttpStatus.badRequest, 'missing_file_name');
    }
    final batchId = request.headers.value('x-transfer-batch-id');
    if (batchId != null && (batchId.isEmpty || batchId.length > 128)) {
      throw const _RequestFailure(HttpStatus.badRequest, 'invalid_batch_id');
    }

    String fileName;
    try {
      fileName = utf8.decode(
        base64Url.decode(base64Url.normalize(encodedName)),
      );
    } on Object {
      throw const _RequestFailure(HttpStatus.badRequest, 'invalid_file_name');
    }

    final output = await _storage.createUniqueFile(fileName);
    var written = 0;
    final sink = output.openWrite();
    try {
      await for (final chunk in request) {
        written += chunk.length;
        if (written > NetworkConstants.maximumFileBytes) {
          throw const _RequestFailure(
            HttpStatus.requestEntityTooLarge,
            'file_too_large',
          );
        }
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
    } on Object {
      try {
        await sink.close();
      } on Object {
        // The stream may already be closed after a filesystem failure.
      }
      if (await output.exists()) await output.delete();
      rethrow;
    }

    if (contentLength >= 0 && written != contentLength) {
      if (await output.exists()) await output.delete();
      throw const _RequestFailure(HttpStatus.badRequest, 'incomplete_file');
    }

    return TransferItem(
      id: randomId(),
      kind: TransferKind.file,
      direction: TransferDirection.received,
      peerId: peerId,
      peerName: peerName,
      createdAt: DateTime.now(),
      fileName: output.uri.pathSegments.last,
      filePath: output.path,
      mimeType:
          request.headers.contentType?.mimeType ??
          lookupMimeType(output.path) ??
          'application/octet-stream',
      size: written,
      batchId: batchId,
    );
  }

  PairRecord? _authenticate(HttpRequest request) {
    final peerId = request.headers.value('x-device-id');
    final authorization = request.headers.value(
      HttpHeaders.authorizationHeader,
    );
    if (peerId == null ||
        authorization == null ||
        !authorization.startsWith('Bearer ')) {
      return null;
    }
    final record = _pairStore.get(peerId);
    final expected = record?.incomingTokenHash;
    if (record == null || expected == null) return null;
    final actual = tokenHash(authorization.substring(7));
    return constantTimeEquals(actual, expected) ? record : null;
  }

  _WebSession _requireWebSession(HttpRequest request) {
    final authorization = request.headers.value(
      HttpHeaders.authorizationHeader,
    );
    if (authorization == null || !authorization.startsWith('Bearer ')) {
      throw const _RequestFailure(HttpStatus.unauthorized, 'unauthorized');
    }
    final hash = tokenHash(authorization.substring(7));
    final session = _webSessions[hash];
    final clientId = request.headers.value('x-web-client-id');
    if (session == null || clientId == null || clientId != session.id) {
      throw const _RequestFailure(HttpStatus.unauthorized, 'unauthorized');
    }
    session
      ..host = request.connectionInfo?.remoteAddress.address ?? session.host
      ..lastSeen = DateTime.now();
    onWebClientsChanged?.call();
    return session;
  }

  void _pruneWebSessions() {
    final cutoff = DateTime.now().subtract(const Duration(hours: 12));
    _webSessions.removeWhere((_, session) => session.lastSeen.isBefore(cutoff));
  }

  bool _allowPairAttempt(String key) {
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(minutes: 1));
    final attempts = _pairAttempts.putIfAbsent(key, () => []);
    attempts.removeWhere((time) => time.isBefore(cutoff));
    if (attempts.length >= 6) return false;
    attempts.add(now);
    return true;
  }

  Future<Map<String, Object?>> _readJson(
    HttpRequest request, {
    required int maximumBytes,
  }) async {
    var length = 0;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request) {
      length += chunk.length;
      if (length > maximumBytes) {
        throw const _RequestFailure(
          HttpStatus.requestEntityTooLarge,
          'body_too_large',
        );
      }
      builder.add(chunk);
    }
    try {
      return Map<String, Object?>.from(
        jsonDecode(utf8.decode(builder.takeBytes())) as Map,
      );
    } on Object {
      throw const _RequestFailure(HttpStatus.badRequest, 'invalid_json');
    }
  }

  String _requiredString(
    Map<String, Object?> values,
    String key, {
    required int maximumLength,
  }) {
    final value = values[key];
    if (value is! String || value.isEmpty || value.length > maximumLength) {
      throw _RequestFailure(HttpStatus.badRequest, 'invalid_$key');
    }
    return value;
  }

  Future<void> _jsonResponse(
    HttpRequest request,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    final response = request.response;
    response.headers.contentType ??= ContentType.json;
    response.statusCode = statusCode;
    response.headers.set('cache-control', 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }

  Future<void> _safeJsonResponse(
    HttpRequest request,
    int statusCode,
    Map<String, Object?> body,
  ) async {
    try {
      await _jsonResponse(request, statusCode, body);
    } on Object {
      // The peer may have disconnected before an error could be returned.
    }
  }
}

class _WebSession {
  _WebSession({
    required this.id,
    required this.name,
    required this.host,
    required this.lastSeen,
  });

  final String id;
  final String name;
  String host;
  DateTime lastSeen;
}

class _RequestFailure implements Exception {
  const _RequestFailure(this.statusCode, this.message);

  final int statusCode;
  final String message;
}
