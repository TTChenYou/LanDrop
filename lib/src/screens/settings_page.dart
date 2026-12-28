import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_info.dart';
import '../controller/lan_drop_controller.dart';
import '../l10n/l10n.dart';
import '../models/pair_record.dart';
import '../services/network_constants.dart';
import '../services/settings_store.dart';
import '../widgets/common.dart';
import '../widgets/feedback.dart';
import 'devices_page.dart';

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
      title: context.l10n.navSettings,
      subtitle: context.l10n.settingsSubtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _appearanceCard(context),
          _deviceCard(context),
          if (Platform.isWindows) _windowsCard(context),
          _pairsCard(context),
          _privacyCard(context),
          _aboutCard(context),
        ],
      ),
    );
  }

  Widget _appearanceCard(BuildContext context) {
    final l10n = context.l10n;
    final settings = _controller.settings;
    return SectionCard(
      title: l10n.appearanceTitle,
      icon: Icons.palette_outlined,
      children: [
        _Label(l10n.themeLabel),
        ChoiceRow(
          options: {
            ThemeMode.system: (l10n.themeSystem, Icons.brightness_auto),
            ThemeMode.light: (l10n.themeLight, Icons.light_mode_outlined),
            ThemeMode.dark: (l10n.themeDark, Icons.dark_mode_outlined),
          },
          selected: settings.themeMode,
          onSelected: (value) =>
              runGuarded(context, () => _controller.changeThemeMode(value)),
        ),
        const SizedBox(height: 18),
        _Label(l10n.languageLabel),
        ChoiceRow(
          options: {
            for (final language in AppLanguage.values)
              language: (language.nativeName ?? l10n.languageSystem, null),
          },
          selected: settings.language,
          onSelected: (value) =>
              runGuarded(context, () => _controller.changeLanguage(value)),
        ),
      ],
    );
  }

  Widget _deviceCard(BuildContext context) {
    final l10n = context.l10n;
    final addresses = _controller.localAddresses;
    final port = _controller.serverPort;
    return SectionCard(
      title: l10n.thisDevice,
      icon: Icons.devices,
      children: [
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: TextField(
                controller: _name,
                maxLength: 40,
                onSubmitted: (_) => _saveName(context),
                decoration: InputDecoration(
                  labelText: l10n.deviceName,
                  prefixIcon: const Icon(Icons.badge_outlined),
                  counterText: '',
                ),
              ),
            ),
            FilledButton(
              onPressed: () => _saveName(context),
              child: Text(l10n.save),
            ),
          ],
        ),
        const Divider(height: 32),
        InfoRow(
          label: l10n.localIp,
          value: addresses.isEmpty
              ? l10n.notConnected
              : addresses.map((item) => item.address).join(l10n.listSeparator),
        ),
        InfoRow(
          label: l10n.port,
          value: port == NetworkConstants.transferPort
              ? '$port'
              : l10n.portFallback('$port'),
        ),
        InfoRow(label: l10n.inboxFolder, value: _controller.inboxPath ?? '—'),
        if (Platform.isWindows)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_controller.settings.inboxPath != null)
                TextButton(
                  onPressed: () =>
                      runGuarded(context, () => _controller.changeInbox(null)),
                  child: Text(l10n.restoreDefault),
                ),
              OutlinedButton.icon(
                onPressed: () => _chooseInbox(context),
                icon: const Icon(Icons.folder_outlined),
                label: Text(l10n.changeInbox),
              ),
            ],
          ),
      ],
    );
  }

  Widget _windowsCard(BuildContext context) {
    final l10n = context.l10n;
    return SectionCard(
      title: l10n.closeButtonTitle,
      icon: Icons.power_settings_new,
      children: [
        ChoiceRow(
          options: {
            CloseBehavior.ask: (l10n.closeAsk, null),
            CloseBehavior.tray: (l10n.minimizeToTray, null),
            CloseBehavior.exit: (l10n.exitApp, null),
          },
          selected: _controller.settings.closeBehavior,
          onSelected: (value) =>
              runGuarded(context, () => _controller.changeCloseBehavior(value)),
        ),
      ],
    );
  }

  Widget _pairsCard(BuildContext context) {
    final pairs = _controller.pairs;
    final l10n = context.l10n;
    return SectionCard(
      title: l10n.pairedDevices,
      icon: Icons.link,
      children: [
        if (pairs.isEmpty) Text(l10n.noPairs),
        for (final pair in pairs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: IconTile(icon: platformIcon(pair.peerPlatform), size: 40),
            title: Text(pair.peerName),
            subtitle: Text(pairStatus(pair, l10n)),
            trailing: IconButton(
              tooltip: l10n.unpair,
              icon: const Icon(Icons.link_off),
              onPressed: () => _unpair(context, pair),
            ),
          ),
      ],
    );
  }

  Widget _privacyCard(BuildContext context) {
    final l10n = context.l10n;
    return SectionCard(
      title: l10n.privacyTitle,
      icon: Icons.shield_outlined,
      children: [
        Text(l10n.privacyText),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _controller.history.isEmpty
                ? null
                : () => _clearHistory(context),
            icon: const Icon(Icons.delete_sweep_outlined),
            label: Text(l10n.clearHistory),
          ),
        ),
      ],
    );
  }

  Widget _aboutCard(BuildContext context) {
    final l10n = context.l10n;
    return SectionCard(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const AppLogo(size: 52),
          title: Text(l10n.appName),
          subtitle: Text(l10n.versionLabel(appVersion, appBuildNumber)),
        ),
        const Divider(height: 24),
        InfoRow(label: l10n.author, value: appAuthor),
        InfoRow(
          label: l10n.email,
          value: appAuthorEmail,
          trailing: IconButton(
            tooltip: l10n.copyEmail,
            visualDensity: VisualDensity.compact,
            onPressed: () => runGuarded(context, () async {
              await Clipboard.setData(
                const ClipboardData(text: appAuthorEmail),
              );
              if (context.mounted) showMessage(context, l10n.emailCopied);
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
        dialogTitle: context.l10n.chooseInboxTitle,
        initialDirectory: _controller.inboxPath,
      );
      if (chosen != null) await _controller.changeInbox(chosen);
    });
  }

  Future<void> _unpair(BuildContext context, PairRecord pair) async {
    final l10n = context.l10n;
    final confirmed = await confirm(
      context,
      title: l10n.unpairTitle,
      message: l10n.unpairMessage(pair.peerName),
      action: l10n.unpair,
    );
    if (!confirmed || !context.mounted) return;
    await runGuarded(context, () => _controller.unpair(pair.peerId));
  }

  Future<void> _clearHistory(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await confirm(
      context,
      title: l10n.clearHistoryTitle,
      message: l10n.clearHistoryMessage,
      action: l10n.clear,
    );
    if (!confirmed || !context.mounted) return;
    await runGuarded(context, _controller.clearHistory);
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
