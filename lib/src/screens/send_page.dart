import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../controller/lan_drop_controller.dart';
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
    return PageFrame(
      title: '发送',
      subtitle: '图片、文件和文字都只经过当前局域网',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TransferPanel(controller: controller),
          if (peers.isEmpty)
            const EmptyCard(
              icon: Icons.link_off,
              title: '还没有可发送的设备',
              message: '先到“设备”页输入对方显示的四位 code。',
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
    return [
      DropdownButtonFormField<String>(
        // The field keeps its own state, so it needs a new key to follow a
        // target that was chosen on another page.
        key: ValueKey(target.id),
        initialValue: target.id,
        decoration: const InputDecoration(
          labelText: '发送到',
          prefixIcon: Icon(Icons.devices),
        ),
        items: [
          for (final peer in peers)
            DropdownMenuItem(
              value: peer.id,
              child: Text('${peer.name}${peer.isOnline ? '' : '（离线）'}'),
            ),
        ],
        onChanged: onTargetChanged,
      ),
      const SizedBox(height: 16),
      SectionCard(
        title: '发送图片或文件',
        children: [
          Text(
            Platform.isWindows
                ? '支持多选，单个文件最大 4 GB。也可以直接把文件或文件夹拖进窗口。'
                : '支持多选，单个文件最大 4 GB。',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.tonalIcon(
                onPressed: enabled ? () => _pickImages(context, target) : null,
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(Platform.isWindows ? '选择图片' : '从相册多选'),
              ),
              OutlinedButton.icon(
                onPressed: enabled ? () => _pickFiles(context, target) : null,
                icon: const Icon(Icons.attach_file),
                label: const Text('选择文件'),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 16),
      SectionCard(
        title: '发送文字',
        children: [
          TextField(
            controller: draft,
            minLines: 4,
            maxLines: 10,
            maxLength: NetworkConstants.maximumTextCharacters,
            decoration: const InputDecoration(
              hintText: '输入或粘贴文字、链接、代码片段…',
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
              label: const Text('发送文字'),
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
