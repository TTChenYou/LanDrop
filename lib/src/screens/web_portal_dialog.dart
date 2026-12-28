import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../controller/lan_drop_controller.dart';
import '../l10n/l10n.dart';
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
      title: Text(context.l10n.webDialogTitle),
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
          child: Text(context.l10n.close),
        ),
      ],
    );
  }

  List<Widget> _qrSection(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final addresses = _controller.localAddresses;
    if (addresses.isEmpty) {
      return [
        EmptyCard(
          icon: Icons.wifi_off,
          title: l10n.noAddressTitle,
          message: l10n.noAddressMessage,
        ),
      ];
    }
    final selected = addresses.contains(_selected)
        ? _selected!
        : addresses.first;
    final url = _controller.webPortalUrl(selected.address);
    return [
      Text(l10n.scanInstruction),
      if (_controller.offersAndroidApp) ...[
        const SizedBox(height: 6),
        Text(
          l10n.androidAppHint,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
      const SizedBox(height: 14),
      if (addresses.length > 1) ...[
        DropdownButtonFormField<LocalAddress>(
          key: ValueKey(selected),
          initialValue: selected,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: l10n.computerIp,
            helperText: l10n.computerIpHelp,
            helperMaxLines: 3,
            prefixIcon: const Icon(Icons.lan_outlined),
          ),
          items: [
            for (final item in addresses)
              DropdownMenuItem(
                value: item,
                child: Text(
                  '${item.address} · ${item.interfaceName}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) => setState(() => _selected = value),
        ),
        const SizedBox(height: 14),
      ],
      Center(
        // Always dark on white: many cameras cannot read inverted codes.
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: QrImageView(
            data: url,
            size: 258,
            padding: const EdgeInsets.all(16),
            backgroundColor: Colors.white,
            errorCorrectionLevel: QrErrorCorrectLevel.M,
          ),
        ),
      ),
      const SizedBox(height: 10),
      SelectableText(
        url,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall,
      ),
      const SizedBox(height: 8),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        children: [
          TextButton.icon(
            onPressed: () => runGuarded(context, () async {
              await Clipboard.setData(ClipboardData(text: url));
              if (context.mounted) showMessage(context, l10n.addressCopied);
            }),
            icon: const Icon(Icons.copy),
            label: Text(l10n.copyAddress),
          ),
          TextButton.icon(
            onPressed: _controller.regenerateWebPairing,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.renewQr),
          ),
        ],
      ),
    ];
  }

  List<Widget> _clientsSection(BuildContext context) {
    final clients = _controller.onlineWebClients;
    return [
      Text(
        context.l10n.webClientsTitle(clients.length),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      if (clients.isEmpty) Text(context.l10n.webClientsEmpty),
      for (final client in clients)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const IconTile(icon: Icons.language, size: 36),
          title: Text(client.name),
          subtitle: Text(client.host),
        ),
    ];
  }

  List<Widget> _shareSection(BuildContext context) {
    final busy = _controller.busy;
    final shareCount = _controller.webShares.length;
    final l10n = context.l10n;
    return [
      Text(l10n.shareTitle, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 10),
      TextField(
        controller: _shareText,
        minLines: 2,
        maxLines: 5,
        decoration: InputDecoration(
          labelText: l10n.shareTextLabel,
          hintText: l10n.shareTextHint,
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
            label: Text(l10n.shareText),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : _sendFiles,
            icon: const Icon(Icons.attach_file),
            label: Text(l10n.shareFiles),
          ),
          if (shareCount > 0)
            TextButton.icon(
              onPressed: _controller.clearWebShares,
              icon: const Icon(Icons.delete_sweep_outlined),
              label: Text(l10n.stopSharing(shareCount)),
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
