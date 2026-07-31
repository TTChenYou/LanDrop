import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../utils/security.dart';

class StorageService {
  StorageService({Directory? inbox}) : _inbox = inbox;

  Directory? _inbox;

  Future<Directory> inboxDirectory() async {
    final existing = _inbox;
    if (existing != null) return existing;

    Directory base;
    if (Platform.isWindows) {
      base =
          await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
    } else {
      base = await getApplicationDocumentsDirectory();
    }
    final directory = Directory(path.join(base.path, 'LanDrop Inbox'));
    await directory.create(recursive: true);
    _inbox = directory;
    return directory;
  }

  Future<File> createUniqueFile(String untrustedName) async {
    final directory = await inboxDirectory();
    final safeName = sanitizeFileName(untrustedName);
    final extension = path.extension(safeName);
    final stem = path.basenameWithoutExtension(safeName);

    var candidate = File(path.join(directory.path, safeName));
    var suffix = 2;
    while (await candidate.exists()) {
      candidate = File(path.join(directory.path, '$stem ($suffix)$extension'));
      suffix++;
    }
    return candidate;
  }
}
