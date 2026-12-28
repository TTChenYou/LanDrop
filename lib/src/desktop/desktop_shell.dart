import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:window_manager/window_manager.dart';

import '../controller/lan_drop_controller.dart';
import '../l10n/l10n.dart';
import '../services/settings_store.dart';
import 'native_window.dart';

/// Windows behaviour around the app: tray icon, close button, single window.
class DesktopShell extends StatefulWidget {
  const DesktopShell({
    super.key,
    required this.controller,
    required this.nativeWindow,
    required this.startHidden,
    required this.child,
  });

  final LanDropController controller;
  final NativeWindow nativeWindow;
  final bool startHidden;
  final Widget child;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell>
    with WindowListener, tray.TrayListener {
  static const _trayIcon = 'assets/tray_icon.ico';

  bool _closeDialogOpen = false;
  bool _exiting = false;
  bool _trayReady = false;
  bool _trayConfiguredOnce = false;
  Future<bool>? _traySetup;
  AppLocalizations? _l10n;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    tray.trayManager.addListener(this);
    widget.nativeWindow.onActivate = () => unawaited(_showWindow());
  }

  /// Runs before the first build and again after a language or theme change.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(
      widget.nativeWindow.setDarkTitleBar(
        Theme.of(context).brightness == Brightness.dark,
      ),
    );
    final previous = _l10n;
    final l10n = _l10n = context.l10n;
    if (l10n.localeName == previous?.localeName) return;
    unawaited(windowManager.setTitle(l10n.appName));
    if (previous == null) {
      unawaited(_start());
    } else if (_trayReady) {
      unawaited(_labelTrayIcon());
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    tray.trayManager.removeListener(this);
    widget.nativeWindow.onActivate = null;
    if (!_exiting && _trayConfiguredOnce) {
      unawaited(tray.trayManager.destroy());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;

  Future<void> _start() async {
    var ready = await _ensureTrayReady(rebuild: true);
    // Right after sign-in Explorer can need a while to accept tray icons.
    for (var retry = 0; retry < 5 && !ready; retry++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || _exiting) return;
      ready = await _ensureTrayReady(rebuild: true);
    }
    // Without a tray icon a hidden window could never be found again.
    if (widget.startHidden && !ready) await _showWindow();
  }

  Future<bool> _ensureTrayReady({bool rebuild = false}) async {
    final existingSetup = _traySetup;
    if (existingSetup != null) return existingSetup;
    if (_trayReady && !rebuild) return true;

    final setup = _createTrayIcon(rebuild: rebuild);
    _traySetup = setup;
    try {
      return await setup;
    } finally {
      _traySetup = null;
    }
  }

  Future<bool> _createTrayIcon({required bool rebuild}) async {
    try {
      if (rebuild && _trayConfiguredOnce) {
        await tray.trayManager.destroy();
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      await tray.trayManager.setIcon(_trayIcon);
      _trayConfiguredOnce = true;
      await _labelTrayIcon();
      for (var attempt = 0; attempt < 6; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (await widget.nativeWindow.hasTrayIcon()) {
          _trayReady = true;
          return true;
        }
        if (attempt == 2) await tray.trayManager.setIcon(_trayIcon);
      }
    } on Object {
      // Tray integration is best-effort; the normal window remains usable.
    }
    _trayReady = false;
    return false;
  }

  Future<void> _labelTrayIcon() async {
    final l10n = _l10n!;
    await tray.trayManager.setToolTip(l10n.trayTooltip);
    await tray.trayManager.setContextMenu(
      tray.Menu(
        items: [
          tray.MenuItem(key: 'show_window', label: l10n.trayShow),
          tray.MenuItem.separator(),
          tray.MenuItem(key: 'exit_app', label: l10n.exitApp),
        ],
      ),
    );
  }

  @override
  void onWindowClose() {
    if (!_exiting) unawaited(_handleClose());
  }

  Future<void> _handleClose() async {
    if (_closeDialogOpen) return;
    final behavior = widget.controller.settings.closeBehavior;
    if (behavior == CloseBehavior.tray && _trayReady) return _hideToTray();
    // A remembered "exit" still asks before it would cut off a transfer.
    if (behavior == CloseBehavior.exit &&
        !widget.controller.transfers.hasActive) {
      return _exitApplication();
    }

    _closeDialogOpen = true;
    final _CloseChoice? choice;
    try {
      // Explorer may have been busy when the app started.
      if (!_trayReady) await _ensureTrayReady(rebuild: true);
      if (!mounted) return;
      choice = await showDialog<_CloseChoice>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _CloseDialog(
          trayReady: _trayReady,
          activeTransfers: widget.controller.transfers.active.length,
        ),
      );
    } finally {
      _closeDialogOpen = false;
    }
    if (choice == null) return;
    if (choice.remember) {
      await widget.controller.changeCloseBehavior(choice.behavior);
    }
    if (choice.behavior == CloseBehavior.tray) return _hideToTray();
    return _exitApplication();
  }

  Future<void> _hideToTray() async {
    if (!await _ensureTrayReady(rebuild: !_trayReady)) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.trayFailed)));
      return;
    }
    await tray.trayManager.setIcon(_trayIcon);
    // Hiding also removes the taskbar button. setSkipTaskbar is not needed, and
    // it crashes the process unless waitUntilReadyToShow was called before.
    await windowManager.hide();
  }

  Future<void> _showWindow() async {
    if (_exiting) return;
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _exitApplication() async {
    if (_exiting) return;
    _exiting = true;
    await windowManager.hide();
    try {
      if (_trayConfiguredOnce) await tray.trayManager.destroy();
      // Withdraws the Bonjour entry, so others see this device leave at once.
      await widget.controller.shutDown().timeout(const Duration(seconds: 2));
    } on Object {
      // Exit anyway; Windows releases everything with the process.
    }
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  void onTrayIconMouseDown() => unawaited(_showWindow());

  @override
  void onTrayIconRightMouseDown() =>
      unawaited(tray.trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(tray.MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show_window':
        unawaited(_showWindow());
      case 'exit_app':
        unawaited(_exitApplication());
    }
  }
}

class _CloseChoice {
  const _CloseChoice(this.behavior, {required this.remember});

  final CloseBehavior behavior;
  final bool remember;
}

class _CloseDialog extends StatefulWidget {
  const _CloseDialog({required this.trayReady, required this.activeTransfers});

  final bool trayReady;
  final int activeTransfers;

  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  bool _remember = false;

  void _choose(CloseBehavior behavior) =>
      Navigator.pop(context, _CloseChoice(behavior, remember: _remember));

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return AlertDialog(
      icon: const Icon(Icons.power_settings_new),
      title: Text(l10n.closeTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.activeTransfers > 0) ...[
              Text(
                l10n.closeActive(widget.activeTransfers),
                style: TextStyle(color: colors.error),
              ),
              const SizedBox(height: 10),
            ],
            Text(
              widget.trayReady ? l10n.closeMessage : l10n.closeMessageNoTray,
            ),
            if (widget.trayReady) ...[
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _remember,
                onChanged: (value) => setState(() => _remember = value!),
                title: Text(l10n.rememberChoice),
                subtitle: Text(l10n.rememberHint),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => _choose(CloseBehavior.exit),
          child: Text(l10n.exitApp),
        ),
        if (widget.trayReady)
          FilledButton.icon(
            onPressed: () => _choose(CloseBehavior.tray),
            icon: const Icon(Icons.expand_more),
            label: Text(l10n.minimizeToTray),
          ),
      ],
    );
  }
}
