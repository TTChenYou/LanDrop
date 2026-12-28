import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/lan_drop_controller.dart';
import '../models/device_endpoint.dart';
import '../models/pair_record.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/feedback.dart';
import 'web_portal_dialog.dart';

class DevicesPage extends StatelessWidget {
  const DevicesPage({
    super.key,
    required this.controller,
    required this.onSendTo,
  });

  final LanDropController controller;
  final ValueChanged<DeviceEndpoint> onSendTo;

  @override
  Widget build(BuildContext context) {
    final devices = controller.devices;
    return PageFrame(
      title: '附近设备',
      subtitle: '两端保持应用打开，并连接同一个 Wi‑Fi 或局域网',
      action: OutlinedButton.icon(
        onPressed: controller.busy ? null : () => _connectByAddress(context),
        icon: const Icon(Icons.add_link),
        label: const Text('输入 IP'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PairCodeCard(controller: controller),
          const SizedBox(height: 12),
          _WebPortalCard(controller: controller),
          if (controller.discoveryWarning case final warning?) ...[
            const SizedBox(height: 12),
            MaterialBanner(
              content: Text('部分自动发现方式不可用，仍可扫码或输入 IP。\n$warning'),
              leading: const Icon(Icons.wifi_off),
              actions: [
                TextButton(
                  onPressed: controller.busy
                      ? null
                      : () => runGuarded(context, controller.restartDiscovery),
                  child: const Text('重试'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          Text('设备', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (devices.isEmpty)
            const EmptyCard(
              icon: Icons.radar,
              title: '正在寻找设备',
              message: '请在另一台设备打开 LanDrop。若仍未出现，请尝试输入对方 IP。',
            )
          else
            for (final device in devices)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _DeviceCard(
                  device: device,
                  pair: controller.pairFor(device.id),
                  busy: controller.busy,
                  onPair: () => _enterCode(context, device),
                  onSend: () => onSendTo(device),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _enterCode(BuildContext context, DeviceEndpoint peer) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _InputDialog(
        title: '验证 ${peer.name}',
        description: '输入对方屏幕上显示的四位 code。',
        label: '四位 code',
        icon: Icons.pin,
        action: '验证',
        maxLength: 4,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        isValid: (value) => value.length == 4,
      ),
    );
    if (code == null || !context.mounted) return;
    await runGuarded(context, () => controller.pair(peer, code));
  }

  Future<void> _connectByAddress(BuildContext context) async {
    final host = await showDialog<String>(
      context: context,
      builder: (_) => _InputDialog(
        title: '输入设备 IP',
        description: '在对方“设置”页查看 IP 和端口。端口为 40442 时可以省略。',
        label: 'IP 地址',
        hint: '例如 192.168.1.25',
        icon: Icons.lan_outlined,
        action: '连接',
        keyboardType: TextInputType.url,
        isValid: (value) => value.trim().isNotEmpty,
      ),
    );
    if (host == null || !context.mounted) return;
    await runGuarded(context, () => controller.addManualHost(host));
  }
}

class _InputDialog extends StatefulWidget {
  const _InputDialog({
    required this.title,
    required this.description,
    required this.label,
    required this.icon,
    required this.action,
    required this.isValid,
    this.hint,
    this.maxLength,
    this.keyboardType,
    this.inputFormatters,
  });

  final String title;
  final String description;
  final String label;
  final String? hint;
  final IconData icon;
  final String action;
  final int? maxLength;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool Function(String value) isValid;

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.isValid(_input.text)) Navigator.pop(context, _input.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.description),
          const SizedBox(height: 14),
          TextField(
            controller: _input,
            autofocus: true,
            maxLength: widget.maxLength,
            keyboardType: widget.keyboardType,
            inputFormatters: widget.inputFormatters,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: widget.hint,
              prefixIcon: Icon(widget.icon),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ListenableBuilder(
          listenable: _input,
          builder: (context, _) => FilledButton(
            onPressed: widget.isValid(_input.text) ? _submit : null,
            child: Text(widget.action),
          ),
        ),
      ],
    );
  }
}

class _PairCodeCard extends StatelessWidget {
  const _PairCodeCard({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locked = controller.isPairingLocked;
    final digits = Semantics(
      label: '本机 code ${controller.pairCode.split('').join(' ')}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final character in controller.pairCode.split(''))
            Container(
              width: 46,
              height: 58,
              margin: const EdgeInsets.only(right: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                character,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: locked ? colors.outline : null,
                ),
              ),
            ),
        ],
      ),
    );
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('本机配对 code', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          locked ? '有设备多次输错，配对已暂停。换一个 code 即可恢复。' : '在对方设备输入此 code，允许对方向本机发送。',
          style: locked ? TextStyle(color: colors.error) : null,
        ),
      ],
    );
    return Card(
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 520
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    description,
                    const SizedBox(height: 16),
                    digits,
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: controller.regeneratePairCode,
                      icon: const Icon(Icons.refresh),
                      label: const Text('换一个 code'),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: description),
                    digits,
                    IconButton(
                      tooltip: '换一个 code',
                      onPressed: controller.regeneratePairCode,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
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
    final theme = Theme.of(context);
    final online = controller.onlineWebClients.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            CircleAvatar(
              radius: 25,
              backgroundColor: theme.colorScheme.secondaryContainer,
              child: const Icon(Icons.qr_code_2),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('扫码打开局域网页面', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 3),
                  Text(
                    online == 0
                        ? 'iPhone 可直接用系统相机扫码，无需安装 IPA'
                        : '$online 个浏览器正在连接，可双向传递资料',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.tonalIcon(
              onPressed: controller.localAddresses.isEmpty
                  ? null
                  : () => showWebPortalDialog(context, controller),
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
    final theme = Theme.of(context);
    final canSend = pair?.canSend == true;
    final status = switch (pair) {
      PairRecord(isMutual: true) => '双向已认证',
      PairRecord(canSend: true) => '你已认证，可向对方发送',
      PairRecord(peerCanSend: true) => '对方已认证，请验证对方',
      _ => '尚未认证',
    };
    final pairAction = device.isOnline && !busy ? onPair : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 25,
              child: Icon(platformIcon(device.platform)),
            ),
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
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.circle,
                        size: 9,
                        color: device.isOnline ? Colors.green : Colors.grey,
                        semanticLabel: device.isOnline ? '在线' : '离线',
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${platformLabel(device.platform)} · $status',
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    device.isOnline
                        ? device.address
                        : '离线 · 上次在 ${device.address}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (canSend) ...[
              FilledButton.icon(
                onPressed: device.isOnline ? onSend : null,
                icon: const Icon(Icons.send),
                label: const Text('发送'),
              ),
              IconButton(
                tooltip: '重新输入对方 code',
                onPressed: pairAction,
                icon: const Icon(Icons.password),
              ),
            ] else
              FilledButton.tonalIcon(
                onPressed: pairAction,
                icon: const Icon(Icons.pin),
                label: const Text('输入 code'),
              ),
          ],
        ),
      ),
    );
  }
}
