import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as path;

const _programExtensions = {
  '.exe', '.msi', '.bat', '.cmd', '.com', '.scr', '.ps1', '.vbs', '.vbe', //
  '.js', '.jse', '.wsf', '.hta', '.reg', '.lnk', '.jar', '.apk', '.msix',
};

/// Opening such a file runs code from another device.
bool isProgramFile(String filePath) =>
    _programExtensions.contains(path.extension(filePath).toLowerCase());

Future<void> openFile(String filePath) async {
  final result = await OpenFilex.open(filePath);
  if (result.type != ResultType.done) {
    throw const FormatException('没有可以打开这个文件的程序');
  }
}

/// Opens the folder and highlights the file in it when it still exists.
Future<void> revealInExplorer(String filePath) async {
  final directory = File(filePath).parent;
  if (!await directory.exists()) {
    throw const FormatException('文件所在目录不存在');
  }
  // Explorer splits an unquoted argument at commas, and Dart only quotes
  // arguments that contain spaces.
  final canSelect =
      await File(filePath).exists() &&
      (!filePath.contains(',') || filePath.contains(' '));
  await Process.start(
    'explorer.exe',
    canSelect ? ['/select,', filePath] : [directory.path],
    mode: ProcessStartMode.detached,
  );
}
