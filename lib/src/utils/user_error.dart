import 'dart:ui';

import '../l10n/l10n.dart';

/// An expected failure that is explained to the user in their own language.
class UserError implements Exception {
  const UserError(this.message);

  final LocalizedText message;

  /// For logs and tests only; the UI uses `friendlyError`.
  @override
  String toString() => message(lookupAppLocalizations(const Locale('en')));
}
