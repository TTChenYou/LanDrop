import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';

/// What the window's close button does on Windows.
enum CloseBehavior { ask, tray, exit }

class SettingsStore {
  SettingsStore(this._preferences);

  static const _inboxKey = 'settings.inbox.v1';
  static const _closeKey = 'settings.close.v1';
  static const _themeKey = 'settings.theme.v1';
  static const _languageKey = 'settings.language.v1';

  final SharedPreferencesAsync _preferences;

  /// Null while the user keeps the default inbox directory.
  String? inboxPath;
  CloseBehavior closeBehavior = CloseBehavior.ask;
  ThemeMode themeMode = ThemeMode.system;
  AppLanguage language = AppLanguage.system;

  Future<void> load() async {
    inboxPath = await _preferences.getString(_inboxKey);
    closeBehavior = await _read(_closeKey, CloseBehavior.values);
    themeMode = await _read(_themeKey, ThemeMode.values);
    language = await _read(_languageKey, AppLanguage.values);
  }

  Future<void> saveInboxPath(String? value) async {
    inboxPath = value;
    if (value == null) {
      await _preferences.remove(_inboxKey);
    } else {
      await _preferences.setString(_inboxKey, value);
    }
  }

  Future<void> saveCloseBehavior(CloseBehavior value) {
    closeBehavior = value;
    return _preferences.setString(_closeKey, value.name);
  }

  Future<void> saveThemeMode(ThemeMode value) {
    themeMode = value;
    return _preferences.setString(_themeKey, value.name);
  }

  Future<void> saveLanguage(AppLanguage value) {
    language = value;
    return _preferences.setString(_languageKey, value.name);
  }

  /// The first value of every setting is its default.
  Future<T> _read<T extends Enum>(String key, List<T> values) async =>
      values.asNameMap()[await _preferences.getString(key)] ?? values.first;
}
