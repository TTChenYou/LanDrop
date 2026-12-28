import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_info.dart';
import '../controller/lan_drop_controller.dart';
import '../models/pair_record.dart';
import '../services/network_constants.dart';
import '../services/settings_store.dart';
import '../widgets/common.dart';
import '../widgets/feedback.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final LanDropController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final _name = TextEditingController(text: _controller.identity.name);

  LanDropController get _controller => widget.controller;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: '设置',
      subtitle: '设备身份、存储和配对管理',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _deviceCard(context),
          if (Platform.isWindows) _windowsCard(),
          _pairsCard(context),
          _privacyCard(context),
          _aboutCard(context),
        ],
      ),
    );
  }

  Widget _deviceCard(BuildContext context) {
    final addresses = _controller.localAddresses;
    final port = _controller.serverPort;
    return SectionCard(
      title: '本机',
      children: [
        TextField(
          controller: _name,
          maxLength: 40,
          onSubmitted: (_) => _saveName(context),
          decoration: const InputDecoration(
            labelText: '设备名称',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: () => _saveName(context),
            child: const Text('保存'),
          ),
        ),
        const Divider(height: 32),
        InfoRow(
          label: '本机 IP',
          value: addresses.isEmpty
              ? '未连接局域网'
              : addresses.map((item) => item.address).join('、'),
        ),
        InfoRow(
          label: '传输端口',
          value: port == NetworkConstants.transferPort
              ? '$port'
              : '$port（默认端口被占用，输入 IP 时请带上端口）',
        ),
        InfoRow(label: '接收目录', value: _controller.inboxPath ?? '—'),
        if (Platform.isWindows)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              if (_controller.settings.inboxPath != null)
                TextButton(
                  onPressed: () =>
                      runGuarded(context, () => _controller.changeInbox(null)),
                  child: const Text('恢复默认'),
                ),
              OutlinedButton.icon(
                onPressed: () => _chooseInbox(context),
                icon: const Icon(Icons.folder_outlined),
                label: const Text('更改接收目录'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _windowsCard() {
    return SectionCard(
      title: '点击关闭按钮时',
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<CloseBehavior>(
            segments: const [
              ButtonSegment(value: CloseBehavior.ask, label: Text('每次询问')),
              ButtonSegment(value: CloseBehavior.tray, label: Text('最小化到托盘')),
              ButtonSegment(value: CloseBehavior.exit, label: Text('退出程序')),
            ],
            selected: {_controller.settings.closeBehavior},
            onSelectionChanged: (value) => runGuarded(
              context,
              () => _controller.changeCloseBehavior(value.single),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pairsCard(BuildContext context) {
    final pairs = _controller.pairs;
    return SectionCard(
      title: '已配对设备',
      children: [
        if (pairs.isEmpty) const Text('暂无'),
        for (final pair in pairs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(platformIcon(pair.peerPlatform)),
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
              onPressed: () => _unpair(context, pair),
            ),
          ),
      ],
    );
  }

  Widget _privacyCard(BuildContext context) {
    return SectionCard(
      title: '隐私与网络',
      children: [
        const Text(
          '内容不会上传云端。四位 code 仅用于首次授权，之后使用随机令牌，'
          '每次发送前还会核对对方身份。传输流量本身未加密，请只在可信局域网使用。',
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _controller.history.isEmpty
                ? null
                : () => _clearHistory(context),
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('清空收发记录'),
          ),
        ),
      ],
    );
  }

  Widget _aboutCard(BuildContext context) {
    return SectionCard(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.asset(
              'assets/landrop_icon.png',
              width: 56,
              height: 56,
              cacheWidth: 168,
            ),
          ),
          title: const Text(appDisplayName),
          subtitle: const Text('版本 $appVersion（$appBuildNumber）'),
        ),
        const Divider(height: 24),
        const InfoRow(label: '作者', value: appAuthor),
        InfoRow(
          label: '邮箱',
          value: appAuthorEmail,
          trailing: IconButton(
            tooltip: '复制邮箱',
            visualDensity: VisualDensity.compact,
            onPressed: () => runGuarded(context, () async {
              await Clipboard.setData(
                const ClipboardData(text: appAuthorEmail),
              );
              if (context.mounted) showMessage(context, '作者邮箱已复制');
            }),
            icon: const Icon(Icons.copy, size: 20),
          ),
        ),
        Text(appCopyright, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Future<void> _saveName(BuildContext context) =>
      runGuarded(context, () => _controller.updateDeviceName(_name.text));

  Future<void> _chooseInbox(BuildContext context) {
    return runGuarded(context, () async {
      final chosen = await FilePicker.getDirectoryPath(
        dialogTitle: '选择接收目录',
        initialDirectory: _controller.inboxPath,
      );
      if (chosen != null) await _controller.changeInbox(chosen);
    });
  }

  Future<void> _unpair(BuildContext context, PairRecord pair) async {
    final confirmed = await confirm(
      context,
      title: '解除配对？',
      message: '将移除与 ${pair.peerName} 的认证，之后需要重新输入 code。',
      action: '解除',
    );
    if (!confirmed || !context.mounted) return;
    await runGuarded(context, () => _controller.unpair(pair.peerId));
  }

  Future<void> _clearHistory(BuildContext context) async {
    final confirmed = await confirm(
      context,
      title: '清空记录？',
      message: '记录会清空，但已接收的文件不会被删除。',
      action: '清空',
    );
    if (!confirmed || !context.mounted) return;
    await runGuarded(context, _controller.clearHistory);
  }
}
