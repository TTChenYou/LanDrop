import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../controller/lan_drop_controller.dart';
import '../services/local_network.dart';
import '../widgets/common.dart';
import '../widgets/feedback.dart';

Future<void> showWebPortalDialog(
  BuildContext context,
  LanDropController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => _WebPortalDialog(controller: controller),
  );
}

class _WebPortalDialog extends StatefulWidget {
  const _WebPortalDialog({required this.controller});

  final LanDropController controller;

  @override
  State<_WebPortalDialog> createState() => _WebPortalDialogState();
}

class _WebPortalDialogState extends State<_WebPortalDialog> {
  final _shareText = TextEditingController();
  LocalAddress? _selected;

  LanDropController get _controller => widget.controller;

  @override
  void dispose() {
    _shareText.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('扫码配对与网页传输'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._qrSection(context),
                const Divider(height: 32),
                ..._clientsSection(context),
                const Divider(height: 32),
                ..._shareSection(context),
              ],
            ),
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
  }

  List<Widget> _qrSection(BuildContext context) {
    final addresses = _controller.localAddresses;
    if (addresses.isEmpty) {
      return const [
        EmptyCard(
          icon: Icons.wifi_off,
          title: '没有可用的局域网地址',
          message: '连接 Wi‑Fi 或有线局域网后，二维码会自动出现。',
        ),
      ];
    }
    final selected = addresses.contains(_selected)
        ? _selected!
        : addresses.first;
    final url = _controller.webPortalUrl(selected.address);
    return [
      const Text('手机连接同一个 Wi‑Fi 后，用系统相机扫描二维码即可完成配对。'),
      const SizedBox(height: 14),
      if (addresses.length > 1) ...[
        DropdownButtonFormField<LocalAddress>(
          key: ValueKey(selected),
          initialValue: selected,
          decoration: const InputDecoration(
            labelText: '电脑局域网 IP',
            helperText: '手机打不开网页时，换一个与手机同网段的地址',
            prefixIcon: Icon(Icons.lan_outlined),
          ),
          items: [
            for (final item in addresses)
              DropdownMenuItem(
                value: item,
                child: Text('${item.address}（${item.interfaceName}）'),
              ),
          ],
          onChanged: (value) => setState(() => _selected = value),
        ),
        const SizedBox(height: 14),
      ],
      Center(
        child: QrImageView(
          data: url,
          size: 258,
          padding: const EdgeInsets.all(10),
          backgroundColor: Colors.white,
          errorCorrectionLevel: QrErrorCorrectLevel.M,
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
            onPressed: () => runGuarded(context, () async {
              await Clipboard.setData(ClipboardData(text: url));
              if (context.mounted) showMessage(context, '网页地址已复制');
            }),
            icon: const Icon(Icons.copy),
            label: const Text('复制地址'),
          ),
          TextButton.icon(
            onPressed: _controller.regenerateWebPairing,
            icon: const Icon(Icons.refresh),
            label: const Text('更新二维码'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _clientsSection(BuildContext context) {
    final clients = _controller.onlineWebClients;
    return [
      Text(
        '网页连接 · ${clients.length} 个在线',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      if (clients.isEmpty) const Text('扫码后，手机浏览器会显示在这里。'),
      for (final client in clients)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.language),
          title: Text(client.name),
          subtitle: Text(client.host),
        ),
    ];
  }

  List<Widget> _shareSection(BuildContext context) {
    final busy = _controller.busy;
    final shareCount = _controller.webShares.length;
    return [
      Text('电脑共享到手机网页', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 10),
      TextField(
        controller: _shareText,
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
            onPressed: busy ? null : _sendText,
            icon: const Icon(Icons.text_snippet_outlined),
            label: const Text('共享文字'),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : _sendFiles,
            icon: const Icon(Icons.attach_file),
            label: const Text('共享文件'),
          ),
          if (shareCount > 0)
            TextButton.icon(
              onPressed: _controller.clearWebShares,
              icon: const Icon(Icons.delete_sweep_outlined),
              label: Text('停止共享 $shareCount 项'),
            ),
        ],
      ),
    ];
  }

  Future<void> _sendText() async {
    final shared = await runGuarded(
      context,
      () => _controller.shareWebText(_shareText.text),
    );
    if (shared) _shareText.clear();
  }

  Future<void> _sendFiles() {
    return runGuarded(context, () async {
      final result = await FilePicker.pickFiles(allowMultiple: true);
      final paths = result?.paths.nonNulls.toList() ?? const [];
      if (paths.isNotEmpty) await _controller.shareWebFiles(paths);
    });
  }
}
