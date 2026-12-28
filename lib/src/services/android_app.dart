import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

/// The Android app that the browser page offers to Android phones.
///
/// On Windows the build scripts put it next to the program. An Android device
/// hands on the package it was installed from. Null when there is none, such as
/// in a development build or on iOS.
Future<File?> findAndroidApp() async {
  final File file;
  if (Platform.isWindows) {
    file = File(
      path.join(
        path.dirname(Platform.resolvedExecutable),
        'LanDrop-Android.apk',
      ),
    );
  } else if (Platform.isAndroid) {
    final String? installed;
    try {
      installed = await const MethodChannel(
        'landrop/android',
      ).invokeMethod<String>('installedApk');
    } on PlatformException {
      return null;
    }
    if (installed == null) return null;
    file = File(installed);
  } else {
    return null;
  }
  return await file.exists() ? file : null;
}
