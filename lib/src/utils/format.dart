String formatBytes(int? bytes) {
  if (bytes == null) return '';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var index = 0;
  while (value >= 1024 && index < units.length - 1) {
    value /= 1024;
    index++;
  }
  return '${value.toStringAsFixed(value >= 10 ? 1 : 2)} ${units[index]}';
}

String formatTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.month}/${local.day} ${two(local.hour)}:${two(local.minute)}';
}

String platformLabel(String value) {
  return switch (value.toLowerCase()) {
    'windows' => 'Windows',
    'android' => 'Android',
    'ios' => 'iPhone / iPad',
    _ => value,
  };
}

String formatDuration(Duration value) {
  if (value.inSeconds < 60) return '${value.inSeconds} 秒';
  if (value.inMinutes < 60) {
    return '${value.inMinutes} 分 ${value.inSeconds % 60} 秒';
  }
  return '${value.inHours} 小时 ${value.inMinutes % 60} 分';
}
