import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'src/app.dart';
import 'src/controller/lan_drop_controller.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
  }
  final controller = LanDropController();
  try {
    // Before the first frame, so it already has the right theme and language.
    await controller.settings.load();
  } on Object {
    // The start-up screen loads everything again and shows what went wrong.
  }
  runApp(
    LanDropApp(
      controller: controller,
      startHidden: arguments.contains('--start-hidden'),
    ),
  );
}
