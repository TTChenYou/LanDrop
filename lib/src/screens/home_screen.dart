import 'dart:async';

import 'package:flutter/material.dart';

import '../app_info.dart';
import '../controller/lan_drop_controller.dart';
import '../desktop/dropped_files.dart';
import '../desktop/native_window.dart';
import '../models/device_endpoint.dart';
import '../utils/format.dart';
import '../widgets/feedback.dart';
import '../widgets/transfer_panel.dart';
import 'devices_page.dart';
import 'inbox_page.dart';
import 'send_page.dart';
import 'settings_page.dart';

enum _Page {
  devices('设备', Icons.devices_outlined, Icons.devices),
  send('发送', Icons.send_outlined, Icons.send),
  inbox('收件箱', Icons.inbox_outlined, Icons.inbox),
  settings('设置', Icons.settings_outlined, Icons.settings);

  const _Page(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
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
    if (mounted) showMessage(context, message.text, isError: message.isError);
  }

  void _open(_Page page) => setState(() => _page = page);

  Future<void> _handleDrop(List<String> dropped) async {
    final targets = _controller.sendableDevices
        .where((device) => device.isOnline)
        .toList();
    if (targets.isEmpty) {
      showMessage(context, '没有在线的已配对设备，请先完成配对', isError: true);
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
    final desktop = MediaQuery.sizeOf(context).width >= 760;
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

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.swap_horiz_rounded),
            SizedBox(width: 10),
            Text(appDisplayName),
          ],
        ),
        actions: [
          _OnlineBadge(
            count:
                _controller.devices.where((d) => d.isOnline).length +
                _controller.onlineWebClients.length,
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: _DropOverlay(
        nativeWindow: widget.nativeWindow,
        child: desktop
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: _page.index,
                    onDestinationSelected: (index) =>
                        _open(_Page.values[index]),
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final page in _Page.values)
                        NavigationRailDestination(
                          icon: Icon(page.icon),
                          selectedIcon: Icon(page.selectedIcon),
                          label: Text(page.label),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
      bottomNavigationBar: desktop
          ? null
          : NavigationBar(
              selectedIndex: _page.index,
              onDestinationSelected: (index) => _open(_Page.values[index]),
              destinations: [
                for (final page in _Page.values)
                  NavigationDestination(
                    icon: Icon(page.icon),
                    selectedIcon: Icon(page.selectedIcon),
                    label: page.label,
                  ),
              ],
            ),
    );
  }
}

class _OnlineBadge extends StatelessWidget {
  const _OnlineBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text('$count 台在线'),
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
                          '松开鼠标，选择发送到哪台设备',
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
        '发送 ${files.paths.length} 个文件（${formatBytes(files.totalBytes)}）到',
      ),
      children: [
        for (final target in sorted)
          SimpleDialogOption(
            padding: EdgeInsets.zero,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.send),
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
              child: const Text('取消'),
            ),
          ),
        ),
      ],
    );
  }
}
