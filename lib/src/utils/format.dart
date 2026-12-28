import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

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

/// Day and time with the month written out, because `7/8` is read differently
/// from country to country. The year is added when it is not the current one.
String formatTime(AppLocalizations l10n, DateTime time) {
  final local = time.toLocal();
  final day = local.year == DateTime.now().year
      ? DateFormat.MMMd(l10n.localeName)
      : DateFormat.yMMMd(l10n.localeName);
  return day.add_Hm().format(local);
}

String platformLabel(String value) {
  return switch (value.toLowerCase()) {
    'windows' => 'Windows',
    'android' => 'Android',
    'ios' => 'iPhone / iPad',
    _ => value,
  };
}

String formatDuration(AppLocalizations l10n, Duration value) {
  if (value.inMinutes < 1) return l10n.durationSeconds(value.inSeconds);
  if (value.inHours < 1) {
    return l10n.durationMinutes(value.inMinutes, value.inSeconds % 60);
  }
  return l10n.durationHours(value.inHours, value.inMinutes % 60);
}
