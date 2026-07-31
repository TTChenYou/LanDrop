import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:window_manager/window_manager.dart';

import 'app_info.dart';
import 'controller/lan_drop_controller.dart';
import 'screens/home_screen.dart';

class LanDropApp extends StatefulWidget {
  const LanDropApp({super.key});

  @override
  State<LanDropApp> createState() => _LanDropAppState();
}

class _LanDropAppState extends State<LanDropApp>
    with WindowListener, tray.TrayListener {
  late final LanDropController _controller;
  final _navigatorKey = GlobalKey<NavigatorState>();
  bool _closeDialogOpen = false;
  bool _exiting = false;
  bool _trayReady = false;
  bool _trayConfiguredOnce = false;
  Future<bool>? _traySetup;

  @override
  void initState() {
    super.initState();
    _controller = LanDropController();
    _controller.initialize();
    if (Platform.isWindows) {
      windowManager.addListener(this);
      tray.trayManager.addListener(this);
      unawaited(_ensureTrayReady(rebuild: true));
    }
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      windowManager.removeListener(this);
      tray.trayManager.removeListener(this);
      if (!_exiting && _trayConfiguredOnce) {
        unawaited(tray.trayManager.destroy());
      }
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2563EB);
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: appDisplayName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF7F9FC),
        cardTheme: const CardThemeData(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: Colors.white,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          if (!_controller.initialized) {
            return _StartupScreen(controller: _controller);
          }
          return HomeScreen(controller: _controller);
        },
      ),
    );
  }

  Future<bool> _ensureTrayReady({bool rebuild = false}) async {
    final existingSetup = _traySetup;
    if (existingSetup != null) return existingSetup;
    if (_trayReady && !rebuild) return true;

    final setup = _initializeDesktop(rebuild: rebuild);
    _traySetup = setup;
    try {
      return await setup;
    } finally {
      _traySetup = null;
    }
  }

  Future<bool> _initializeDesktop({required bool rebuild}) async {
    try {
      if (rebuild && _trayConfiguredOnce) {
        await tray.trayManager.destroy();
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      await tray.trayManager.setIcon('assets/tray_icon.ico');
      _trayConfiguredOnce = true;
      await tray.trayManager.setToolTip('$appDisplayName · 局域网互传');
      await tray.trayManager.setContextMenu(
        tray.Menu(
          items: [
            tray.MenuItem(key: 'show_window', label: '显示 LanDrop'),
            tray.MenuItem.separator(),
            tray.MenuItem(key: 'exit_app', label: '退出程序'),
          ],
        ),
      );
      for (var attempt = 0; attempt < 6; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        final bounds = await tray.trayManager.getBounds();
        if (_validTrayBounds(bounds)) {
          _trayReady = true;
          return true;
        }
        if (attempt == 2) {
          await tray.trayManager.setIcon('assets/tray_icon.ico');
        }
      }
    } on Object {
      // Tray integration is best-effort; the normal window remains usable.
    }
    _trayReady = false;
    return false;
  }

  bool _validTrayBounds(Rect? bounds) {
    if (bounds == null) return false;
    return bounds.left.isFinite &&
        bounds.top.isFinite &&
        bounds.width.isFinite &&
        bounds.height.isFinite &&
        bounds.width > 0 &&
        bounds.height > 0 &&
        bounds.width <= 128 &&
        bounds.height <= 128;
  }

  @override
  void onWindowClose() {
    if (!_exiting) unawaited(_chooseCloseAction());
  }

  Future<void> _chooseCloseAction() async {
    if (_closeDialogOpen) return;
    _closeDialogOpen = true;
    try {
      final context = _navigatorKey.currentContext;
      if (context == null) {
        if (_trayReady) await _hideToTray();
        return;
      }
      final action = await showDialog<_CloseAction>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.power_settings_new),
          title: const Text('关闭 LanDrop？'),
          content: Text(
            _trayReady
                ? '最小化到系统托盘后，局域网发现、网页传输和文件接收仍会继续运行。'
                      'Windows 可能把新图标放在右下角“^”折叠菜单中。'
                      '选择“退出程序”会停止所有传输服务。'
                : '系统托盘暂时不可用。你可以取消并继续使用，'
                      '或选择“退出程序”停止所有传输服务。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, _CloseAction.cancel),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, _CloseAction.exit),
              child: const Text('退出程序'),
            ),
            if (_trayReady)
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, _CloseAction.tray),
                icon: const Icon(Icons.expand_more),
                label: const Text('最小化到托盘'),
              ),
          ],
        ),
      );
      switch (action) {
        case _CloseAction.tray:
          await _hideToTray();
          break;
        case _CloseAction.exit:
          await _exitApplication();
          break;
        case _CloseAction.cancel:
        case null:
          break;
      }
    } finally {
      _closeDialogOpen = false;
    }
  }

  Future<void> _hideToTray() async {
    final ready = await _ensureTrayReady(rebuild: !_trayReady);
    if (!ready) {
      await windowManager.setSkipTaskbar(false);
      final context = _navigatorKey.currentContext;
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('系统托盘图标创建失败，窗口将保持打开，避免应用无法找回。')),
        );
      }
      return;
    }
    await tray.trayManager.setIcon('assets/tray_icon.ico');
    await windowManager.setSkipTaskbar(true);
    await windowManager.hide();
  }

  Future<void> _showWindow() async {
    await windowManager.setSkipTaskbar(false);
    if (await windowManager.isMinimized()) {
      await windowManager.restore();
    }
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _exitApplication() async {
    if (_exiting) return;
    _exiting = true;
    try {
      if (_trayConfiguredOnce) await tray.trayManager.destroy();
    } on Object {
      // Continue with process exit even if Explorer already removed the icon.
    }
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(_showWindow());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(tray.trayManager.popUpContextMenu());
  }

  @override
  Future<void> onTrayMenuItemClick(tray.MenuItem menuItem) async {
    switch (menuItem.key) {
      case 'show_window':
        await _showWindow();
        break;
      case 'exit_app':
        await _exitApplication();
        break;
    }
  }
}

enum _CloseAction { tray, exit, cancel }

class _StartupScreen extends StatelessWidget {
  const _StartupScreen({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: controller.startupError == null
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.swap_horiz_rounded, size: 64),
                      SizedBox(height: 24),
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('正在启动局域网服务…'),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 64,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '启动失败',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        controller.startupError!,
                        textAlign: TextAlign.center,
                      ),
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
