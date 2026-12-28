import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

String randomToken([int byteCount = 32]) {
  final random = Random.secure();
  final bytes = List<int>.generate(byteCount, (_) => random.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

String randomId() => randomToken(18);

String randomPairCode() =>
    Random.secure().nextInt(10000).toString().padLeft(4, '0');

String tokenHash(String token) => sha256.convert(utf8.encode(token)).toString();

/// Proves knowledge of a pairing token without putting the token on the wire.
///
/// Both ends know `SHA-256(token)`, which is used as the HMAC key. The address
/// the client dialled is part of the message, so a device that announces
/// somebody else's identity cannot simply relay the challenge to the real one.
String peerProof({
  required String tokenHash,
  required PeerProofRole role,
  required String nonce,
  required String address,
}) {
  final mac = Hmac(sha256, utf8.encode(tokenHash));
  final message = 'landrop-verify-v1\n${role.name}\n$nonce\n$address';
  return mac.convert(utf8.encode(message)).toString();
}

enum PeerProofRole { client, server }

bool constantTimeEquals(String left, String right) {
  if (left.length != right.length) return false;
  var difference = 0;
  for (var i = 0; i < left.length; i++) {
    difference |= left.codeUnitAt(i) ^ right.codeUnitAt(i);
  }
  return difference == 0;
}

/// Turns a name supplied by another device into a safe local file name.
///
/// [maximumBytes] bounds the UTF-8 length for file systems that count bytes
/// (ext4, APFS); NTFS counts UTF-16 units, which [maximumLength] covers.
String sanitizeFileName(
  String input, {
  int maximumLength = 180,
  int? maximumBytes,
}) {
  var leaf = '';
  for (final segment in input.split(RegExp(r'[/\\]'))) {
    if (segment.isNotEmpty) leaf = segment;
  }
  var value = leaf
      .replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'^\.+'), '')
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');
  final stem = value.split('.').first.toUpperCase();
  if (RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$').hasMatch(stem)) {
    value = '_$value';
  }
  value = _limitFileName(value, maximumLength, maximumBytes);
  return value.isEmpty ? 'received-file' : value;
}

String _limitFileName(String value, int maximumLength, int? maximumBytes) {
  bool fits(String candidate) =>
      candidate.length <= maximumLength &&
      (maximumBytes == null || utf8.encode(candidate).length <= maximumBytes);
  if (fits(value)) return value;

  final dot = value.lastIndexOf('.');
  final extension = dot > 0 && value.length - dot <= 20
      ? value.substring(dot)
      : '';
  // Work on runes so a cut never lands inside a surrogate pair.
  final stem = value
      .substring(0, value.length - extension.length)
      .runes
      .toList();
  while (stem.length > 1 && !fits('${String.fromCharCodes(stem)}$extension')) {
    stem.removeLast();
  }
  return '${String.fromCharCodes(stem).trimRight()}$extension';
}
