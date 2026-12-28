import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as path;

import '../../models/transfer_item.dart';
import '../../models/transfer_task.dart';
import '../../utils/cancel_token.dart';
import '../../utils/friendly_error.dart';
import '../../utils/security.dart';
import '../network_constants.dart';
import '../storage_service.dart';
import '../transfer_tracker.dart';
import 'http_support.dart';

/// Streams one request body to disk, for both native peers and browsers.
class FileReceiver {
  FileReceiver({
    required StorageService storage,
    required TransferTracker tracker,
    this.stallTimeout = NetworkConstants.stallTimeout,
  }) : _storage = storage,
       _tracker = tracker;

  final StorageService _storage;
  final TransferTracker _tracker;
  final Duration stallTimeout;

  Future<TransferItem> receive(
    HttpRequest request, {
    required String peerId,
    required String peerName,
    required bool requireContentLength,
  }) async {
    final expected = request.contentLength;
    if ((requireContentLength && expected < 0) ||
        expected > NetworkConstants.maximumFileBytes) {
      throw const RequestFailure(
        HttpStatus.requestEntityTooLarge,
        'invalid_file_size',
      );
    }
    final batchId = request.headers.value('x-transfer-batch-id');
    if (batchId != null && (batchId.isEmpty || batchId.length > 128)) {
      throw const RequestFailure(HttpStatus.badRequest, 'invalid_batch_id');
    }

    final IncomingFile incoming;
    try {
      incoming = await _storage.createIncoming(
        _fileName(request),
        expectedBytes: expected,
      );
    } on FileSystemException catch (error) {
      throw _storageFailure(error);
    }

    final task = _tracker.add(
      direction: TransferDirection.received,
      peerId: peerId,
      peerName: peerName,
      fileName: incoming.fileName,
      total: expected,
      batchId: batchId,
    );
    _tracker.start(task);
    try {
      final written = await _copyBody(request, incoming, task);
      if (expected >= 0 && written != expected) {
        throw const RequestFailure(HttpStatus.badRequest, 'incomplete_file');
      }
      final file = await incoming.commit();
      return TransferItem(
        id: randomId(),
        kind: TransferKind.file,
        direction: TransferDirection.received,
        peerId: peerId,
        peerName: peerName,
        createdAt: DateTime.now(),
        fileName: path.basename(file.path),
        filePath: file.path,
        mimeType:
            request.headers.contentType?.mimeType ??
            lookupMimeType(file.path) ??
            'application/octet-stream',
        size: written,
        batchId: batchId,
      );
    } on Object catch (error) {
      await incoming.discard();
      if (error is FileSystemException) throw _storageFailure(error);
      rethrow;
    } finally {
      _tracker.remove(task);
    }
  }

  Future<int> _copyBody(
    HttpRequest request,
    IncomingFile incoming,
    TransferTask task,
  ) async {
    var written = 0;
    // Awaiting each write pauses the socket, so a slow disk slows the sender
    // down instead of filling this device's memory.
    final chunks = StreamIterator(request.timeout(stallTimeout));
    // Cancelling the iterator also completes a pending moveNext() with false.
    unawaited(task.cancelToken.whenCancelled.then((_) => chunks.cancel()));
    try {
      while (await chunks.moveNext()) {
        written += chunks.current.length;
        if (written > NetworkConstants.maximumFileBytes) {
          throw const RequestFailure(
            HttpStatus.requestEntityTooLarge,
            'file_too_large',
          );
        }
        await incoming.write(chunks.current);
        _tracker.progress(task, written);
      }
      task.cancelToken.throwIfCancelled();
      return written;
    } on TimeoutException {
      throw const RequestFailure(HttpStatus.requestTimeout, 'incomplete_file');
    } on FileSystemException {
      rethrow;
    } on IOException {
      // The sender disconnected before the last byte.
      throw const RequestFailure(HttpStatus.badRequest, 'incomplete_file');
    } on TransferCancelled {
      throw const RequestFailure(HttpStatus.conflict, 'cancelled_by_receiver');
    } finally {
      unawaited(chunks.cancel());
    }
  }

  String _fileName(HttpRequest request) {
    final encoded = request.headers.value('x-file-name-b64');
    if (encoded == null || encoded.length > 1024) {
      throw const RequestFailure(HttpStatus.badRequest, 'missing_file_name');
    }
    try {
      return utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
    } on Object {
      throw const RequestFailure(HttpStatus.badRequest, 'invalid_file_name');
    }
  }

  RequestFailure _storageFailure(FileSystemException error) {
    return isDiskFull(error)
        ? const RequestFailure(
            HttpStatus.insufficientStorage,
            'insufficient_storage',
          )
        : const RequestFailure(
            HttpStatus.internalServerError,
            'storage_unavailable',
          );
  }
}
