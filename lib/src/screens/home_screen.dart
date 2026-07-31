import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as path;
import 'package:qr_flutter/qr_flutter.dart';

import '../app_info.dart';
import '../controller/lan_drop_controller.dart';
import '../models/device_endpoint.dart';
import '../models/pair_record.dart';
import '../models/transfer_group.dart';
import '../models/transfer_item.dart';
import '../utils/format.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final LanDropController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _page = 0;
  String? _targetId;
  String? _shownMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.handleAppResumed();
    }
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _showControllerMessage();
  }

  @override
  Widget build(BuildContext context) {
    _showControllerMessage();
    final pages = [
      _DevicesPage(
        controller: widget.controller,
        onSendTo: (device) {
          setState(() {
            _targetId = device.id;
            _page = 1;
          });
        },
      ),
      _SendPage(
        controller: widget.controller,
        targetId: _targetId,
        onTargetChanged: (value) => setState(() => _targetId = value),
      ),
      _InboxPage(controller: widget.controller),
      _SettingsPage(controller: widget.controller),
    ];
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 760;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.swap_horiz_rounded),
            SizedBox(width: 10),
            Text('近传 LanDrop'),
          ],
        ),
        actions: [
          _OnlineBadge(
            count:
                widget.controller.devices.where((d) => d.isOnline).length +
                widget.controller.webClients
                    .where((client) => client.isOnline)
                    .length,
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: desktop
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _page,
                  onDestinationSelected: (value) =>
                      setState(() => _page = value),
                  labelType: NavigationRailLabelType.all,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.devices_outlined),
                      selectedIcon: Icon(Icons.devices),
                      label: Text('设备'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.send_outlined),
                      selectedIcon: Icon(Icons.send),
                      label: Text('发送'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.inbox_outlined),
                      selectedIcon: Icon(Icons.inbox),
                      label: Text('收件箱'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings),
                      label: Text('设置'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: pages[_page]),
              ],
            )
          : pages[_page],
      bottomNavigationBar: desktop
          ? null
          : NavigationBar(
              selectedIndex: _page,
              onDestinationSelected: (value) => setState(() => _page = value),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.devices_outlined),
                  selectedIcon: Icon(Icons.devices),
                  label: '设备',
                ),
                NavigationDestination(
                  icon: Icon(Icons.send_outlined),
                  selectedIcon: Icon(Icons.send),
                  label: '发送',
                ),
                NavigationDestination(
                  icon: Icon(Icons.inbox_outlined),
                  selectedIcon: Icon(Icons.inbox),
                  label: '收件箱',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
                  label: '设置',
                ),
              ],
            ),
    );
  }

  void _showControllerMessage() {
    final message = widget.controller.lastError ?? widget.controller.lastNotice;
    if (message == null || message == _shownMessage) return;
    _shownMessage = message;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final isError = widget.controller.lastError != null;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: isError
                ? Theme.of(context).colorScheme.error
                : null,
          ),
        );
      widget.controller.consumeMessage(message);
      _shownMessage = null;
    });
  }
}

class _PageFrame extends StatelessWidget {
  const _PageFrame({
    required this.title,
    required this.subtitle,
    required this.child,
    this.action,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  ?action,
                ],
              ),
              const SizedBox(height: 24),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _DevicesPage extends StatelessWidget {
  const _DevicesPage({required this.controller, required this.onSendTo});

  final LanDropController controller;
  final ValueChanged<DeviceEndpoint> onSendTo;

  @override
  Widget build(BuildContext context) {
    final devices = controller.devices;
    return _PageFrame(
      title: '附近设备',
      subtitle: '两端保持应用打开，并连接同一个 Wi‑Fi 或局域网',
      action: OutlinedButton.icon(
        onPressed: () => _manualConnectDialog(context, controller),
        icon: const Icon(Icons.add_link),
        label: const Text('输入 IP'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PairCodeCard(controller: controller),
          const SizedBox(height: 12),
          _WebPortalCard(controller: controller),
          if (controller.discoveryWarning != null) ...[
            const SizedBox(height: 12),
            MaterialBanner(
              content: Text(controller.discoveryWarning!),
              leading: const Icon(Icons.wifi_off),
              actions: [
                TextButton(
                  onPressed: controller.busy
                      ? null
                      : () async {
                          try {
                            await controller.restartDiscovery();
                          } on Object {
                            // The controller reports the friendly error.
                          }
                        },
                  child: const Text('重试'),
                ),
                TextButton(
                  onPressed: () => _manualConnectDialog(context, controller),
                  child: const Text('输入 IP'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          Text('设备', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (devices.isEmpty)
            const _EmptyCard(
              icon: Icons.radar,
              title: '正在寻找设备',
              message: '请在另一台设备打开 LanDrop。若仍未出现，请尝试输入对方 IP。',
            )
          else
            ...devices.map(
              (device) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _DeviceCard(
                  device: device,
                  pair: controller.pairFor(device.id),
                  busy: controller.busy,
                  onPair: () => _pairDialog(context, controller, device),
                  onSend: () => onSendTo(device),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PairCodeCard extends StatelessWidget {
  const _PairCodeCard({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return Card(
      color: color.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 520;
            final code = Row(
              mainAxisSize: MainAxisSize.min,
              children: controller.pairCode.characters
                  .map(
                    (character) => Container(
                      width: 46,
                      height: 58,
                      margin: const EdgeInsets.only(right: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.surface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        character,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  )
                  .toList(),
            );
            final description = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '本机配对 code',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                const Text('在对方设备输入此 code，允许对方向本机发送。'),
              ],
            );
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  description,
                  const SizedBox(height: 16),
                  code,
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: controller.regeneratePairCode,
                    icon: const Icon(Icons.refresh),
                    label: const Text('换一个 code'),
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: description),
                code,
                IconButton(
                  tooltip: '换一个 code',
                  onPressed: controller.regeneratePairCode,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _WebPortalCard extends StatelessWidget {
  const _WebPortalCard({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final online = controller.webClients
        .where((client) => client.isOnline)
        .length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            CircleAvatar(
              radius: 25,
              backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
              child: const Icon(Icons.qr_code_2),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '扫码打开局域网页面',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    online == 0
                        ? 'iPhone 可直接用系统相机扫码，无需安装 IPA'
                        : '$online 个浏览器正在连接，可双向传递资料',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.tonalIcon(
              onPressed: controller.localIpAddresses.isEmpty
                  ? null
                  : () => _showWebPortalDialog(context, controller),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('显示二维码'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    required this.pair,
    required this.busy,
    required this.onPair,
    required this.onSend,
  });

  final DeviceEndpoint device;
  final PairRecord? pair;
  final bool busy;
  final VoidCallback onPair;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final status = switch (pair) {
      PairRecord(isMutual: true) => '双向已认证',
      PairRecord(canSend: true) => '你已认证，可向对方发送',
      PairRecord(peerCanSend: true) => '对方已认证，请验证对方',
      _ => '尚未认证',
    };
    final icon = switch (device.platform) {
      'windows' => Icons.computer,
      'android' => Icons.android,
      'ios' => Icons.phone_iphone,
      _ => Icons.devices_other,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(radius: 25, child: Icon(icon)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          device.name,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: device.isOnline ? Colors.green : Colors.grey,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${platformLabel(device.platform)} · $status',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    '${device.host}:${device.port}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (pair?.canSend == true)
                  FilledButton.icon(
                    onPressed: device.isOnline ? onSend : null,
                    icon: const Icon(Icons.send),
                    label: const Text('发送'),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: device.isOnline && !busy ? onPair : null,
                    icon: const Icon(Icons.pin),
                    label: const Text('输入 code'),
                  ),
                if (pair?.canSend == true)
                  IconButton(
                    tooltip: '输入或更新对方 code',
                    onPressed: device.isOnline && !busy ? onPair : null,
                    icon: const Icon(Icons.password),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SendPage extends StatefulWidget {
  const _SendPage({
    required this.controller,
    required this.targetId,
    required this.onTargetChanged,
  });

  final LanDropController controller;
  final String? targetId;
  final ValueChanged<String?> onTargetChanged;

  @override
  State<_SendPage> createState() => _SendPageState();
}

class _SendPageState extends State<_SendPage> {
  final _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final peers = widget.controller.sendableDevices;
    var selected = widget.targetId;
    if (!peers.any((peer) => peer.id == selected)) {
      selected = peers.isEmpty ? null : peers.first.id;
    }
    DeviceEndpoint? target;
    for (final peer in peers) {
      if (peer.id == selected) {
        target = peer;
        break;
      }
    }

    return _PageFrame(
      title: '发送',
      subtitle: '图片、文件和文字都只经过当前局域网',
      child: peers.isEmpty
          ? const _EmptyCard(
              icon: Icons.link_off,
              title: '还没有可发送的设备',
              message: '先到“设备”页输入对方显示的四位 code。',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  decoration: const InputDecoration(
                    labelText: '发送到',
                    prefixIcon: Icon(Icons.devices),
                  ),
                  items: peers
                      .map(
                        (peer) => DropdownMenuItem(
                          value: peer.id,
                          child: Text(
                            '${peer.name}${peer.isOnline ? '' : '（离线）'}',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: widget.onTargetChanged,
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '发送文字',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _textController,
                          minLines: 4,
                          maxLines: 10,
                          maxLength: 200000,
                          decoration: const InputDecoration(
                            hintText: '输入或粘贴文字、链接、代码片段…',
                            alignLabelWithHint: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.icon(
                            onPressed: target?.isOnline == true
                                ? () => _sendText(target!)
                                : null,
                            icon: const Icon(Icons.send),
                            label: const Text('发送文字'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '发送图片或文件',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        const Text('支持多选，单个文件最大 4 GB。'),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: target?.isOnline == true
                                  ? () => _pickImages(target!)
                                  : null,
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('从相册多选'),
                            ),
                            OutlinedButton.icon(
                              onPressed: target?.isOnline == true
                                  ? () => _pickFiles(target!)
                                  : null,
                              icon: const Icon(Icons.attach_file),
                              label: const Text('选择文件'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (widget.controller.transferProgress.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  ...widget.controller.transferProgress.entries.map(
                    (entry) => Card(
                      child: ListTile(
                        leading: const Icon(Icons.upload_file),
                        title: Text(path.basename(entry.key)),
                        subtitle: LinearProgressIndicator(value: entry.value),
                        trailing: Text('${(entry.value * 100).round()}%'),
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Future<void> _sendText(DeviceEndpoint target) async {
    try {
      await widget.controller.sendText(target, _textController.text);
      _textController.clear();
    } on Object catch (error) {
      _showError(error);
    }
  }

  Future<void> _pickImages(DeviceEndpoint target) async {
    try {
      final images = await ImagePicker().pickMultiImage();
      final paths = images
          .map((image) => image.path)
          .where((value) => value.isNotEmpty);
      if (paths.isNotEmpty) await widget.controller.sendFiles(target, paths);
    } on Object catch (error) {
      _showError(error);
    }
  }

  Future<void> _pickFiles(DeviceEndpoint target) async {
    try {
      final result = await FilePicker.pickFiles(allowMultiple: true);
      final paths = result?.files.map((file) => file.path).whereType<String>();
      if (paths != null && paths.isNotEmpty) {
        await widget.controller.sendFiles(target, paths);
      }
    } on Object catch (error) {
      _showError(error);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    if (widget.controller.lastError != null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(widget.controller.friendlyError(error)),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }
}

class _InboxPage extends StatelessWidget {
  const _InboxPage({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final groups = groupTransfersByDevice(controller.history);
    return _PageFrame(
      title: '收件箱',
      subtitle: groups.isEmpty
          ? '按设备和发送批次整理最近的 200 条记录'
          : '${groups.length} 个设备 · ${controller.history.length} 条记录',
      child: groups.isEmpty
          ? const _EmptyCard(
              icon: Icons.inbox_outlined,
              title: '还没有内容',
              message: '收到的文件和文字会出现在这里。',
            )
          : TransferInboxContent(
              history: controller.history,
              platformForPeer: (peerId) =>
                  controller.pairFor(peerId)?.peerPlatform,
            ),
    );
  }
}

class TransferInboxContent extends StatelessWidget {
  const TransferInboxContent({
    super.key,
    required this.history,
    required this.platformForPeer,
  });

  final List<TransferItem> history;
  final String? Function(String peerId) platformForPeer;

  @override
  Widget build(BuildContext context) {
    final groups = groupTransfersByDevice(history);
    return Column(
      children: groups
          .map(
            (group) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _DeviceHistoryCard(
                group: group,
                platform: platformForPeer(group.peerId),
              ),
            ),
          )
          .toList(),
    );
  }
}

class _DeviceHistoryCard extends StatelessWidget {
  const _DeviceHistoryCard({required this.group, required this.platform});

  final DeviceTransferGroup group;
  final String? platform;

  @override
  Widget build(BuildContext context) {
    final icon = group.peerId.startsWith('web:')
        ? Icons.language
        : switch (platform) {
            'windows' => Icons.computer,
            'android' => Icons.android,
            'ios' => Icons.phone_iphone,
            _ => Icons.devices_other,
          };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: true,
        maintainState: true,
        leading: CircleAvatar(child: Icon(icon)),
        title: Text(
          group.peerName,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${group.batches.length} 次传输 · ${group.itemCount} 项 · '
          '${formatTime(group.latest)}',
        ),
        children: [
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: group.batches
                  .map(
                    (batch) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _TransferBatchCard(batch: batch),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _TransferBatchCard extends StatelessWidget {
  const _TransferBatchCard({required this.batch});

  final TransferBatch batch;

  @override
  Widget build(BuildContext context) {
    final images = batch.items.where(isImageTransfer).toList();
    final texts = batch.items
        .where((item) => item.kind == TransferKind.text)
        .toList();
    final files = batch.items
        .where(
          (item) => item.kind == TransferKind.file && !isImageTransfer(item),
        )
        .toList();
    final received = batch.items.first.direction == TransferDirection.received;
    final totalBytes = batch.items.fold<int>(
      0,
      (total, item) => total + (item.size ?? 0),
    );
    final folderItem = batch.items
        .where((item) => item.filePath?.isNotEmpty == true)
        .firstOrNull;
    final label = received ? '收到' : '已发送';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  received
                      ? Icons.south_west_rounded
                      : Icons.north_east_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '$label ${batch.items.length} 项',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '${formatTime(batch.latest)}'
                  '${totalBytes == 0 ? '' : ' · ${formatBytes(totalBytes)}'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (Platform.isWindows && folderItem != null)
                  IconButton(
                    tooltip: '打开所在文件夹',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openContainingFolder(context, folderItem),
                    icon: const Icon(Icons.folder_open_outlined, size: 20),
                  ),
              ],
            ),
            if (images.isNotEmpty) ...[
              const SizedBox(height: 12),
              _PhotoMosaic(images: images),
            ],
            if (texts.isNotEmpty) ...[
              const SizedBox(height: 10),
              ...texts.map((item) => _BatchTextItem(item: item)),
            ],
            if (files.isNotEmpty) ...[
              const SizedBox(height: 8),
              ...files.map((item) => _BatchFileItem(item: item)),
            ],
          ],
        ),
      ),
    );
  }
}

class _PhotoMosaic extends StatelessWidget {
  const _PhotoMosaic({required this.images});

  final List<TransferItem> images;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final visible = images.take(6).toList();
        final columns = visible.length == 1
            ? 1
            : math.min(
                visible.length,
                constraints.maxWidth >= 720
                    ? 4
                    : constraints.maxWidth >= 460
                    ? 3
                    : 2,
              );
        final rows = (visible.length / columns).ceil();
        final galleryWidth = visible.length == 1
            ? math.min(constraints.maxWidth, 460.0)
            : constraints.maxWidth;
        final tileWidth = (galleryWidth - (columns - 1) * 6) / columns;
        final tileHeight = visible.length == 1
            ? math.min(tileWidth * 0.68, 290.0)
            : tileWidth;

        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: galleryWidth,
            height: rows * tileHeight + (rows - 1) * 6,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: tileWidth / tileHeight,
              ),
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final hiddenCount = images.length - visible.length;
                return _PhotoTile(
                  item: visible[index],
                  moreCount: index == visible.length - 1 ? hiddenCount : 0,
                  onShowAll: hiddenCount > 0
                      ? () => _showImageGallery(context, images)
                      : null,
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.item,
    required this.moreCount,
    required this.onShowAll,
  });

  final TransferItem item;
  final int moreCount;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) {
    final path = item.filePath;
    final file = path == null ? null : File(path);
    final exists = file?.existsSync() == true;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: moreCount > 0
            ? onShowAll
            : exists
            ? () => OpenFilex.open(file!.path)
            : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (exists)
              Image.file(
                file!,
                fit: BoxFit.cover,
                cacheWidth: 700,
                errorBuilder: (_, _, _) => const _MissingPhoto(),
              )
            else
              const _MissingPhoto(),
            Positioned(
              left: 9,
              right: 9,
              bottom: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.58),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  child: Text(
                    item.fileName ?? '图片',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
            ),
            if (moreCount > 0)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.48),
                child: Center(
                  child: Text(
                    '+$moreCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MissingPhoto extends StatelessWidget {
  const _MissingPhoto();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _BatchTextItem extends StatelessWidget {
  const _BatchTextItem({required this.item});

  final TransferItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              item.text ?? '',
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: '复制',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: item.text ?? ''));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('已复制')));
            },
            icon: const Icon(Icons.copy, size: 20),
          ),
        ],
      ),
    );
  }
}

class _BatchFileItem extends StatelessWidget {
  const _BatchFileItem({required this.item});

  final TransferItem item;

  @override
  Widget build(BuildContext context) {
    final file = item.filePath == null ? null : File(item.filePath!);
    final exists = file?.existsSync() == true;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const CircleAvatar(
        child: Icon(Icons.insert_drive_file_outlined, size: 20),
      ),
      title: Text(
        item.fileName ?? '文件',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: item.size == null ? null : Text(formatBytes(item.size)),
      trailing: Wrap(
        spacing: 2,
        children: [
          if (Platform.isWindows)
            IconButton(
              tooltip: '打开所在文件夹',
              onPressed: () => _openContainingFolder(context, item),
              icon: const Icon(Icons.folder_open_outlined),
            ),
          IconButton(
            tooltip: '打开文件',
            onPressed: exists ? () => OpenFilex.open(file!.path) : null,
            icon: const Icon(Icons.open_in_new),
          ),
        ],
      ),
    );
  }
}

Future<void> _openContainingFolder(
  BuildContext context,
  TransferItem item,
) async {
  final filePath = item.filePath;
  if (filePath == null || filePath.isEmpty) return;
  final directory = File(filePath).parent;
  if (!await directory.exists()) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('文件所在目录不存在')));
    return;
  }
  try {
    if (Platform.isWindows) {
      await Process.start('explorer.exe', [
        directory.path,
      ], mode: ProcessStartMode.detached);
    } else {
      await OpenFilex.open(directory.path);
    }
  } on Object {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('无法打开文件夹')));
  }
}

Future<void> _showImageGallery(
  BuildContext context,
  List<TransferItem> images,
) {
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 700),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${images.length} 张照片',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 230,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: images.length,
                itemBuilder: (context, index) => _PhotoTile(
                  item: images[index],
                  moreCount: 0,
                  onShowAll: null,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({required this.controller});

  final LanDropController controller;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.controller.identity.name,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _PageFrame(
      title: '设置',
      subtitle: '设备身份、存储和配对管理',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('本机', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _nameController,
                    maxLength: 40,
                    decoration: const InputDecoration(
                      labelText: '设备名称',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: () async {
                        try {
                          await widget.controller.updateDeviceName(
                            _nameController.text,
                          );
                        } on Object catch (error) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                widget.controller.friendlyError(error),
                              ),
                            ),
                          );
                        }
                      },
                      child: const Text('保存'),
                    ),
                  ),
                  const Divider(height: 32),
                  _InfoRow(
                    label: '接收目录',
                    value: widget.controller.inboxPath ?? '—',
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<List<String>>(
                    future: widget.controller.localAddresses(),
                    builder: (context, snapshot) => _InfoRow(
                      label: '本机 IP',
                      value: (snapshot.data ?? const [])
                          .join('、')
                          .ifEmpty('正在获取…'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: '传输端口',
                    value: widget.controller.serverPort.toString(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        'assets/landrop_icon.png',
                        width: 64,
                        height: 64,
                      ),
                    ),
                    title: Text(
                      appDisplayName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    subtitle: const Text(
                      '版本 $appVersion（$appBuildNumber）\n'
                      '轻量、私有的局域网文件与文字互传',
                    ),
                    isThreeLine: true,
                  ),
                  const Divider(height: 24),
                  const _InfoRow(label: '作者', value: appAuthor),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(width: 86, child: Text('邮箱')),
                      const Expanded(child: SelectableText(appAuthorEmail)),
                      IconButton(
                        tooltip: '复制邮箱',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          Clipboard.setData(
                            const ClipboardData(text: appAuthorEmail),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('作者邮箱已复制')),
                          );
                        },
                        icon: const Icon(Icons.copy, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    appCopyright,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('已配对设备', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  if (widget.controller.pairs.isEmpty)
                    const Text('暂无')
                  else
                    ...widget.controller.pairs.map(
                      (pair) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.verified_user_outlined),
                        title: Text(pair.peerName),
                        subtitle: Text(
                          pair.isMutual
                              ? '双向已认证'
                              : pair.canSend
                              ? '你可以向对方发送'
                              : '对方可以向你发送',
                        ),
                        trailing: IconButton(
                          tooltip: '解除配对',
                          icon: const Icon(Icons.link_off),
                          onPressed: () => _confirmUnpair(context, pair),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('隐私与网络', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 10),
                  const Text(
                    '内容不会上传云端。四位 code 仅用于首次授权，之后使用随机令牌。'
                    '请只在可信局域网使用；传输流量本身未加密。',
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () => _confirmClearHistory(context),
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: const Text('清空收发记录'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmUnpair(BuildContext context, PairRecord pair) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('解除配对？'),
        content: Text('将移除与 ${pair.peerName} 的认证令牌。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('解除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await widget.controller.unpair(pair.peerId);
      } on Object catch (error) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.controller.friendlyError(error))),
        );
      }
    }
  }

  Future<void> _confirmClearHistory(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空记录？'),
        content: const Text('记录会清空，但已接收的文件不会被删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await widget.controller.clearHistory();
      } on Object catch (error) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.controller.friendlyError(error))),
        );
      }
    }
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 86,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: SelectableText(value)),
      ],
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 42),
        child: Column(
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 14),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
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

Future<void> _showWebPortalDialog(
  BuildContext context,
  LanDropController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (context) => _WebPortalDialog(controller: controller),
  );
}

class _WebPortalDialog extends StatefulWidget {
  const _WebPortalDialog({required this.controller});

  final LanDropController controller;

  @override
  State<_WebPortalDialog> createState() => _WebPortalDialogState();
}

class _WebPortalDialogState extends State<_WebPortalDialog> {
  final _shareTextController = TextEditingController();
  String? _selectedAddress;

  @override
  void initState() {
    super.initState();
    _selectedAddress = widget.controller.localIpAddresses.firstOrNull;
  }

  @override
  void dispose() {
    _shareTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final addresses = widget.controller.localIpAddresses;
        final selectedAddress = addresses.contains(_selectedAddress)
            ? _selectedAddress
            : addresses.firstOrNull;
        final url = selectedAddress == null
            ? null
            : widget.controller.webPortalUrl(selectedAddress);
        final onlineClients = widget.controller.webClients
            .where((client) => client.isOnline)
            .toList();

        return AlertDialog(
          title: const Text('扫码配对与网页传输'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('手机连接同一个 Wi‑Fi 后，用系统相机扫描二维码。二维码中的随机密钥会自动完成网页配对。'),
                  const SizedBox(height: 14),
                  if (addresses.length > 1)
                    DropdownButtonFormField<String>(
                      initialValue: selectedAddress,
                      decoration: const InputDecoration(
                        labelText: '电脑局域网 IP',
                        prefixIcon: Icon(Icons.lan_outlined),
                      ),
                      items: addresses
                          .map(
                            (address) => DropdownMenuItem(
                              value: address,
                              child: Text(address),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _selectedAddress = value),
                    ),
                  if (addresses.length > 1) const SizedBox(height: 14),
                  if (url == null)
                    const _EmptyCard(
                      icon: Icons.wifi_off,
                      title: '没有可用的局域网地址',
                      message: '请先连接 Wi‑Fi 或有线局域网，然后重启应用。',
                    )
                  else ...[
                    Center(
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(10),
                        child: QrImageView(
                          data: url,
                          size: 238,
                          backgroundColor: Colors.white,
                          errorCorrectionLevel: QrErrorCorrectLevel.M,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SelectableText(
                      url,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: url));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('网页地址已复制')),
                            );
                          },
                          icon: const Icon(Icons.copy),
                          label: const Text('复制地址'),
                        ),
                        TextButton.icon(
                          onPressed: widget.controller.regenerateWebPairing,
                          icon: const Icon(Icons.refresh),
                          label: const Text('更新二维码'),
                        ),
                      ],
                    ),
                  ],
                  const Divider(height: 32),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '网页连接',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Text('${onlineClients.length} 个在线'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (onlineClients.isEmpty)
                    const Text('扫码后，手机浏览器会显示在这里。')
                  else
                    ...onlineClients.map(
                      (client) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.phone_iphone),
                        title: Text(client.name),
                        subtitle: Text(client.host),
                        trailing: const Icon(
                          Icons.circle,
                          color: Colors.green,
                          size: 10,
                        ),
                      ),
                    ),
                  const Divider(height: 32),
                  Text(
                    '电脑共享到手机网页',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _shareTextController,
                    minLines: 2,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: '共享文字',
                      hintText: '手机网页会自动刷新并显示',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: widget.controller.busy ? null : _shareText,
                        icon: const Icon(Icons.text_snippet_outlined),
                        label: const Text('共享文字'),
                      ),
                      OutlinedButton.icon(
                        onPressed: widget.controller.busy ? null : _shareFiles,
                        icon: const Icon(Icons.attach_file),
                        label: const Text('共享文件'),
                      ),
                      if (widget.controller.webShares.isNotEmpty)
                        TextButton.icon(
                          onPressed: widget.controller.clearWebShares,
                          icon: const Icon(Icons.delete_sweep_outlined),
                          label: Text(
                            '清空 ${widget.controller.webShares.length} 项',
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _shareText() async {
    try {
      await widget.controller.shareWebText(_shareTextController.text);
      _shareTextController.clear();
    } on Object catch (error) {
      _showPortalError(error);
    }
  }

  Future<void> _shareFiles() async {
    try {
      final result = await FilePicker.pickFiles(allowMultiple: true);
      final paths = result?.files.map((file) => file.path).whereType<String>();
      if (paths != null && paths.isNotEmpty) {
        await widget.controller.shareWebFiles(paths);
      }
    } on Object catch (error) {
      _showPortalError(error);
    }
  }

  void _showPortalError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(widget.controller.friendlyError(error)),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }
}

Future<void> _pairDialog(
  BuildContext context,
  LanDropController controller,
  DeviceEndpoint peer,
) async {
  final input = TextEditingController();
  final code = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('验证 ${peer.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('输入对方屏幕上显示的四位 code。'),
          const SizedBox(height: 14),
          TextField(
            controller: input,
            autofocus: true,
            maxLength: 4,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (value) {
              if (value.length == 4) Navigator.pop(context, value);
            },
            decoration: const InputDecoration(
              labelText: '四位 code',
              prefixIcon: Icon(Icons.pin),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, input.text),
          child: const Text('验证'),
        ),
      ],
    ),
  );
  input.dispose();
  if (code == null || !context.mounted) return;
  try {
    await controller.pair(peer, code);
  } on Object catch (error) {
    if (!context.mounted) return;
    if (controller.lastError != null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(controller.friendlyError(error)),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }
}

Future<void> _manualConnectDialog(
  BuildContext context,
  LanDropController controller,
) async {
  final input = TextEditingController();
  final host = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('输入设备 IP'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('在对方“设置”页查看 IP。默认端口为 40442。'),
          const SizedBox(height: 14),
          TextField(
            controller: input,
            autofocus: true,
            keyboardType: TextInputType.url,
            onSubmitted: (value) => Navigator.pop(context, value),
            decoration: const InputDecoration(
              labelText: 'IP 地址',
              hintText: '例如 192.168.1.25',
              prefixIcon: Icon(Icons.lan_outlined),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, input.text),
          child: const Text('连接'),
        ),
      ],
    ),
  );
  input.dispose();
  if (host == null || host.trim().isEmpty || !context.mounted) return;
  try {
    await controller.addManualHost(host);
  } on Object catch (error) {
    if (!context.mounted) return;
    if (controller.lastError != null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(controller.friendlyError(error)),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
