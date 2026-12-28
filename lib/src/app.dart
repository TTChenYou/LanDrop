import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'app_info.dart';
import 'controller/lan_drop_controller.dart';
import 'desktop/desktop_shell.dart';
import 'desktop/native_window.dart';
import 'screens/home_screen.dart';

class LanDropApp extends StatefulWidget {
  const LanDropApp({super.key, this.startHidden = false});

  /// Windows only: start in the tray, for use with autostart.
  final bool startHidden;

  @override
  State<LanDropApp> createState() => _LanDropAppState();
}

class _LanDropAppState extends State<LanDropApp> {
  final LanDropController _controller = LanDropController();
  final NativeWindow? _nativeWindow = Platform.isWindows
      ? NativeWindow()
      : null;

  @override
  void initState() {
    super.initState();
    unawaited(_controller.initialize());
  }

  @override
  void dispose() {
    _nativeWindow?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nativeWindow = _nativeWindow;
    final home = ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => _controller.initialized
          ? HomeScreen(controller: _controller, nativeWindow: nativeWindow)
          : _StartupScreen(controller: _controller),
    );
    return MaterialApp(
      title: appDisplayName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: nativeWindow == null
          ? home
          : DesktopShell(
              controller: _controller,
              nativeWindow: nativeWindow,
              startHidden: widget.startHidden,
              child: home,
            ),
    );
  }
}

ThemeData buildTheme(Brightness brightness) {
  final light = brightness == Brightness.light;
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xFF2563EB),
    brightness: brightness,
  );
  final cardColor = light ? Colors.white : colors.surfaceContainer;
  return ThemeData(
    // Without this, Windows in another language mixes fonts within one word.
    fontFamily: Platform.isWindows ? 'Microsoft YaHei UI' : null,
    colorScheme: colors,
    scaffoldBackgroundColor: light ? const Color(0xFFF7F9FC) : null,
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cardColor,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: const OutlineInputBorder(),
      filled: true,
      fillColor: cardColor,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

class _StartupScreen extends StatelessWidget {
  const _StartupScreen({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = controller.startupError;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: error == null
                  ? const [
                      Icon(Icons.swap_horiz_rounded, size: 64),
                      SizedBox(height: 24),
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('正在启动局域网服务…'),
                    ]
                  : [
                      Icon(
                        Icons.error_outline,
                        size: 64,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 16),
                      Text('启动失败', style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      Text(error, textAlign: TextAlign.center),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: controller.initialize,
                        icon: const Icon(Icons.refresh),
                        label: const Text('重试'),
                      ),
                    ],
            ),
          ),
        ),
      ),
    );
  }
}
