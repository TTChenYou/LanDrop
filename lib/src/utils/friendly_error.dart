import 'dart:async';
import 'dart:io';

import '../services/transfer_client.dart';
import 'cancel_token.dart';

/// Converts any failure into one sentence the user can act on.
String friendlyError(Object error) {
  return switch (error) {
    TransferException(:final code) => _transferMessage(code),
    PeerIdentityException() => '无法确认对方身份，已停止发送。请在“设备”页重新输入对方的 code',
    TransferCancelled() => '传输已取消',
    TransferStalled() => '传输中断：对方长时间没有响应',
    TransferInterrupted() => '传输中断：对方已断开或取消了接收',
    ServerStartException(:final message) => message,
    TimeoutException() => '连接超时，请确认对方设备在线',
    SocketException() || HttpException() => '无法连接设备，请确认两端在同一局域网且防火墙已放行',
    FormatException(:final message) => message,
    FileSystemException() => _fileMessage(error),
    StateError(:final message) => message,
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

String _transferMessage(String code) {
  return switch (code) {
    'invalid_code' => 'code 不正确',
    'too_many_attempts' => '尝试次数过多，请一分钟后再试',
    'pairing_locked' => '对方因多次输错已暂停配对，请在对方设备上点击“换一个 code”',
    'invalid_qr' => '二维码已经失效，请重新扫描',
    'unauthorized' => '认证已失效，请重新输入对方的 code',
    'address_mismatch' => '这个地址不属于对方设备，已停止发送',
    'invalid_file_size' || 'file_too_large' => '文件过大',
    'incomplete_file' => '文件传输中断',
    'insufficient_storage' => '对方设备存储空间不足',
    'self_pairing' => '不能与本机配对',
    _ => '对方设备返回错误：$code',
  };
}

String _fileMessage(FileSystemException error) {
  if (isDiskFull(error)) return '本机存储空间不足';
  if (error is PathNotFoundException) return '找不到文件或目录';
  if (error is PathAccessException) return '没有权限访问这个文件或目录';
  return error.message;
}

/// The embedded server could not start; carries a ready-to-show message.
class ServerStartException implements Exception {
  const ServerStartException(this.message);

  final String message;

  @override
  String toString() => message;
}
