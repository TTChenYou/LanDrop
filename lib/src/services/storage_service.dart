import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../utils/security.dart';

class StorageService {
  StorageService({Directory? inbox}) : _inbox = inbox;

  static final _partialName = RegExp(r'^\.landrop-[A-Za-z0-9_-]{24}\.part$');

  Directory? _inbox;

  Future<Directory> inboxDirectory() async {
    final existing = _inbox;
    if (existing != null) return existing;
    return _inbox = await _ensure(await defaultInboxPath());
  }

  Future<String> defaultInboxPath() async {
    Directory? base;
    if (Platform.isWindows) base = await getDownloadsDirectory();
    base ??= await getApplicationDocumentsDirectory();
    return path.join(base.path, 'LanDrop Inbox');
  }

  /// Switches the inbox after proving that files can really be created there.
  Future<Directory> useInbox(String directoryPath) async {
    final directory = await _ensure(directoryPath);
    final probe = _partialFile(directory);
    await probe.create(exclusive: true);
    await probe.delete();
    return _inbox = directory;
  }

  /// Starts receiving a file under a temporary name.
  ///
  /// The final name appears only after [IncomingFile.commit], so an interrupted
  /// transfer can never be mistaken for a complete file.
  Future<IncomingFile> createIncoming(
    String untrustedName, {
    int expectedBytes = -1,
  }) async {
    final directory = await inboxDirectory();
    final partial = _partialFile(directory);
    final handle = await partial.open(mode: FileMode.write);
    final incoming = IncomingFile._(
      directory: directory,
      fileName: sanitizeFileName(
        untrustedName,
        maximumBytes: Platform.isWindows ? null : 220,
      ),
      partial: partial,
      handle: handle,
    );
    if (expectedBytes > 0 && Platform.isWindows) {
      // NTFS reserves the space here, so a full disk fails before any upload.
      try {
        await handle.truncate(expectedBytes);
        // Windows leaves the write position at the new end of the file.
        await handle.setPosition(0);
      } on Object {
        await incoming.discard();
        rethrow;
      }
    }
    return incoming;
  }

  /// Throws a [FileSystemException] when [bytes] clearly do not fit.
  Future<void> ensureSpace(int bytes) async {
    if (bytes <= 0 || !Platform.isWindows) return;
    final partial = _partialFile(await inboxDirectory());
    final handle = await partial.open(mode: FileMode.write);
    try {
      await handle.truncate(bytes);
    } finally {
      await handle.close();
      await partial.delete();
    }
  }

  /// Removes leftovers from transfers that were cut off by a crash.
  Future<void> removeStalePartials({
    Duration olderThan = const Duration(hours: 24),
  }) async {
    final cutoff = DateTime.now().subtract(olderThan);
    try {
      final directory = await inboxDirectory();
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        if (!_partialName.hasMatch(path.basename(entity.path))) continue;
        if ((await entity.lastModified()).isBefore(cutoff)) {
          await entity.delete();
        }
      }
    } on FileSystemException {
      // Housekeeping only; the next start tries again.
    }
  }

  static File _partialFile(Directory directory) =>
      File(path.join(directory.path, '.landrop-${randomId()}.part'));

  static Future<Directory> _ensure(String directoryPath) =>
      Directory(directoryPath).create(recursive: true);
}

/// A file that is still arriving.
class IncomingFile {
  IncomingFile._({
    required Directory directory,
    required this.fileName,
    required File partial,
    required RandomAccessFile handle,
  }) : _directory = directory,
       _partial = partial,
       _handle = handle;

  final Directory _directory;
  final String fileName;
  final File _partial;
  final RandomAccessFile _handle;
  bool _closed = false;

  Future<void> write(List<int> chunk) => _handle.writeFrom(chunk);

  /// Publishes the file under its real name, adding `(2)`, `(3)`… if taken.
  Future<File> commit() async {
    await _handle.flush();
    await _close();
    final target = await _reserveName();
    try {
      return await _partial.rename(target.path);
    } on Object {
      await target.delete();
      rethrow;
    }
  }

  Future<void> discard() async {
    try {
      await _close();
    } on FileSystemException {
      // The handle may already be unusable after a disk error.
    }
    try {
      await _partial.delete();
    } on FileSystemException {
      // removeStalePartials() cleans this up later.
    }
  }

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    await _handle.close();
  }

  /// Creates the name exclusively: two uploads of `photo.jpg` that finish at
  /// the same moment must not overwrite each other.
  Future<File> _reserveName() async {
    final extension = path.extension(fileName);
    final stem = path.basenameWithoutExtension(fileName);
    for (var suffix = 1; ; suffix++) {
      final name = suffix == 1 ? fileName : '$stem ($suffix)$extension';
      final candidate = File(path.join(_directory.path, name));
      try {
        return await candidate.create(exclusive: true);
      } on PathExistsException {
        continue;
      } on FileSystemException {
        // Some platforms report an existing directory with another error.
        final type = await FileSystemEntity.type(candidate.path);
        if (type == FileSystemEntityType.notFound) rethrow;
      }
    }
  }
}
