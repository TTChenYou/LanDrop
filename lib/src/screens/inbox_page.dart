import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/lan_drop_controller.dart';
import '../models/transfer_group.dart';
import '../models/transfer_item.dart';
import '../services/history_store.dart';
import '../utils/format.dart';
import '../utils/open_file.dart';
import '../widgets/common.dart';
import '../widgets/feedback.dart';

class InboxPage extends StatelessWidget {
  const InboxPage({super.key, required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final history = controller.history;
    return PageFrame(
      title: '收件箱',
      subtitle: history.isEmpty
          ? '按设备和发送批次整理最近的 ${HistoryStore.maximumItems} 条记录'
          : '最近 ${history.length} 条收发记录，按设备和批次整理',
      child: history.isEmpty
          ? const EmptyCard(
              icon: Icons.inbox_outlined,
              title: '还没有内容',
              message: '收到的文件和文字会出现在这里。',
            )
          : TransferInboxContent(
              history: history,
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
    return Column(
      children: [
        for (final group in groupTransfersByDevice(history))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _DeviceHistoryCard(
              key: ValueKey(group.peerId),
              group: group,
              platform: platformForPeer(group.peerId),
            ),
          ),
      ],
    );
  }
}

class _DeviceHistoryCard extends StatefulWidget {
  const _DeviceHistoryCard({
    super.key,
    required this.group,
    required this.platform,
  });

  final DeviceTransferGroup group;
  final String? platform;

  @override
  State<_DeviceHistoryCard> createState() => _DeviceHistoryCardState();
}

class _DeviceHistoryCardState extends State<_DeviceHistoryCard> {
  /// Showing all at once would decode up to 200 photos for one screen.
  static const _batchesPerStep = 8;

  int _visible = _batchesPerStep;

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final hidden = group.batches.length - _visible;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: true,
        maintainState: true,
        shape: const Border(),
        leading: CircleAvatar(
          child: Icon(
            group.peerId.startsWith('web')
                ? Icons.language
                : platformIcon(widget.platform),
          ),
        ),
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
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                for (final batch in group.batches.take(_visible))
                  Padding(
                    key: ValueKey(batch.key),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _TransferBatchCard(batch: batch),
                  ),
                if (hidden > 0)
                  TextButton(
                    onPressed: () =>
                        setState(() => _visible += _batchesPerStep),
                    child: Text('显示更早的 $hidden 次传输'),
                  ),
              ],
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final images = batch.items.where(isImageTransfer).toList();
    final texts = batch.items.where((item) => item.kind == TransferKind.text);
    final files = batch.items.where(
      (item) => item.kind == TransferKind.file && !isImageTransfer(item),
    );
    final received = batch.items.first.direction == TransferDirection.received;
    final totalBytes = batch.items.fold<int>(
      0,
      (total, item) => total + (item.size ?? 0),
    );
    final folderItem = batch.items
        .where((item) => item.filePath?.isNotEmpty == true)
        .firstOrNull;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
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
                  color: colors.primary,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '${received ? '收到' : '已发送'} ${batch.items.length} 项',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  [
                    formatTime(batch.latest),
                    if (totalBytes > 0) formatBytes(totalBytes),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                if (Platform.isWindows && folderItem != null)
                  _RevealButton(item: folderItem),
              ],
            ),
            if (images.isNotEmpty) ...[
              const SizedBox(height: 12),
              _PhotoMosaic(images: images),
            ],
            if (texts.isNotEmpty) const SizedBox(height: 10),
            for (final item in texts) _BatchTextItem(item: item),
            if (files.isNotEmpty) const SizedBox(height: 8),
            for (final item in files) _BatchFileItem(item: item),
          ],
        ),
      ),
    );
  }
}

class _RevealButton extends StatelessWidget {
  const _RevealButton({required this.item});

  final TransferItem item;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: '打开所在文件夹',
      visualDensity: VisualDensity.compact,
      onPressed: () =>
          runGuarded(context, () => revealInExplorer(item.filePath!)),
      icon: const Icon(Icons.folder_open_outlined, size: 20),
    );
  }
}

class _PhotoMosaic extends StatelessWidget {
  const _PhotoMosaic({required this.images});

  static const _maximumTiles = 6;
  static const _gap = 6.0;

  final List<TransferItem> images;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (images.length == 1) {
          final tileWidth = math.min(width, 460.0);
          return Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: tileWidth,
              height: math.min(tileWidth * 0.68, 290),
              child: _PhotoTile(item: images.single, decodeWidth: 700),
            ),
          );
        }
        final visible = images.take(_maximumTiles).toList();
        final hidden = images.length - visible.length;
        final columns = math.min(
          visible.length,
          width >= 720
              ? 4
              : width >= 460
              ? 3
              : 2,
        );
        final tileSize = (width - (columns - 1) * _gap) / columns;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final item in visible)
              SizedBox.square(
                // Rounding must not push the last tile to the next row.
                dimension: tileSize - 0.01,
                child: _PhotoTile(
                  item: item,
                  moreCount: item == visible.last ? hidden : 0,
                  onShowAll: () => _showImageGallery(context, images),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.item,
    this.moreCount = 0,
    this.onShowAll,
    this.decodeWidth = 400,
  });

  final TransferItem item;
  final int moreCount;
  final VoidCallback? onShowAll;
  final int decodeWidth;

  @override
  Widget build(BuildContext context) {
    final filePath = item.filePath;
    final exists = filePath != null && File(filePath).existsSync();
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: moreCount > 0
            ? onShowAll
            : exists
            ? () => runGuarded(context, () => openFile(filePath))
            : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (exists)
              Image.file(
                File(filePath),
                fit: BoxFit.cover,
                cacheWidth: decodeWidth,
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
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainerHigh,
      child: Icon(Icons.broken_image_outlined, color: colors.onSurfaceVariant),
    );
  }
}

class _BatchTextItem extends StatelessWidget {
  const _BatchTextItem({required this.item});

  final TransferItem item;

  @override
  Widget build(BuildContext context) {
    final text = item.text ?? '';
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
            child: Text(text, maxLines: 6, overflow: TextOverflow.ellipsis),
          ),
          IconButton(
            tooltip: '复制',
            onPressed: () => runGuarded(context, () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) showMessage(context, '已复制');
            }),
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
    final filePath = item.filePath;
    final exists = filePath != null && File(filePath).existsSync();
    final size = item.size == null ? null : formatBytes(item.size);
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
      subtitle: Text([?size, if (!exists) '文件已移动或删除'].join(' · ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (Platform.isWindows && filePath != null) _RevealButton(item: item),
          IconButton(
            tooltip: '打开文件',
            onPressed: exists ? () => _open(context, filePath) : null,
            icon: const Icon(Icons.open_in_new),
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, String filePath) async {
    if (item.direction == TransferDirection.received &&
        isProgramFile(filePath)) {
      final confirmed = await confirm(
        context,
        title: '运行这个程序？',
        message:
            '${item.fileName} 是来自 ${item.peerName} 的可执行文件。'
            '只有在你信任它的来源时才打开。',
        action: '打开',
      );
      if (!confirmed || !context.mounted) return;
    }
    await runGuarded(context, () => openFile(filePath));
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
                itemBuilder: (context, index) =>
                    _PhotoTile(item: images[index]),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
