import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as path;

import '../models/device_endpoint.dart';
import '../models/local_identity.dart';
import '../models/pair_record.dart';
import '../utils/cancel_token.dart';
import '../utils/security.dart';
import '../utils/user_error.dart';
import 'network_constants.dart';

class PairResult {
  const PairResult({
    required this.token,
    required this.peerId,
    required this.peerName,
    required this.peerPlatform,
    required this.supportsVerify,
  });

  final String token;
  final String peerId;
  final String peerName;
  final String peerPlatform;

  /// False for devices running LanDrop 0.5 or older.
  final bool supportsVerify;
}

class TransferClient {
  TransferClient({
    this.stallTimeout = NetworkConstants.stallTimeout,
    this.responseTimeout = const Duration(seconds: 60),
  }) {
    _client.connectionTimeout = const Duration(seconds: 6);
    _client.idleTimeout = const Duration(seconds: 20);
  }

  /// Longest pause without progress before an upload is given up.
  final Duration stallTimeout;

  /// Time the receiver gets to store and confirm a file once it has all bytes.
  final Duration responseTimeout;

  final HttpClient _client = HttpClient();

  Future<PairResult> pair(
    DeviceEndpoint peer,
    LocalIdentity local,
    int localPort,
    String code,
  ) async {
    final json = await _postJson(peer, '/v1/pair', {
      'id': local.id,
      'name': local.name,
      'platform': local.platform,
      'port': localPort,
      'code': code,
    });
    return PairResult(
      token: json['token']! as String,
      peerId: json['id']! as String,
      peerName: json['name']! as String,
      peerPlatform: json['platform']! as String,
      supportsVerify: json['verify'] == true,
    );
  }

  /// Confirms that [peer] is the paired device before anything is sent to it.
  ///
  /// Discovery announcements are unauthenticated, so any machine on the network
  /// can claim a paired device's ID. Returns whether the peer supports this
  /// check. Once it has, an answer without it is treated as an impostor.
  Future<bool> verifyPeer({
    required DeviceEndpoint peer,
    required PairRecord pair,
    required LocalIdentity local,
    int bytes = 0,
  }) async {
    final hash = tokenHash(_requireToken(pair));
    final nonce = randomToken(24);
    String proofFor(PeerProofRole role) => peerProof(
      tokenHash: hash,
      role: role,
      nonce: nonce,
      address: peer.host,
    );
    final Map<String, Object?> json;
    try {
      json = await _postJson(
        peer,
        '/v1/verify',
        {
          'nonce': nonce,
          'address': peer.host,
          'proof': proofFor(PeerProofRole.client),
          'bytes': bytes,
        },
        headers: {'x-device-id': local.id},
      );
    } on TransferException catch (error) {
      if (error.statusCode != HttpStatus.notFound) rethrow;
      if (pair.supportsVerify) throw const PeerIdentityException();
      await _ping(peer, pair, local);
      return false;
    }
    final proof = json['proof'];
    if (proof is! String ||
        !constantTimeEquals(proof, proofFor(PeerProofRole.server))) {
      throw const PeerIdentityException();
    }
    return true;
  }

  Future<void> sendText({
    required DeviceEndpoint peer,
    required PairRecord pair,
    required LocalIdentity local,
    required String text,
  }) async {
    await _postJson(
      peer,
      '/v1/text',
      {'text': text},
      headers: _authHeaders(pair, local),
      timeout: const Duration(seconds: 30),
    );
  }

  /// Streams [file] to [peer].
  ///
  /// `addStream` applies back pressure: the file is read only as fast as the
  /// network accepts it, so memory use stays flat and progress is real.
  Future<void> sendFile({
    required DeviceEndpoint peer,
    required PairRecord pair,
    required LocalIdentity local,
    required File file,
    required String batchId,
    CancelToken? cancelToken,
    void Function(int sent, int total)? onProgress,
  }) async {
    cancelToken?.throwIfCancelled();
    final total = await file.length();
    final request = await _client.postUrl(_uri(peer, '/v1/file'));
    _authHeaders(pair, local).forEach(request.headers.set);
    request.contentLength = total;
    request.headers.set(
      'x-file-name-b64',
      base64UrlEncode(utf8.encode(path.basename(file.path))),
    );
    request.headers.set('x-transfer-batch-id', batchId);
    request.headers.contentType = ContentType.parse(
      lookupMimeType(file.path) ?? 'application/octet-stream',
    );

    // request.abort() makes every pending await below fail, whatever the
    // transfer is currently blocked on.
    Object? abortReason;
    void abort(Object reason) {
      abortReason ??= reason;
      request.abort(reason);
    }

    unawaited(
      cancelToken?.whenCancelled.then((_) => abort(const TransferCancelled())),
    );
    var stallTimer = Timer(stallTimeout, () => abort(const TransferStalled()));
    var sent = 0;
    try {
      await request.addStream(
        file.openRead().map((chunk) {
          sent += chunk.length;
          stallTimer.cancel();
          stallTimer = Timer(
            stallTimeout,
            () => abort(const TransferStalled()),
          );
          onProgress?.call(sent, total);
          return chunk;
        }),
      );
      stallTimer.cancel();
      stallTimer = Timer(responseTimeout, () => abort(const TransferStalled()));
      await _readResponse(await request.close());
    } on TransferException {
      rethrow;
    } on FileSystemException {
      request.abort();
      rethrow;
    } on Object catch (error) {
      if (abortReason != null) throw abortReason!;
      if (sent > 0 && error is IOException) throw const TransferInterrupted();
      rethrow;
    } finally {
      stallTimer.cancel();
    }
  }

  void close() => _client.close(force: true);

  Future<void> _ping(
    DeviceEndpoint peer,
    PairRecord pair,
    LocalIdentity local,
  ) async {
    final request = await _client.getUrl(_uri(peer, '/v1/ping'));
    _authHeaders(pair, local).forEach(request.headers.set);
    await _readResponse(
      await request.close().timeout(const Duration(seconds: 12)),
    );
  }

  Future<Map<String, Object?>> _postJson(
    DeviceEndpoint peer,
    String path,
    Map<String, Object?> body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final request = await _client.postUrl(_uri(peer, path));
    headers.forEach(request.headers.set);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
    return _readResponse(await request.close().timeout(timeout));
  }

  Uri _uri(DeviceEndpoint peer, String path) =>
      Uri(scheme: 'http', host: peer.host, port: peer.port, path: path);

  Map<String, String> _authHeaders(PairRecord pair, LocalIdentity local) => {
    HttpHeaders.authorizationHeader: 'Bearer ${_requireToken(pair)}',
    'x-device-id': local.id,
  };

  String _requireToken(PairRecord pair) =>
      pair.outgoingToken ?? (throw UserError((l10n) => l10n.errorNeedCode));

  Future<Map<String, Object?>> _readResponse(
    HttpClientResponse response,
  ) async {
    const maximumResponseBytes = 64 * 1024;
    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
      if (bytes.length > maximumResponseBytes) {
        throw UserError((l10n) => l10n.errorBadResponse);
      }
    }
    final succeeded = response.statusCode >= 200 && response.statusCode < 300;
    Map<String, Object?> json = {};
    if (bytes.isNotEmpty) {
      try {
        json = Map<String, Object?>.from(jsonDecode(utf8.decode(bytes)) as Map);
      } on Object {
        if (succeeded) throw UserError((l10n) => l10n.errorBadResponse);
      }
    }
    if (!succeeded) {
      final code = json['error'];
      throw TransferException(
        code is String ? code : 'HTTP ${response.statusCode}',
        response.statusCode,
      );
    }
    return json;
  }
}

/// The peer answered with an error code.
class TransferException implements Exception {
  const TransferException(this.code, this.statusCode);

  final String code;
  final int statusCode;

  @override
  String toString() => code;
}

/// No progress for too long, for example because the phone left the Wi-Fi.
class TransferStalled implements Exception {
  const TransferStalled();

  @override
  String toString() => 'transfer_stalled';
}

/// The connection dropped after content had already been sent.
class TransferInterrupted implements Exception {
  const TransferInterrupted();

  @override
  String toString() => 'transfer_interrupted';
}

/// The device at this address could not prove that it is the paired one.
class PeerIdentityException implements Exception {
  const PeerIdentityException();

  @override
  String toString() => 'peer_identity_mismatch';
}
