import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Link to `windows/runner`: files dragged onto the window, a second launch of
/// the program that wants this window to come forward, the tray icon check and
/// the colour of the title bar.
class NativeWindow {
  NativeWindow() {
    _channel.setMethodCallHandler(_handle);
  }

  static const _channel = MethodChannel('landrop/window');

  /// True while files hover over the window.
  final ValueNotifier<bool> dragging = ValueNotifier(false);
  ValueChanged<List<String>>? onFilesDropped;
  VoidCallback? onActivate;

  /// Also true when Windows keeps the icon in the "^" overflow menu.
  Future<bool> hasTrayIcon() async =>
      await _channel.invokeMethod<bool>('hasTrayIcon') ?? false;

  /// window_manager can only do this while Windows itself is in dark mode.
  Future<void> setDarkTitleBar(bool dark) =>
      _channel.invokeMethod('setDarkTitleBar', dark);

  Future<void> _handle(MethodCall call) async {
    switch (call.method) {
      case 'dragEnter':
        dragging.value = true;
      case 'dragLeave':
        dragging.value = false;
      case 'drop':
        dragging.value = false;
        final paths = (call.arguments as List<Object?>).cast<String>();
        if (paths.isNotEmpty) onFilesDropped?.call(paths);
      case 'activate':
        onActivate?.call();
    }
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    dragging.dispose();
  }
}
