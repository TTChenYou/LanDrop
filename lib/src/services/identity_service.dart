import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import '../models/local_identity.dart';
import '../utils/security.dart';

class IdentityService {
  IdentityService(this._preferences);

  static const _idKey = 'identity.id.v1';
  static const _nameKey = 'identity.name.v1';

  final SharedPreferencesAsync _preferences;

  Future<LocalIdentity> load() async {
    var id = await _preferences.getString(_idKey);
    if (id == null || id.isEmpty) {
      id = randomId();
      await _preferences.setString(_idKey, id);
    }

    var name = await _preferences.getString(_nameKey);
    if (name == null || name.trim().isEmpty) {
      name = _defaultDeviceName();
      await _preferences.setString(_nameKey, name);
    }

    return LocalIdentity(id: id, name: name, platform: _platformName());
  }

  Future<void> saveName(String name) async {
    await _preferences.setString(_nameKey, name.trim());
  }

  String _defaultDeviceName() {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
        return host;
      }
    } on Object {
      // Some mobile platforms don't expose a useful local hostname.
    }
    final l10n = systemLocalizations();
    return switch (_platformName()) {
      'windows' => l10n.defaultWindowsName,
      'android' => l10n.defaultAndroidName,
      'ios' => 'iPhone',
      _ => l10n.defaultDeviceName,
    };
  }

  String _platformName() {
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return Platform.operatingSystem;
  }
}
