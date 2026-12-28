import 'dart:io';

/// The files behind a drop, with folders replaced by the files inside them.
class DroppedFiles {
  const DroppedFiles({required this.paths, required this.totalBytes});

  static const maximumFiles = 1000;

  final List<String> paths;
  final int totalBytes;

  static Future<DroppedFiles> collect(Iterable<String> dropped) async {
    final paths = <String>[];
    var totalBytes = 0;

    Future<void> add(File file) async {
      if (paths.length >= maximumFiles) {
        throw const FormatException('一次最多发送 $maximumFiles 个文件，请先压缩成一个文件');
      }
      totalBytes += await file.length();
      paths.add(file.path);
    }

    for (final path in dropped) {
      switch (await FileSystemEntity.type(path)) {
        case FileSystemEntityType.file:
          await add(File(path));
        case FileSystemEntityType.directory:
          await for (final entity in Directory(
            path,
          ).list(recursive: true, followLinks: false)) {
            if (entity is File) await add(entity);
          }
        default:
          break;
      }
    }
    if (paths.isEmpty) throw const FormatException('没有可以发送的文件');
    return DroppedFiles(paths: paths, totalBytes: totalBytes);
  }
}
