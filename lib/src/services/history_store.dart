import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../models/transfer_item.dart';
import '../utils/atomic_file.dart';

class HistoryStore {
  HistoryStore({Directory? directory}) : _directory = directory;

  static const maximumItems = 200;

  final Directory? _directory;
  final List<TransferItem> _items = [];
  Future<void> _saveTail = Future.value();
  Future<void>? _pendingSave;
  File? _file;

  /// Newest first.
  List<TransferItem> get items => List.unmodifiable(_items);

  Future<void> load() async {
    _items.clear();
    final file = await _historyFile();
    if (!await file.exists()) return;
    final List<dynamic> values;
    try {
      values = jsonDecode(await file.readAsString()) as List<dynamic>;
    } on Object {
      await _keepCorruptCopy(file);
      return;
    }
    for (final value in values) {
      try {
        _items.add(
          TransferItem.fromJson(Map<String, Object?>.from(value as Map)),
        );
      } on Object {
        // One unreadable entry must not hide all the others.
      }
    }
  }

  Future<void> add(TransferItem item) {
    _items.insert(0, item);
    if (_items.length > maximumItems) {
      _items.removeRange(maximumItems, _items.length);
    }
    return _save();
  }

  Future<void> clear() {
    _items.clear();
    return _save();
  }

  /// Writes the current list. Calls made while a write is still waiting share
  /// that write, so a 200 photo batch does not rewrite the file 200 times.
  Future<void> _save() {
    return _pendingSave ??= _saveTail = _saveTail
        .then((_) {}, onError: (_) {})
        .then((_) async {
          _pendingSave = null;
          final file = await _historyFile();
          final encoded = jsonEncode(
            _items.map((item) => item.toJson()).toList(),
          );
          await writeStringAtomically(file, encoded);
        });
  }

  Future<File> _historyFile() async {
    final existing = _file;
    if (existing != null) return existing;
    final directory =
        _directory ??
        Directory(
          path.join((await getApplicationSupportDirectory()).path, 'LanDrop'),
        );
    await directory.create(recursive: true);
    return _file = File(path.join(directory.path, 'history.json'));
  }

  Future<void> _keepCorruptCopy(File file) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    try {
      await file.rename('${file.path}.corrupt-$timestamp');
    } on FileSystemException {
      // A read-only or locked file can simply be ignored for this session.
    }
  }
}
