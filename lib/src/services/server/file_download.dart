import 'dart:io';

import 'http_support.dart';

/// Serves a local file as a download, including single `Range` requests so
/// browsers can resume after a dropped connection.
Future<void> sendFileDownload(
  HttpRequest request, {
  required File file,
  required String fileName,
  required String mimeType,
}) async {
  final length = await file.length();
  final range = _parseRange(request.headers.value('range'), length);
  final response = request.response;
  response.headers.contentType = ContentType.parse(mimeType);
  response.headers.set('accept-ranges', 'bytes');
  response.headers.set('cache-control', 'no-store');
  response.headers.set('x-content-type-options', 'nosniff');
  response.headers.set('referrer-policy', 'no-referrer');
  response.headers.set(
    'content-disposition',
    "attachment; filename*=UTF-8''${Uri.encodeComponent(fileName)}",
  );

  final (start, end) = range ?? (0, length);
  if (range != null) {
    response.statusCode = HttpStatus.partialContent;
    response.headers.set('content-range', 'bytes $start-${end - 1}/$length');
  }
  response.contentLength = end - start;
  if (request.method != 'HEAD' && end > start) {
    await response.addStream(file.openRead(start, end));
  }
  await response.close();
}

/// Returns `[start, end)`, or null to send the whole file.
(int, int)? _parseRange(String? header, int length) {
  if (header == null) return null;
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
  if (match == null) return null;
  final first = int.tryParse(match.group(1)!);
  final last = int.tryParse(match.group(2)!);
  if (first == null && last == null) return null;

  final start = first ?? (length - last!).clamp(0, length);
  final end = first == null || last == null || last >= length
      ? length
      : last + 1;
  if (start >= length || end <= start) {
    throw const RequestFailure(
      HttpStatus.requestedRangeNotSatisfiable,
      'invalid_range',
    );
  }
  return (start, end);
}
