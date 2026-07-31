import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/pair_record.dart';

class PairStore {
  PairStore(this._secureStorage);

  static const _key = 'pair.records.v1';
  final FlutterSecureStorage _secureStorage;
  final Map<String, PairRecord> _records = {};
  Future<void> _saveTail = Future.value();

  List<PairRecord> get records => List.unmodifiable(_records.values);

  PairRecord? get(String peerId) => _records[peerId];

  Future<void> load() async {
    _records.clear();
    final encoded = await _secureStorage.read(key: _key);
    if (encoded == null || encoded.isEmpty) return;
    try {
      final values = jsonDecode(encoded) as List<dynamic>;
      for (final value in values) {
        final record = PairRecord.fromJson(
          Map<String, Object?>.from(value as Map),
        );
        _records[record.peerId] = record;
      }
    } on Object {
      // A corrupt preferences entry must not prevent the app from starting.
      await _secureStorage.delete(key: _key);
    }
  }

  Future<void> put(PairRecord record) async {
    _records[record.peerId] = record;
    await _save();
  }

  Future<void> remove(String peerId) async {
    _records.remove(peerId);
    await _save();
  }

  Future<void> _save() async {
    _saveTail = _saveTail
        .onError((_, _) {
          // A later write should still run if an earlier platform write failed.
        })
        .then((_) async {
          final value = jsonEncode(
            _records.values.map((item) => item.toJson()).toList(),
          );
          await _secureStorage.write(key: _key, value: value);
        });
    await _saveTail;
  }
}
