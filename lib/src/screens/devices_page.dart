import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/lan_drop_controller.dart';
import '../l10n/l10n.dart';
import '../models/device_endpoint.dart';
import '../models/pair_record.dart';
import '../theme/app_theme.dart';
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
    final l10n = context.l10n;
    final devices = controller.devices;
    final warnings = controller.discoveryWarnings;
    return PageFrame(
      title: l10n.nearbyDevices,
      subtitle: l10n.devicesSubtitle,
      action: OutlinedButton.icon(
        onPressed: controller.busy ? null : () => _connectByAddress(context),
        icon: const Icon(Icons.add_link),
        label: Text(l10n.enterIp),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ConnectCards(controller: controller),
          if (warnings.isNotEmpty) ...[
            const SizedBox(height: 14),
            _DiscoveryWarning(controller: controller, warnings: warnings),
          ],
          const SizedBox(height: 26),
          Text(
            l10n.devicesHeading,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          if (devices.isEmpty)
            EmptyCard(
              icon: Icons.radar,
              title: l10n.searchingTitle,
              message: l10n.searchingMessage,
            )
          else
            for (final device in devices)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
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
    final l10n = context.l10n;
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _InputDialog(
        title: l10n.verifyTitle(peer.name),
        description: l10n.verifyMessage,
        label: l10n.codeLabel,
        icon: Icons.pin,
        action: l10n.verifyAction,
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
    final l10n = context.l10n;
    final host = await showDialog<String>(
      context: context,
      builder: (_) => _InputDialog(
        title: l10n.ipDialogTitle,
        description: l10n.ipDialogMessage,
        label: l10n.ipLabel,
        hint: l10n.ipHint,
        icon: Icons.lan_outlined,
        action: l10n.connect,
        keyboardType: TextInputType.url,
        isValid: (value) => value.trim().isNotEmpty,
      ),
    );
    if (host == null || !context.mounted) return;
    await runGuarded(context, () => controller.addManualHost(host));
  }
}

/// The two ways to connect: the code for apps, the QR code for browsers.
class _ConnectCards extends StatelessWidget {
  const _ConnectCards({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final code = _PairCodeCard(controller: controller);
    final web = _WebPortalCard(controller: controller);
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 720
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [code, web],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  Expanded(flex: 3, child: code),
                  Expanded(flex: 2, child: web),
                ],
              ),
            ),
    );
  }
}

class _DiscoveryWarning extends StatelessWidget {
  const _DiscoveryWarning({required this.controller, required this.warnings});

  final LanDropController controller;
  final List<LocalizedText> warnings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final detail = warnings.map((warning) => warning(l10n)).join('\n');
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          spacing: 12,
          children: [
            Icon(Icons.wifi_off, color: Theme.of(context).colorScheme.error),
            Expanded(child: Text(l10n.discoveryWarning(detail))),
            TextButton(
              onPressed: controller.busy
                  ? null
                  : () => runGuarded(context, controller.restartDiscovery),
              child: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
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
          child: Text(context.l10n.cancel),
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

/// The code other devices need, on the gradient of the app icon.
class _PairCodeCard extends StatelessWidget {
  const _PairCodeCard({required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final palette = AppPalette.of(context);
    final l10n = context.l10n;
    final locked = controller.isPairingLocked;
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 12, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.heroStart, palette.heroEnd],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.pairCodeTitle,
                  style: text.titleMedium?.copyWith(color: Colors.white),
                ),
              ),
              IconButton(
                tooltip: l10n.newCode,
                color: Colors.white,
                onPressed: controller.regeneratePairCode,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Semantics(
            label: l10n.pairCodeSemantics(
              controller.pairCode.split('').join(' '),
            ),
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                for (final digit in controller.pairCode.split(''))
                  Container(
                    width: 54,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Text(
                      digit,
                      style: text.headlineMedium?.copyWith(
                        fontSize: 32,
                        color: Colors.white.withValues(alpha: locked ? 0.4 : 1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Text(
              locked ? l10n.pairCodeLocked : l10n.pairCodeMessage,
              style: TextStyle(
                color: locked
                    ? const Color(0xFFFFD9A8)
                    : Colors.white.withValues(alpha: 0.86),
              ),
            ),
          ),
        ],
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
    final l10n = context.l10n;
    final online = controller.onlineWebClients.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 16,
          children: [
            Row(
              spacing: 14,
              children: [
                const IconTile(icon: Icons.qr_code_2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        l10n.webCardTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        online == 0
                            ? l10n.webCardIdle
                            : l10n.webCardOnline(online),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: controller.localAddresses.isEmpty
                    ? null
                    : () => showWebPortalDialog(context, controller),
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(l10n.showQr),
              ),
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
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    final pairAction = device.isOnline && !busy ? onPair : null;
    final details = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final icon = Semantics(
      label: device.isOnline ? l10n.online : l10n.offline,
      child: IconTile(
        icon: platformIcon(device.platform),
        badge: device.isOnline ? AppPalette.of(context).online : colors.outline,
      ),
    );
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          device.name,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium,
        ),
        Text(
          '${platformLabel(device.platform)} · ${pairStatus(pair, l10n)}',
          style: details,
        ),
        Text(
          device.isOnline ? device.address : l10n.lastSeenAt(device.address),
          style: details,
        ),
      ],
    );
    final actions = [
      if (pair?.canSend == true) ...[
        FilledButton.icon(
          onPressed: device.isOnline ? onSend : null,
          icon: const Icon(Icons.send),
          label: Text(l10n.send),
        ),
        IconButton(
          tooltip: l10n.reenterCode,
          onPressed: pairAction,
          icon: const Icon(Icons.password),
        ),
      ] else
        FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
          ),
          onPressed: pairAction,
          icon: const Icon(Icons.pin),
          label: Text(l10n.enterCode),
        ),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 440
              // Long names and long button labels do not fit side by side.
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Row(
                      spacing: 16,
                      children: [
                        icon,
                        Expanded(child: description),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: actions,
                    ),
                  ],
                )
              : Row(
                  children: [
                    icon,
                    const SizedBox(width: 16),
                    Expanded(child: description),
                    const SizedBox(width: 12),
                    ...actions,
                  ],
                ),
        ),
      ),
    );
  }
}

/// Also used in the list of paired devices in the settings.
String pairStatus(PairRecord? pair, AppLocalizations l10n) => switch (pair) {
  PairRecord(isMutual: true) => l10n.pairMutual,
  PairRecord(canSend: true) => l10n.pairCanSend,
  PairRecord(peerCanSend: true) => l10n.pairPeerCanSend,
  _ => l10n.pairNone,
};
