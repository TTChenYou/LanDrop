import 'dart:async';
import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as path;

import '../app_info.dart';
import '../models/local_identity.dart';
import '../models/pair_record.dart';
import '../models/transfer_item.dart';
import '../models/web_portal_models.dart';
import '../utils/friendly_error.dart';
import '../utils/security.dart';
import '../utils/user_error.dart';
import 'network_constants.dart';
import 'pair_store.dart';
import 'server/file_download.dart';
import 'server/file_receiver.dart';
import 'server/http_support.dart';
import 'server/pairing_guard.dart';
import 'server/web_session_store.dart';
import 'storage_service.dart';
import 'transfer_tracker.dart';

typedef IdentityProvider = LocalIdentity Function();
typedef PairCodeProvider = String Function();
typedef WebPairKeyProvider = String Function();

/// Static files of the browser page, keyed by request path.
typedef WebAssets = Map<String, WebAsset>;

class WebAsset {
  const WebAsset(this.contentType, this.content);

  final String contentType;
  final String content;
}

/// The embedded HTTP server.
///
/// `/v1/*` is the native device API, everything else belongs to the browser
/// page. This class owns routing and authentication; reading, writing and
/// session bookkeeping live in `server/`.
class TransferServer {
  TransferServer({
    required PairStore pairStore,
    required StorageService storage,
    required IdentityProvider identityProvider,
    required PairCodeProvider pairCodeProvider,
    required WebPairKeyProvider webPairKeyProvider,
    required TransferTracker tracker,
    this.webAssets = const {},
    this.ports = const [
      NetworkConstants.transferPort,
      ...NetworkConstants.fallbackTransferPorts,
    ],
    PairingGuard? pairingGuard,
    Duration stallTimeout = NetworkConstants.stallTimeout,
  }) : _pairStore = pairStore,
       _storage = storage,
       _identityProvider = identityProvider,
       _pairCodeProvider = pairCodeProvider,
       _webPairKeyProvider = webPairKeyProvider,
       _pairingGuard = pairingGuard ?? PairingGuard(),
       _receiver = FileReceiver(
         storage: storage,
         tracker: tracker,
         stallTimeout: stallTimeout,
       );

  static const _androidAppPath = '/web/LanDrop.apk';
  static const _maximumShares = 50;
  static const _maximumJsonBytes = 16 * 1024;
  static const _maximumTextBytes =
      NetworkConstants.maximumTextCharacters * 6 + 1024;

  final PairStore _pairStore;
  final StorageService _storage;
  final IdentityProvider _identityProvider;
  final PairCodeProvider _pairCodeProvider;
  final WebPairKeyProvider _webPairKeyProvider;
  final PairingGuard _pairingGuard;
  final FileReceiver _receiver;
  final WebSessionStore _web = WebSessionStore();
  final List<WebShareItem> _webShares = [];

  WebAssets webAssets;

  /// Offered to Android phones that open the browser page.
  File? androidApp;

  /// Candidate ports; the first free one wins.
  final List<int> ports;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _subscription;

  void Function(TransferItem item)? onTransferReceived;
  void Function()? onPairChanged;
  void Function()? onPairingLocked;
  void Function()? onWebClientsChanged;
  void Function()? onWebSharesChanged;

  int get port => _server?.port ?? 0;
  bool get isPairingLocked => _pairingGuard.isLocked;
  List<WebClientInfo> get webClients => _web.clients;
  List<WebShareItem> get webShares => List.unmodifiable(_webShares);

  Future<int> start() async {
    await stop();
    final server = await _bind();
    _server = server;
    _subscription = server.listen(
      (request) => unawaited(_handleRequest(request)),
      onError: (_) {},
    );
    return server.port;
  }

  Future<HttpServer> _bind() async {
    SocketException? lastError;
    for (final port in ports) {
      try {
        return await HttpServer.bind(InternetAddress.anyIPv4, port);
      } on SocketException catch (error) {
        lastError = error;
      }
    }
    final reason = lastError?.osError?.message;
    throw UserError(
      (l10n) => l10n.errorPortsBusy(
        ports.join(l10n.listSeparator),
        reason ?? l10n.unknownReason,
      ),
    );
  }

  Future<void> stop() async {
    await _subscription?.cancel();
    await _server?.close(force: true);
    _subscription = null;
    _server = null;
    _web.clear();
    _webShares.clear();
  }

  /// Call after the pairing code changed: earlier wrong guesses no longer count.
  void resetPairingGuard() => _pairingGuard.reset();

  // ---------------------------------------------------------------------------
  // Sharing with browsers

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
      throw PathNotFoundException(file.path, const OSError());
    }
    final size = await file.length();
    if (size > NetworkConstants.maximumFileBytes) {
      throw UserError((l10n) => l10n.errorFileTooLarge);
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
    _web.clear();
    onWebClientsChanged?.call();
  }

  void _addWebShare(WebShareItem item) {
    _webShares.insert(0, item);
    if (_webShares.length > _maximumShares) {
      _webShares.removeRange(_maximumShares, _webShares.length);
    }
    onWebSharesChanged?.call();
  }

  // ---------------------------------------------------------------------------
  // Routing

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      await _route(request);
    } on RequestFailure catch (error) {
      await _sendError(request, error.statusCode, error.code);
    } on Object {
      await _sendError(
        request,
        HttpStatus.internalServerError,
        'internal_error',
      );
    }
  }

  Future<void> _route(HttpRequest request) async {
    final route = request.uri.path;
    rejectForeignOrigin(request, browserAllowed: !route.startsWith('/v1/'));

    if (route.startsWith('/web/download/')) {
      if (request.method == 'GET' || request.method == 'HEAD') {
        return _handleTicketDownload(request);
      }
    }
    if (route.startsWith('/web/api/file/') && request.method == 'GET') {
      return _handleWebDownload(request);
    }
    return switch ('${request.method} $route') {
      'GET /v1/info' => _handleInfo(request),
      'GET /v1/ping' => _handlePing(request),
      'POST /v1/pair' => _handlePair(request),
      'POST /v1/verify' => _handleVerify(request),
      'POST /v1/text' => _handleText(request),
      'POST /v1/file' => _handleFile(request),
      'GET /' || 'GET /web' => _handleAsset(request, '/'),
      'GET /favicon.ico' => _handleFavicon(request),
      'GET /web/api/android' => _handleAndroidInfo(request),
      'GET $_androidAppPath' ||
      'HEAD $_androidAppPath' => _handleAndroidDownload(request),
      'POST /web/api/pair' => _handleWebPair(request),
      'GET /web/api/info' => _handleWebInfo(request),
      'GET /web/api/items' => _handleWebItems(request),
      'POST /web/api/text' => _handleWebText(request),
      'POST /web/api/upload' => _handleWebUpload(request),
      'POST /web/api/ticket' => _handleWebTicket(request),
      _ when webAssets.containsKey(route) && request.method == 'GET' =>
        _handleAsset(request, route),
      _ => throw const RequestFailure(HttpStatus.notFound, 'not_found'),
    };
  }

  Future<void> _sendError(HttpRequest request, int statusCode, String code) {
    return sendJson(request, {'error': code}, statusCode: statusCode).then(
      (_) {},
      onError: (Object _) {
        // The peer may have disconnected, or a download was already underway.
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Native device API

  Future<void> _handleInfo(HttpRequest request) {
    final identity = _identityProvider();
    return sendJson(request, {
      'signature': NetworkConstants.signature,
      'id': identity.id,
      'name': identity.name,
      'platform': identity.platform,
      'port': port,
      'web': true,
    });
  }

  Future<void> _handlePing(HttpRequest request) {
    _requirePeer(request);
    return sendJson(request, {'ok': true});
  }

  Future<void> _handlePair(HttpRequest request) async {
    final host = remoteAddress(request);
    if (_pairingGuard.isLocked) {
      throw const RequestFailure(HttpStatus.tooManyRequests, 'pairing_locked');
    }
    if (!_pairingGuard.allow(host)) {
      throw const RequestFailure(
        HttpStatus.tooManyRequests,
        'too_many_attempts',
      );
    }

    final body = await readJson(request, maximumBytes: _maximumJsonBytes);
    final peerId = requiredString(body, 'id', maximumLength: 128);
    final peerName = requiredString(body, 'name', maximumLength: 80);
    final peerPlatform = requiredString(body, 'platform', maximumLength: 32);
    final code = requiredString(body, 'code', maximumLength: 4);
    final peerPort = body['port'];
    if (peerPort is! int || peerPort < 1 || peerPort > 65535) {
      throw const RequestFailure(HttpStatus.badRequest, 'invalid_port');
    }
    final identity = _identityProvider();
    if (peerId == identity.id) {
      throw const RequestFailure(HttpStatus.badRequest, 'self_pairing');
    }
    if (!constantTimeEquals(code, _pairCodeProvider())) {
      if (_pairingGuard.recordFailure()) onPairingLocked?.call();
      throw const RequestFailure(HttpStatus.forbidden, 'invalid_code');
    }
    _pairingGuard.reset();

    final token = randomToken();
    final previous = _pairStore.get(peerId);
    await _pairStore.put(
      PairRecord(
        peerId: peerId,
        peerName: peerName,
        peerPlatform: peerPlatform,
        lastHost: host,
        lastPort: peerPort,
        outgoingToken: previous?.outgoingToken,
        incomingTokenHash: tokenHash(token),
        supportsVerify: previous?.supportsVerify ?? false,
      ),
    );
    onPairChanged?.call();

    await sendJson(request, {
      'token': token,
      'id': identity.id,
      'name': identity.name,
      'platform': identity.platform,
      'verify': true,
    });
  }

  /// Mutual check before a transfer; see [peerProof].
  ///
  /// The client learns that this really is the paired device, that its token is
  /// still valid and that the batch fits, all before sending content.
  Future<void> _handleVerify(HttpRequest request) async {
    final record = _pairStore.get(request.headers.value('x-device-id') ?? '');
    final expectedHash = record?.incomingTokenHash;
    final body = await readJson(request, maximumBytes: _maximumJsonBytes);
    final nonce = requiredString(body, 'nonce', maximumLength: 128);
    final address = requiredString(body, 'address', maximumLength: 255);
    final proof = requiredString(body, 'proof', maximumLength: 128);
    if (expectedHash == null || nonce.length < 16) {
      throw RequestFailure.unauthorized;
    }
    String proofFor(PeerProofRole role) => peerProof(
      tokenHash: expectedHash,
      role: role,
      nonce: nonce,
      address: address,
    );
    if (!constantTimeEquals(proof, proofFor(PeerProofRole.client))) {
      throw RequestFailure.unauthorized;
    }
    if (!await _isOwnAddress(address, request)) {
      throw const RequestFailure(HttpStatus.conflict, 'address_mismatch');
    }

    final bytes = body['bytes'];
    if (bytes is int && bytes > 0) await _ensureSpace(bytes);
    await sendJson(request, {
      'ok': true,
      'proof': proofFor(PeerProofRole.server),
    });
  }

  Future<bool> _isOwnAddress(String address, HttpRequest request) async {
    // Emulators and port forwards reach us through a loopback connection and
    // legitimately use an address this machine does not know.
    if (request.connectionInfo?.remoteAddress.isLoopback == true) return true;
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: true,
    );
    return interfaces
        .expand((interface) => interface.addresses)
        .any((own) => own.address == address);
  }

  Future<void> _ensureSpace(int bytes) async {
    try {
      await _storage.ensureSpace(bytes);
    } on FileSystemException catch (error) {
      if (!isDiskFull(error)) return;
      throw const RequestFailure(
        HttpStatus.insufficientStorage,
        'insufficient_storage',
      );
    }
  }

  Future<void> _handleText(HttpRequest request) async {
    final peer = _requirePeer(request);
    await _receiveText(request, peerId: peer.peerId, peerName: peer.peerName);
  }

  Future<void> _handleFile(HttpRequest request) async {
    final peer = _requirePeer(request);
    await _receiveFile(
      request,
      peerId: peer.peerId,
      peerName: peer.peerName,
      requireContentLength: true,
    );
  }

  PairRecord _requirePeer(HttpRequest request) {
    final token = bearerToken(request);
    final record = _pairStore.get(request.headers.value('x-device-id') ?? '');
    final expected = record?.incomingTokenHash;
    if (token == null ||
        record == null ||
        expected == null ||
        !constantTimeEquals(tokenHash(token), expected)) {
      throw RequestFailure.unauthorized;
    }
    return record;
  }

  // ---------------------------------------------------------------------------
  // Shared by both APIs

  Future<void> _receiveText(
    HttpRequest request, {
    required String peerId,
    required String peerName,
  }) async {
    final body = await readJson(request, maximumBytes: _maximumTextBytes);
    final item = TransferItem(
      id: randomId(),
      kind: TransferKind.text,
      direction: TransferDirection.received,
      peerId: peerId,
      peerName: peerName,
      createdAt: DateTime.now(),
      text: requiredString(
        body,
        'text',
        maximumLength: NetworkConstants.maximumTextCharacters,
      ),
    );
    onTransferReceived?.call(item);
    await sendJson(request, {'ok': true, 'id': item.id});
  }

  Future<void> _receiveFile(
    HttpRequest request, {
    required String peerId,
    required String peerName,
    required bool requireContentLength,
  }) async {
    final item = await _receiver.receive(
      request,
      peerId: peerId,
      peerName: peerName,
      requireContentLength: requireContentLength,
    );
    onTransferReceived?.call(item);
    await sendJson(request, {
      'ok': true,
      'id': item.id,
      'fileName': item.fileName,
    });
  }

  // ---------------------------------------------------------------------------
  // Browser page and API

  Future<void> _handleAsset(HttpRequest request, String key) async {
    final asset = webAssets[key];
    if (asset == null) {
      throw const RequestFailure(HttpStatus.notFound, 'not_found');
    }
    final response = request.response;
    response.headers.contentType = ContentType.parse(asset.contentType);
    response.headers.set('cache-control', 'no-store');
    response.headers.set('x-content-type-options', 'nosniff');
    response.headers.set('referrer-policy', 'no-referrer');
    response.headers.set(
      'content-security-policy',
      "default-src 'none'; style-src 'self'; script-src 'self'; "
          "connect-src 'self'; img-src 'self' blob: data:; "
          "base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
    );
    response.write(asset.content);
    await response.close();
  }

  Future<void> _handleFavicon(HttpRequest request) {
    request.response.statusCode = HttpStatus.noContent;
    return request.response.close();
  }

  /// Needs no pairing: the app is not a secret, and a phone should be able to
  /// install it even when its QR code has expired.
  Future<void> _handleAndroidInfo(HttpRequest request) async {
    final app = androidApp;
    return sendJson(request, {
      if (app != null && await app.exists()) ...{
        'url': _androidAppPath,
        'version': appVersion,
        'size': await app.length(),
      },
    });
  }

  Future<void> _handleAndroidDownload(HttpRequest request) async {
    final app = androidApp;
    if (app == null || !await app.exists()) {
      throw const RequestFailure(HttpStatus.notFound, 'file_not_found');
    }
    return sendFileDownload(
      request,
      file: app,
      fileName: 'LanDrop-$appVersion.apk',
      mimeType: 'application/vnd.android.package-archive',
    );
  }

  Future<void> _handleWebPair(HttpRequest request) async {
    final host = remoteAddress(request);
    if (!_pairingGuard.allow('web:$host')) {
      throw const RequestFailure(
        HttpStatus.tooManyRequests,
        'too_many_attempts',
      );
    }
    final body = await readJson(request, maximumBytes: _maximumJsonBytes);
    final key = requiredString(body, 'key', maximumLength: 128);
    final id = requiredString(body, 'id', maximumLength: 128);
    final name = requiredString(body, 'name', maximumLength: 80);
    if (!constantTimeEquals(key, _webPairKeyProvider())) {
      throw const RequestFailure(HttpStatus.forbidden, 'invalid_qr');
    }
    final token = _web.open(id: id, name: name, host: host);
    onWebClientsChanged?.call();
    await sendJson(request, {
      'ok': true,
      'token': token,
      'name': _identityProvider().name,
    });
  }

  Future<void> _handleWebInfo(HttpRequest request) {
    _requireWebSession(request);
    final identity = _identityProvider();
    return sendJson(request, {
      'signature': NetworkConstants.signature,
      'name': identity.name,
      'platform': identity.platform,
    });
  }

  Future<void> _handleWebItems(HttpRequest request) {
    _requireWebSession(request);
    return sendJson(request, {
      'items': _webShares.map((item) => item.toPublicJson()).toList(),
    });
  }

  Future<void> _handleWebText(HttpRequest request) {
    final session = _requireWebSession(request);
    return _receiveText(
      request,
      peerId: 'web:${session.id}',
      peerName: session.name,
    );
  }

  Future<void> _handleWebUpload(HttpRequest request) {
    final session = _requireWebSession(request);
    return _receiveFile(
      request,
      peerId: 'web:${session.id}',
      peerName: session.name,
      requireContentLength: false,
    );
  }

  Future<void> _handleWebTicket(HttpRequest request) async {
    _requireWebSession(request);
    final body = await readJson(request, maximumBytes: _maximumJsonBytes);
    final share = _fileShare(requiredString(body, 'id', maximumLength: 128));
    await sendJson(request, {
      'url': '/web/download/${_web.issueTicket(share.id)}',
    });
  }

  Future<void> _handleWebDownload(HttpRequest request) {
    _requireWebSession(request);
    return _sendShare(request, _fileShare(request.uri.pathSegments.last));
  }

  Future<void> _handleTicketDownload(HttpRequest request) {
    final id = _web.shareIdForTicket(request.uri.pathSegments.last);
    if (id == null) throw RequestFailure.unauthorized;
    return _sendShare(request, _fileShare(id));
  }

  WebShareItem _fileShare(String id) {
    for (final item in _webShares) {
      if (item.id == id && item.kind == WebShareKind.file) return item;
    }
    throw const RequestFailure(HttpStatus.notFound, 'file_not_found');
  }

  Future<void> _sendShare(HttpRequest request, WebShareItem share) async {
    final file = File(share.filePath!);
    if (!await file.exists()) {
      throw const RequestFailure(HttpStatus.notFound, 'file_not_found');
    }
    await sendFileDownload(
      request,
      file: file,
      fileName: share.fileName!,
      mimeType: share.mimeType ?? 'application/octet-stream',
    );
  }

  WebSession _requireWebSession(HttpRequest request) {
    final token = bearerToken(request);
    final clientId = request.headers.value('x-web-client-id');
    final session = token == null || clientId == null
        ? null
        : _web.find(token: token, clientId: clientId);
    if (session == null) throw RequestFailure.unauthorized;
    if (_web.touch(session, remoteAddress(request))) {
      onWebClientsChanged?.call();
    }
    return session;
  }
}
