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
    final List<dynamic> values;
    try {
      values = jsonDecode(encoded) as List<dynamic>;
    } on Object {
      // A corrupt entry must not prevent the app from starting.
      await _secureStorage.delete(key: _key);
      return;
    }
    for (final value in values) {
      try {
        final record = PairRecord.fromJson(
          Map<String, Object?>.from(value as Map),
        );
        _records[record.peerId] = record;
      } on Object {
        // Keep the remaining pairings when a single record is unreadable.
      }
    }
  }

  Future<void> put(PairRecord record) {
    _records[record.peerId] = record;
    return _save();
  }

  /// Applies [change] to the current record, if the device is still paired.
  Future<void> update(String peerId, PairRecord Function(PairRecord) change) {
    final record = _records[peerId];
    return record == null ? Future.value() : put(change(record));
  }

  Future<void> remove(String peerId) {
    _records.remove(peerId);
    return _save();
  }

  Future<void> _save() {
    return _saveTail = _saveTail.then((_) {}, onError: (_) {}).then((_) async {
      final value = jsonEncode(
        _records.values.map((item) => item.toJson()).toList(),
      );
      await _secureStorage.write(key: _key, value: value);
    });
  }
}
