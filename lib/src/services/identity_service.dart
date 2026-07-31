import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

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
    return switch (_platformName()) {
      'windows' => 'Windows 电脑',
      'android' => 'Android 手机',
      'ios' => 'iPhone',
      _ => '我的设备',
    };
  }

  String _platformName() {
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return Platform.operatingSystem;
  }
}
