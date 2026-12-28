import 'dart:async';
import 'dart:io';

import '../l10n/l10n.dart';
import '../services/transfer_client.dart';
import 'cancel_token.dart';
import 'user_error.dart';

/// Converts any failure into one sentence the user can act on.
String friendlyError(Object error, AppLocalizations l10n) {
  return switch (error) {
    UserError(:final message) => message(l10n),
    TransferException(:final code) => _transferMessage(code, l10n),
    PeerIdentityException() => l10n.errorPeerIdentity,
    TransferCancelled() => l10n.errorCancelled,
    TransferStalled() => l10n.errorStalled,
    TransferInterrupted() => l10n.errorInterrupted,
    TimeoutException() => l10n.errorTimeout,
    SocketException() || HttpException() => l10n.errorUnreachable,
    FileSystemException() => _fileMessage(error, l10n),
    FormatException(:final message) => message,
    _ => error.toString().replaceFirst('Exception: ', ''),
  };
}

/// Windows ERROR_HANDLE_DISK_FULL / ERROR_DISK_FULL and POSIX ENOSPC.
bool isDiskFull(FileSystemException error) {
  final code = error.osError?.errorCode;
  return Platform.isWindows ? code == 39 || code == 112 : code == 28;
}

/// Failures that affect every following file in the batch as well.
bool isConnectionFailure(Object error) {
  return switch (error) {
    SocketException() ||
    HttpException() ||
    TimeoutException() ||
    TransferStalled() ||
    TransferInterrupted() ||
    PeerIdentityException() => true,
    TransferException(:final code) =>
      code == 'unauthorized' || code == 'insufficient_storage',
    _ => false,
  };
}

String _transferMessage(String code, AppLocalizations l10n) {
  return switch (code) {
    'invalid_code' => l10n.errorWrongCode,
    'too_many_attempts' => l10n.errorTooManyAttempts,
    'pairing_locked' => l10n.errorPairingLocked,
    'invalid_qr' => l10n.errorQrExpired,
    'unauthorized' => l10n.errorUnauthorized,
    'address_mismatch' => l10n.errorAddressMismatch,
    'invalid_file_size' || 'file_too_large' => l10n.errorFileTooLarge,
    'incomplete_file' => l10n.errorInterrupted,
    'insufficient_storage' => l10n.errorPeerStorageFull,
    'self_pairing' => l10n.errorSelfPairing,
    _ => l10n.errorPeerCode(code),
  };
}

String _fileMessage(FileSystemException error, AppLocalizations l10n) {
  if (isDiskFull(error)) return l10n.errorDiskFull;
  if (error is PathNotFoundException) return l10n.errorPathNotFound;
  if (error is PathAccessException) return l10n.errorAccessDenied;
  return error.message;
}
