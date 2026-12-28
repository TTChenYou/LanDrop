import 'dart:async';

/// Lets the UI stop a transfer that is already running.
class CancelToken {
  final Completer<void> _completer = Completer<void>();

  bool get isCancelled => _completer.isCompleted;

  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (!_completer.isCompleted) _completer.complete();
  }

  void throwIfCancelled() {
    if (isCancelled) throw const TransferCancelled();
  }
}

class TransferCancelled implements Exception {
  const TransferCancelled();

  @override
  String toString() => 'transfer_cancelled';
}
