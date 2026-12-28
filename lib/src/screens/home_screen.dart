import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/lan_drop_controller.dart';
import '../desktop/dropped_files.dart';
import '../desktop/native_window.dart';
import '../l10n/l10n.dart';
import '../models/device_endpoint.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/feedback.dart';
import '../widgets/transfer_panel.dart';
import 'devices_page.dart';
import 'inbox_page.dart';
import 'send_page.dart';
import 'settings_page.dart';

enum _Page {
  devices(Icons.devices_outlined, Icons.devices),
  send(Icons.send_outlined, Icons.send),
  inbox(Icons.inbox_outlined, Icons.inbox),
  settings(Icons.settings_outlined, Icons.settings);

  const _Page(this.icon, this.selectedIcon);

  final IconData icon;
  final IconData selectedIcon;

  String label(AppLocalizations l10n) => switch (this) {
    devices => l10n.navDevices,
    send => l10n.navSend,
    inbox => l10n.navInbox,
    settings => l10n.navSettings,
  };
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller, this.nativeWindow});

  final LanDropController controller;

  /// Present on Windows only.
  final NativeWindow? nativeWindow;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  _Page _page = _Page.devices;
  String? _targetId;

  /// Kept here so an unsent text survives switching between pages.
  final _draft = TextEditingController();
  late final StreamSubscription<AppMessage> _messages;

  LanDropController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.nativeWindow?.onFilesDropped = _handleDrop;
    _messages = _controller.messages.listen(_show);
  }

  @override
  void dispose() {
    unawaited(_messages.cancel());
    widget.nativeWindow?.onFilesDropped = null;
    WidgetsBinding.instance.removeObserver(this);
    _draft.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_controller.handleAppResumed());
    }
  }

  void _show(AppMessage message) {
    if (mounted) {
      showMessage(
        context,
        message.text(context.l10n),
        isError: message.isError,
      );
    }
  }

  void _open(_Page page) => setState(() => _page = page);

  Future<void> _handleDrop(List<String> dropped) async {
    final targets = _controller.sendableDevices
        .where((device) => device.isOnline)
        .toList();
    if (targets.isEmpty) {
      showMessage(context, context.l10n.noOnlineTarget, isError: true);
      return;
    }
    await runGuarded(context, () async {
      final files = await DroppedFiles.collect(dropped);
      if (!mounted) return;
      final target = await showDialog<DeviceEndpoint>(
        context: context,
        builder: (_) =>
            _DropDialog(files: files, targets: targets, preferredId: _targetId),
      );
      if (target == null) return;
      setState(() {
        _targetId = target.id;
        _page = _Page.send;
      });
      await _controller.sendFiles(target, files.paths);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final width = MediaQuery.sizeOf(context).width;
    final page = switch (_page) {
      _Page.devices => DevicesPage(
        controller: _controller,
        onSendTo: (device) => setState(() {
          _targetId = device.id;
          _page = _Page.send;
        }),
      ),
      _Page.send => SendPage(
        controller: _controller,
        draft: _draft,
        targetId: _targetId,
        onTargetChanged: (value) => setState(() => _targetId = value),
      ),
      _Page.inbox => InboxPage(controller: _controller),
      _Page.settings => SettingsPage(controller: _controller),
    };
    final content = Column(
      children: [
        Expanded(child: page),
        // The send page already shows the full list.
        if (_page != _Page.send)
          TransferStrip(
            controller: _controller,
            onTap: () => _open(_Page.send),
          ),
      ],
    );

    final online =
        _controller.devices.where((device) => device.isOnline).length +
        _controller.onlineWebClients.length;

    if (width < 760) {
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: Row(
            spacing: 10,
            children: [
              const AppLogo(size: 30),
              Flexible(
                child: Text(l10n.appName, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          actions: [
            _OnlineBadge(count: online),
            _ThemeButton(controller: _controller),
            const SizedBox(width: 6),
          ],
        ),
        body: content,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _page.index,
          onDestinationSelected: (index) => _open(_Page.values[index]),
          destinations: [
            for (final page in _Page.values)
              NavigationDestination(
                icon: Icon(page.icon),
                selectedIcon: Icon(page.selectedIcon),
                label: page.label(l10n),
              ),
          ],
        ),
      );
    }

    final extended = width >= 1040;
    return Scaffold(
      body: _DropOverlay(
        nativeWindow: widget.nativeWindow,
        child: Row(
          children: [
            NavigationRail(
              extended: extended,
              minExtendedWidth: 220,
              minWidth: 92,
              scrollable: true,
              trailingAtBottom: true,
              selectedIndex: _page.index,
              onDestinationSelected: (index) => _open(_Page.values[index]),
              labelType: extended ? null : NavigationRailLabelType.all,
              leading: _Brand(extended: extended),
              trailing: _RailFooter(
                controller: _controller,
                online: online,
                extended: extended,
              ),
              destinations: [
                for (final page in _Page.values)
                  NavigationRailDestination(
                    icon: Icon(page.icon),
                    selectedIcon: Icon(page.selectedIcon),
                    label: Text(page.label(l10n)),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.extended});

  final bool extended;

  @override
  Widget build(BuildContext context) {
    if (!extended) {
      return const Padding(
        padding: EdgeInsets.only(top: 14, bottom: 14),
        child: AppLogo(size: 44),
      );
    }
    return SizedBox(
      width: 220,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 12, 18),
        child: Row(
          spacing: 12,
          children: [
            const AppLogo(size: 38),
            Expanded(
              child: Text(
                context.l10n.appName,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RailFooter extends StatelessWidget {
  const _RailFooter({
    required this.controller,
    required this.online,
    required this.extended,
  });

  final LanDropController controller;
  final int online;
  final bool extended;

  @override
  Widget build(BuildContext context) {
    final children = [
      _OnlineBadge(count: online),
      _ThemeButton(controller: controller),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 14),
      child: extended
          ? SizedBox(
              width: 188,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: children,
              ),
            )
          : Column(spacing: 6, children: children),
    );
  }
}

/// Switches between day and night. "Follow the system" is in the settings.
class _ThemeButton extends StatelessWidget {
  const _ThemeButton({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: dark ? context.l10n.switchToLight : context.l10n.switchToDark,
      onPressed: () => runGuarded(
        context,
        () =>
            controller.changeThemeMode(dark ? ThemeMode.light : ThemeMode.dark),
      ),
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
    );
  }
}

class _OnlineBadge extends StatelessWidget {
  const _OnlineBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(
            Icons.circle,
            size: 8,
            color: count > 0
                ? AppPalette.of(context).online
                : theme.colorScheme.outline,
          ),
          Text(
            context.l10n.onlineCount(count),
            style: theme.textTheme.labelMedium,
          ),
        ],
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay({required this.nativeWindow, required this.child});

  final NativeWindow? nativeWindow;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final nativeWindow = this.nativeWindow;
    if (nativeWindow == null) return child;
    final colors = Theme.of(context).colorScheme;
    return Stack(
      children: [
        child,
        ValueListenableBuilder(
          valueListenable: nativeWindow.dragging,
          builder: (context, dragging, _) => !dragging
              ? const SizedBox.shrink()
              : Positioned.fill(
                  child: ColoredBox(
                    color: colors.primaryContainer.withValues(alpha: 0.94),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.file_upload_outlined,
                          size: 64,
                          color: colors.onPrimaryContainer,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          context.l10n.dropHint,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: colors.onPrimaryContainer),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _DropDialog extends StatelessWidget {
  const _DropDialog({
    required this.files,
    required this.targets,
    required this.preferredId,
  });

  final DroppedFiles files;
  final List<DeviceEndpoint> targets;
  final String? preferredId;

  @override
  Widget build(BuildContext context) {
    final sorted = targets.toList()
      ..sort((a, b) {
        if (a.id == preferredId) return -1;
        return b.id == preferredId ? 1 : 0;
      });
    return SimpleDialog(
      title: Text(
        context.l10n.dropDialogTitle(
          files.paths.length,
          formatBytes(files.totalBytes),
        ),
      ),
      children: [
        for (final target in sorted)
          SimpleDialogOption(
            padding: EdgeInsets.zero,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(platformIcon(target.platform)),
              title: Text(target.name),
              subtitle: Text(platformLabel(target.platform)),
              onTap: () => Navigator.pop(context, target),
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 24, 0),
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.l10n.cancel),
            ),
          ),
        ),
      ],
    );
  }
}
