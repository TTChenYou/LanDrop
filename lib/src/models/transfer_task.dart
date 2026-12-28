import '../utils/cancel_token.dart';
import 'transfer_item.dart';

enum TransferTaskState { queued, running, failed }

/// A file that is waiting, moving, or failed. Finished files live in history.
class TransferTask {
  TransferTask({
    required this.id,
    required this.direction,
    required this.peerId,
    required this.peerName,
    required this.fileName,
    required this.total,
    required this.batchId,
    this.filePath,
    this.state = TransferTaskState.queued,
  });

  final String id;
  final TransferDirection direction;
  final String peerId;
  final String peerName;
  final String fileName;
  final String? batchId;

  /// Source file for outgoing tasks, used to retry after a failure.
  final String? filePath;

  /// Total bytes, or a negative number when the sender did not announce it.
  int total;
  int transferred = 0;
  double bytesPerSecond = 0;
  TransferTaskState state;

  /// Why the task failed; phrased for the user when it is shown.
  Object? error;
  CancelToken cancelToken = CancelToken();

  bool get isActive => state != TransferTaskState.failed;
  bool get isOutgoing => direction == TransferDirection.sent;

  /// Between 0 and 1, or null while the size is unknown.
  double? get progress {
    if (total < 0) return null;
    if (total == 0) return state == TransferTaskState.running ? 1 : 0;
    return (transferred / total).clamp(0.0, 1.0);
  }

  Duration? get remaining {
    if (total < 0 || bytesPerSecond < 1) return null;
    final seconds = (total - transferred) / bytesPerSecond;
    return Duration(seconds: seconds.ceil().clamp(0, 359999));
  }
}
