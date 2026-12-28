import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as path;

import 'user_error.dart';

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
    throw UserError((l10n) => l10n.errorNoApp);
  }
}

/// Opens the folder and highlights the file in it when it still exists.
Future<void> revealInExplorer(String filePath) async {
  final directory = File(filePath).parent;
  if (!await directory.exists()) {
    throw UserError((l10n) => l10n.errorFolderMissing);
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
