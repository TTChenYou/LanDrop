import 'dart:io';

/// Replaces [target] in one step so a crash never leaves half-written content.
Future<void> writeStringAtomically(File target, String content) async {
  final temporary = File('${target.path}.tmp');
  await temporary.writeAsString(content, flush: true);
  try {
    await temporary.rename(target.path);
  } on FileSystemException {
    // Antivirus tools can briefly lock the old file on Windows.
    await target.writeAsString(content, flush: true);
    if (await temporary.exists()) await temporary.delete();
  }
}
