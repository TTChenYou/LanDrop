import 'package:shared_preferences/shared_preferences.dart';

/// What the window's close button does on Windows.
enum CloseBehavior { ask, tray, exit }

class SettingsStore {
  SettingsStore(this._preferences);

  static const _inboxKey = 'settings.inbox.v1';
  static const _closeKey = 'settings.close.v1';

  final SharedPreferencesAsync _preferences;

  /// Null while the user keeps the default inbox directory.
  String? inboxPath;
  CloseBehavior closeBehavior = CloseBehavior.ask;

  Future<void> load() async {
    inboxPath = await _preferences.getString(_inboxKey);
    closeBehavior =
        CloseBehavior.values.asNameMap()[await _preferences.getString(
          _closeKey,
        )] ??
        CloseBehavior.ask;
  }

  Future<void> saveInboxPath(String? value) async {
    inboxPath = value;
    if (value == null) {
      await _preferences.remove(_inboxKey);
    } else {
      await _preferences.setString(_inboxKey, value);
    }
  }

  Future<void> saveCloseBehavior(CloseBehavior value) async {
    closeBehavior = value;
    await _preferences.setString(_closeKey, value.name);
  }
}
