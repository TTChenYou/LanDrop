import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../controller/lan_drop_controller.dart';
import '../l10n/l10n.dart';
import '../models/device_endpoint.dart';
import '../services/network_constants.dart';
import '../widgets/common.dart';
import '../widgets/feedback.dart';
import '../widgets/transfer_panel.dart';

class SendPage extends StatelessWidget {
  const SendPage({
    super.key,
    required this.controller,
    required this.draft,
    required this.targetId,
    required this.onTargetChanged,
  });

  final LanDropController controller;
  final TextEditingController draft;
  final String? targetId;
  final ValueChanged<String?> onTargetChanged;

  @override
  Widget build(BuildContext context) {
    final peers = controller.sendableDevices;
    final l10n = context.l10n;
    return PageFrame(
      title: l10n.navSend,
      subtitle: l10n.sendSubtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TransferPanel(controller: controller),
          if (peers.isEmpty)
            EmptyCard(
              icon: Icons.link_off,
              title: l10n.noTargetTitle,
              message: l10n.noTargetMessage,
            )
          else
            ..._form(context, peers),
        ],
      ),
    );
  }

  List<Widget> _form(BuildContext context, List<DeviceEndpoint> peers) {
    final target =
        peers.where((peer) => peer.id == targetId).firstOrNull ?? peers.first;
    final enabled = target.isOnline;
    final l10n = context.l10n;
    return [
      DropdownButtonFormField<String>(
        // The field keeps its own state, so it needs a new key to follow a
        // target that was chosen on another page.
        key: ValueKey(target.id),
        initialValue: target.id,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: l10n.sendTo,
          prefixIcon: Icon(platformIcon(target.platform)),
        ),
        items: [
          for (final peer in peers)
            DropdownMenuItem(
              value: peer.id,
              child: Text(
                peer.isOnline ? peer.name : l10n.offlineName(peer.name),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: onTargetChanged,
      ),
      const SizedBox(height: 16),
      SectionCard(
        title: l10n.sendFilesTitle,
        icon: Icons.photo_library_outlined,
        children: [
          Text(
            Platform.isWindows ? l10n.sendFilesHintDesktop : l10n.sendFilesHint,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                onPressed: enabled ? () => _pickImages(context, target) : null,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(l10n.pickImages),
              ),
              OutlinedButton.icon(
                onPressed: enabled ? () => _pickFiles(context, target) : null,
                icon: const Icon(Icons.attach_file),
                label: Text(l10n.pickFiles),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 16),
      SectionCard(
        title: l10n.sendText,
        icon: Icons.notes,
        children: [
          TextField(
            controller: draft,
            minLines: 4,
            maxLines: 10,
            maxLength: NetworkConstants.maximumTextCharacters,
            decoration: InputDecoration(
              hintText: l10n.sendTextHint,
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: enabled && !controller.busy
                  ? () => _sendText(context, target)
                  : null,
              icon: const Icon(Icons.send),
              label: Text(l10n.sendText),
            ),
          ),
        ],
      ),
    ];
  }

  Future<void> _sendText(BuildContext context, DeviceEndpoint target) async {
    final text = draft.text;
    final sent = await runGuarded(
      context,
      () => controller.sendText(target, text),
    );
    // Do not discard something typed while the text was on its way.
    if (sent && draft.text == text) draft.clear();
  }

  Future<void> _pickImages(BuildContext context, DeviceEndpoint target) {
    return runGuarded(context, () async {
      final images = await ImagePicker().pickMultiImage();
      if (images.isEmpty) return;
      await controller.sendFiles(target, images.map((image) => image.path));
    });
  }

  Future<void> _pickFiles(BuildContext context, DeviceEndpoint target) {
    return runGuarded(context, () async {
      final result = await FilePicker.pickFiles(allowMultiple: true);
      final paths = result?.paths.nonNulls.toList() ?? const [];
      if (paths.isNotEmpty) await controller.sendFiles(target, paths);
    });
  }
}
