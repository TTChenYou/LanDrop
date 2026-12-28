import 'package:flutter/material.dart';

import '../controller/lan_drop_controller.dart';
import '../models/transfer_task.dart';
import '../utils/format.dart';
import 'common.dart';

/// Every running, waiting and failed file. Hidden while there is nothing.
class TransferPanel extends StatelessWidget {
  const TransferPanel({super.key, required this.controller});

  static const _visibleTasks = 6;

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.transfers,
      builder: (context, _) {
        final tasks = controller.transfers.tasks;
        if (tasks.isEmpty) return const SizedBox.shrink();
        int order(TransferTask task) => switch (task.state) {
          TransferTaskState.running => 0,
          TransferTaskState.failed => 1,
          TransferTaskState.queued => 2,
        };
        final sorted = tasks.toList()
          ..sort((a, b) => order(a).compareTo(order(b)));
        final failed = tasks.where((task) => !task.isActive).toList();
        final hidden = tasks.length - _visibleTasks;
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: SectionCard(
            title: '传输任务',
            children: [
              for (final task in sorted.take(_visibleTasks))
                _TaskRow(controller: controller, task: task),
              if (hidden > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('还有 $hidden 个文件'),
                ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (failed.length > 1)
                    TextButton.icon(
                      onPressed: () => controller.retryTransfers(failed),
                      icon: const Icon(Icons.refresh),
                      label: Text('重试 ${failed.length} 个失败文件'),
                    ),
                  if (tasks.length > 1)
                    TextButton.icon(
                      onPressed: controller.transfers.cancelAll,
                      icon: const Icon(Icons.close),
                      label: Text(
                        controller.transfers.hasActive ? '全部取消' : '清除',
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.controller, required this.task});

  final LanDropController controller;
  final TransferTask task;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failed = task.state == TransferTaskState.failed;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        failed
            ? Icons.error_outline
            : task.isOutgoing
            ? Icons.upload_file
            : Icons.download,
        color: failed ? theme.colorScheme.error : theme.colorScheme.primary,
      ),
      title: Text(task.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (task.state == TransferTaskState.running) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(value: task.progress),
            const SizedBox(height: 4),
          ],
          Text(describeTask(task)),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (failed)
            IconButton(
              tooltip: '重试',
              onPressed: () => controller.retryTransfers([task]),
              icon: const Icon(Icons.refresh),
            ),
          IconButton(
            tooltip: failed ? '移除' : '取消',
            onPressed: () => controller.transfers.cancel(task),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

String describeTask(TransferTask task) {
  final peer = task.isOutgoing ? '发往 ${task.peerName}' : '来自 ${task.peerName}';
  return switch (task.state) {
    TransferTaskState.queued => '$peer · 等待中',
    TransferTaskState.failed => task.error ?? '传输失败',
    TransferTaskState.running => [
      peer,
      task.total < 0
          ? formatBytes(task.transferred)
          : '${formatBytes(task.transferred)} / ${formatBytes(task.total)}',
      if (task.bytesPerSecond > 0)
        '${formatBytes(task.bytesPerSecond.round())}/s',
      if (task.remaining case final remaining?)
        '剩余 ${formatDuration(remaining)}',
    ].join(' · '),
  };
}

/// One line at the bottom of every page while something is being transferred.
class TransferStrip extends StatelessWidget {
  const TransferStrip({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final LanDropController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.transfers,
      builder: (context, _) {
        final active = controller.transfers.active;
        if (active.isEmpty) return const SizedBox.shrink();
        final running = active
            .where((task) => task.state == TransferTaskState.running)
            .toList();
        final speed = running.fold(
          0.0,
          (sum, task) => sum + task.bytesPerSecond,
        );
        return Material(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: InkWell(
            onTap: onTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: running.length == 1 ? running.single.progress : null,
                  minHeight: 3,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          running.isEmpty
                              ? '准备传输…'
                              : '正在传输 ${running.first.fileName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        [
                          if (speed > 0) '${formatBytes(speed.round())}/s',
                          '剩余 ${active.length} 个',
                        ].join(' · '),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
