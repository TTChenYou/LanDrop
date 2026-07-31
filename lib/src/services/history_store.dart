import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../models/transfer_item.dart';

class HistoryStore {
  static const _maximumItems = 200;
  final List<TransferItem> _items = [];
  Future<void> _saveTail = Future.value();
  File? _file;

  List<TransferItem> get items => List.unmodifiable(_items);

  Future<void> load() async {
    _items.clear();
    final file = await _historyFile();
    if (!await file.exists()) return;
    try {
      final values = jsonDecode(await file.readAsString()) as List<dynamic>;
      _items.addAll(
        values.map(
          (value) =>
              TransferItem.fromJson(Map<String, Object?>.from(value as Map)),
        ),
      );
    } on Object {
      _items.clear();
      // Preserve the corrupt file for diagnosis but start with a usable list.
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final backup = File('${file.path}.corrupt-$timestamp');
      try {
        await file.rename(backup.path);
      } on Object {
        // A read-only or locked file can simply be ignored for this session.
      }
    }
  }

  Future<void> add(TransferItem item) async {
    _items.insert(0, item);
    if (_items.length > _maximumItems) {
      _items.removeRange(_maximumItems, _items.length);
    }
    await _save();
  }

  Future<void> clear() async {
    _items.clear();
    _saveTail = _saveTail
        .onError((_, _) {
          // Continue with the explicit delete after a previous write failure.
        })
        .then((_) async {
          final file = await _historyFile();
          if (await file.exists()) await file.delete();
        });
    await _saveTail;
  }

  Future<File> _historyFile() async {
    final existing = _file;
    if (existing != null) return existing;
    final support = await getApplicationSupportDirectory();
    final directory = Directory(path.join(support.path, 'LanDrop'));
    await directory.create(recursive: true);
    _file = File(path.join(directory.path, 'history.json'));
    return _file!;
  }

  Future<void> _save() async {
    _saveTail = _saveTail
        .onError((_, _) {
          // Keep later history writes usable after a transient file error.
        })
        .then((_) async {
          final file = await _historyFile();
          final encoded = jsonEncode(
            _items.map((item) => item.toJson()).toList(),
          );
          await file.writeAsString(encoded, flush: true);
        });
    await _saveTail;
  }
}
