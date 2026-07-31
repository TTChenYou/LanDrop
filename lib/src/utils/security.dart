import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

String randomToken([int byteCount = 32]) {
  final random = Random.secure();
  final bytes = List<int>.generate(byteCount, (_) => random.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

String randomId() => randomToken(18);

String randomPairCode() {
  final value = 1000 + Random.secure().nextInt(9000);
  return value.toString();
}

String tokenHash(String token) => sha256.convert(utf8.encode(token)).toString();

bool constantTimeEquals(String left, String right) {
  if (left.length != right.length) return false;
  var difference = 0;
  for (var i = 0; i < left.length; i++) {
    difference |= left.codeUnitAt(i) ^ right.codeUnitAt(i);
  }
  return difference == 0;
}

String sanitizeFileName(String input) {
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
  if (value.length > 180) {
    final dot = value.lastIndexOf('.');
    final extension = dot > 0 && value.length - dot <= 20
        ? value.substring(dot)
        : '';
    final stemLength = 180 - extension.length;
    final end = stemLength.clamp(1, value.length).toInt();
    value = '${value.substring(0, end)}$extension';
  }
  return value.isEmpty ? 'received-file' : value;
}
