import 'dart:async';
import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as path;

import '../models/device_endpoint.dart';
import '../models/local_identity.dart';
import '../models/pair_record.dart';
import '../models/transfer_item.dart';
import '../models/transfer_task.dart';
import '../utils/cancel_token.dart';
import '../utils/friendly_error.dart';
import '../utils/security.dart';
import 'network_constants.dart';
import 'transfer_client.dart';
import 'transfer_tracker.dart';

/// Result of one "send these files" action.
class SendSummary {
  const SendSummary({
    required this.sent,
    required this.failed,
    required this.cancelled,
    this.error,
  });

  final int sent;
  final int failed;
  final int cancelled;

  /// First failure, already phrased for the user.
  final String? error;
}

/// Queues outgoing files. Batches to one device run one after another, batches
/// to different devices run side by side.
class FileSender {
  FileSender({
    required TransferClient client,
    required TransferTracker tracker,
    required LocalIdentity Function() identity,
    required DeviceEndpoint? Function(String peerId) endpointFor,
    required PairRecord Function(String peerId) requirePair,
    required Future<void> Function(String peerId) onPeerVerified,
    required Future<void> Function(TransferItem item) onSent,
  }) : _client = client,
       _tracker = tracker,
       _identity = identity,
       _endpointFor = endpointFor,
       _requirePair = requirePair,
       _onPeerVerified = onPeerVerified,
       _onSent = onSent;

  final TransferClient _client;
  final TransferTracker _tracker;
  final LocalIdentity Function() _identity;
  final DeviceEndpoint? Function(String peerId) _endpointFor;
  final PairRecord Function(String peerId) _requirePair;
  final Future<void> Function(String peerId) _onPeerVerified;
  final Future<void> Function(TransferItem item) _onSent;
  final Map<String, Future<void>> _tails = {};

  Future<SendSummary> send(DeviceEndpoint peer, Iterable<String> paths) async {
    _requirePair(peer.id);
    final batchId = randomId();
    final tasks = <TransferTask>[];
    for (final filePath in paths.toSet()) {
      final task = _tracker.add(
        direction: TransferDirection.sent,
        peerId: peer.id,
        peerName: peer.name,
        fileName: path.basename(filePath),
        total: 0,
        batchId: batchId,
        filePath: filePath,
      );
      tasks.add(task);
    }
    return _enqueue(peer.id, tasks);
  }

  Future<SendSummary> retry(Iterable<TransferTask> tasks) async {
    final byPeer = <String, List<TransferTask>>{};
    for (final task in tasks) {
      if (!task.isOutgoing || task.state != TransferTaskState.failed) continue;
      _tracker.requeue(task);
      byPeer.putIfAbsent(task.peerId, () => []).add(task);
    }
    final results = await Future.wait(
      byPeer.entries.map((entry) => _enqueue(entry.key, entry.value)),
    );
    return SendSummary(
      sent: results.fold(0, (total, item) => total + item.sent),
      failed: results.fold(0, (total, item) => total + item.failed),
      cancelled: results.fold(0, (total, item) => total + item.cancelled),
      error: results.map((item) => item.error).nonNulls.firstOrNull,
    );
  }

  Future<SendSummary> _enqueue(String peerId, List<TransferTask> tasks) {
    final previous = _tails[peerId] ?? Future<void>.value();
    final result = previous.then((_) => _runBatch(peerId, tasks));
    final tail = result.then<void>((_) {}, onError: (_) {});
    _tails[peerId] = tail;
    unawaited(
      tail.whenComplete(() {
        if (identical(_tails[peerId], tail)) _tails.remove(peerId);
      }),
    );
    return result;
  }

  Future<SendSummary> _runBatch(String peerId, List<TransferTask> tasks) async {
    var sent = 0;
    var cancelled = 0;
    final errors = <String>[];

    void fail(TransferTask task, Object error) {
      final message = friendlyError(error);
      errors.add(message);
      _tracker.fail(task, message);
    }

    // Check the files first so that one missing file is reported on its own.
    final ready = <TransferTask>[];
    for (final task in tasks) {
      if (task.cancelToken.isCancelled) {
        cancelled++;
        continue;
      }
      try {
        task.total = await _checkedLength(task.filePath!);
        ready.add(task);
      } on Object catch (error) {
        fail(task, error);
      }
    }

    if (ready.isNotEmpty) {
      try {
        await _verify(
          peerId,
          ready.fold(0, (total, task) => total + task.total),
        );
      } on Object catch (error) {
        for (final task in ready) {
          task.cancelToken.isCancelled ? cancelled++ : fail(task, error);
        }
        ready.clear();
      }
    }

    Object? connectionError;
    for (final task in ready) {
      if (task.cancelToken.isCancelled) {
        cancelled++;
        _tracker.remove(task);
        continue;
      }
      if (connectionError != null) {
        fail(task, connectionError);
        continue;
      }
      try {
        await _sendOne(task);
        _tracker.remove(task);
        sent++;
      } on TransferCancelled {
        _tracker.remove(task);
        cancelled++;
      } on Object catch (error) {
        fail(task, error);
        if (isConnectionFailure(error)) connectionError = error;
      }
    }
    return SendSummary(
      sent: sent,
      failed: errors.length,
      cancelled: cancelled,
      error: errors.firstOrNull,
    );
  }

  Future<void> _sendOne(TransferTask task) async {
    final file = File(task.filePath!);
    final endpoint = _currentEndpoint(task.peerId);
    _tracker.start(task);
    await _client.sendFile(
      peer: endpoint,
      pair: _requirePair(task.peerId),
      local: _identity(),
      file: file,
      batchId: task.batchId!,
      cancelToken: task.cancelToken,
      onProgress: (sent, total) {
        task.total = total;
        _tracker.progress(task, sent);
      },
    );
    await _onSent(
      TransferItem(
        id: randomId(),
        kind: TransferKind.file,
        direction: TransferDirection.sent,
        peerId: task.peerId,
        peerName: endpoint.name,
        createdAt: DateTime.now(),
        fileName: task.fileName,
        filePath: file.path,
        mimeType: lookupMimeType(file.path),
        size: task.total,
        batchId: task.batchId,
      ),
    );
  }

  Future<void> _verify(String peerId, int bytes) async {
    final pair = _requirePair(peerId);
    final supported = await _client.verifyPeer(
      peer: _currentEndpoint(peerId),
      pair: pair,
      local: _identity(),
      bytes: bytes,
    );
    if (supported && !pair.supportsVerify) await _onPeerVerified(peerId);
  }

  /// The endpoint is looked up for every file: the system file picker can put a
  /// phone in the background long enough for the peer to change its address.
  DeviceEndpoint _currentEndpoint(String peerId) =>
      _endpointFor(peerId) ?? (throw StateError('设备不在线，请确认对方已打开 LanDrop'));

  Future<int> _checkedLength(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const FormatException('文件不存在或不是普通文件');
    }
    final length = await file.length();
    if (length > NetworkConstants.maximumFileBytes) {
      throw const FormatException('单个文件不能超过 4 GB');
    }
    return length;
  }
}
