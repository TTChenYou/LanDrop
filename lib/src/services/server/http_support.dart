import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// An expected failure that is reported to the client as `{"error": code}`.
class RequestFailure implements Exception {
  const RequestFailure(this.statusCode, this.code);

  static const unauthorized = RequestFailure(
    HttpStatus.unauthorized,
    'unauthorized',
  );

  final int statusCode;
  final String code;

  @override
  String toString() => '$statusCode $code';
}

Future<void> sendJson(
  HttpRequest request,
  Map<String, Object?> body, {
  int statusCode = HttpStatus.ok,
}) async {
  final response = request.response;
  response.statusCode = statusCode;
  response.headers.contentType = ContentType.json;
  response.headers.set('cache-control', 'no-store');
  response.headers.set('x-content-type-options', 'nosniff');
  response.write(jsonEncode(body));
  await response.close();
}

Future<Map<String, Object?>> readJson(
  HttpRequest request, {
  required int maximumBytes,
}) async {
  final builder = BytesBuilder(copy: false);
  try {
    await for (final chunk in request.timeout(const Duration(seconds: 20))) {
      if (builder.length + chunk.length > maximumBytes) {
        throw const RequestFailure(
          HttpStatus.requestEntityTooLarge,
          'body_too_large',
        );
      }
      builder.add(chunk);
    }
  } on TimeoutException {
    throw const RequestFailure(HttpStatus.requestTimeout, 'request_timeout');
  }
  try {
    return Map<String, Object?>.from(
      jsonDecode(utf8.decode(builder.takeBytes())) as Map,
    );
  } on Object {
    throw const RequestFailure(HttpStatus.badRequest, 'invalid_json');
  }
}

String requiredString(
  Map<String, Object?> values,
  String key, {
  required int maximumLength,
}) {
  final value = values[key];
  if (value is! String || value.isEmpty || value.length > maximumLength) {
    throw RequestFailure(HttpStatus.badRequest, 'invalid_$key');
  }
  return value;
}

String? bearerToken(HttpRequest request) {
  final value = request.headers.value(HttpHeaders.authorizationHeader);
  if (value == null || !value.startsWith('Bearer ')) return null;
  return value.substring('Bearer '.length);
}

String remoteAddress(HttpRequest request) =>
    request.connectionInfo?.remoteAddress.address ?? 'unknown-address';

/// Blocks other web sites from driving this server through a user's browser.
///
/// Browsers attach `Origin` to every cross-site POST. Native LanDrop clients
/// never send it, and our own page always sends exactly this server's address.
void rejectForeignOrigin(HttpRequest request, {required bool browserAllowed}) {
  final origin = request.headers.value('origin');
  if (origin == null) return;
  final host = request.headers.value(HttpHeaders.hostHeader);
  if (browserAllowed && host != null && origin == 'http://$host') return;
  throw const RequestFailure(HttpStatus.forbidden, 'foreign_origin');
}
