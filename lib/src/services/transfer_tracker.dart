import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/transfer_item.dart';
import '../models/transfer_task.dart';
import '../utils/cancel_token.dart';
import '../utils/security.dart';

/// Live state of every running transfer in both directions.
///
/// It is separate from the main controller on purpose: a transfer reports
/// progress hundreds of times per second, and only the progress widgets should
/// rebuild for that. Progress notifications are also rate limited here.
class TransferTracker extends ChangeNotifier {
  TransferTracker({this.notifyInterval = const Duration(milliseconds: 120)});

  static const _speedWindow = Duration(milliseconds: 500);

  final Duration notifyInterval;
  final List<TransferTask> _tasks = [];
  final Map<String, _SpeedSample> _samples = {};
  Timer? _notifyTimer;
  bool _disposed = false;

  List<TransferTask> get tasks => List.unmodifiable(_tasks);
  List<TransferTask> get active =>
      _tasks.where((task) => task.isActive).toList(growable: false);
  bool get hasActive => _tasks.any((task) => task.isActive);

  TransferTask add({
    required TransferDirection direction,
    required String peerId,
    required String peerName,
    required String fileName,
    required int total,
    String? batchId,
    String? filePath,
  }) {
    final task = TransferTask(
      id: randomId(),
      direction: direction,
      peerId: peerId,
      peerName: peerName,
      fileName: fileName,
      total: total,
      batchId: batchId,
      filePath: filePath,
    );
    _tasks.add(task);
    _notifyNow();
    return task;
  }

  void start(TransferTask task) {
    task
      ..state = TransferTaskState.running
      ..transferred = 0
      ..bytesPerSecond = 0
      ..error = null;
    _samples[task.id] = _SpeedSample();
    _notifyNow();
  }

  void progress(TransferTask task, int transferred) {
    task.transferred = transferred;
    final sample = _samples[task.id];
    if (sample != null && sample.watch.elapsed >= _speedWindow) {
      final seconds = sample.watch.elapsedMicroseconds / 1000000;
      final current = (transferred - sample.bytes) / seconds;
      task.bytesPerSecond = task.bytesPerSecond == 0
          ? current
          : task.bytesPerSecond * 0.6 + current * 0.4;
      sample
        ..bytes = transferred
        ..watch.reset();
    }
    _notifyTimer ??= Timer(notifyInterval, _notifyNow);
  }

  void fail(TransferTask task, String message) {
    task
      ..state = TransferTaskState.failed
      ..error = message
      ..bytesPerSecond = 0;
    _samples.remove(task.id);
    _notifyNow();
  }

  /// Puts a failed task back in line with a fresh cancel token.
  void requeue(TransferTask task) {
    task
      ..state = TransferTaskState.queued
      ..error = null
      ..transferred = 0
      ..cancelToken = CancelToken();
    _notifyNow();
  }

  /// Finished, cancelled or dismissed tasks simply leave the list.
  void remove(TransferTask task) {
    _samples.remove(task.id);
    if (_tasks.remove(task)) _notifyNow();
  }

  void cancel(TransferTask task) {
    task.cancelToken.cancel();
    if (task.state != TransferTaskState.running) remove(task);
  }

  void cancelAll() {
    for (final task in _tasks.toList()) {
      cancel(task);
    }
  }

  void _notifyNow() {
    _notifyTimer?.cancel();
    _notifyTimer = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _notifyTimer?.cancel();
    super.dispose();
  }
}

class _SpeedSample {
  final Stopwatch watch = Stopwatch()..start();
  int bytes = 0;
}
