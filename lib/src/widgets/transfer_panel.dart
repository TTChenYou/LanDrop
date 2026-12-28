import 'package:flutter/material.dart';

import '../controller/lan_drop_controller.dart';
import '../l10n/l10n.dart';
import '../models/transfer_task.dart';
import '../utils/format.dart';
import '../utils/friendly_error.dart';
import 'common.dart';

/// Every running, waiting and failed file. Hidden while there is nothing.
class TransferPanel extends StatelessWidget {
  const TransferPanel({super.key, required this.controller});

  static const _visibleTasks = 6;

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
            title: l10n.transfersTitle,
            icon: Icons.swap_horiz_rounded,
            children: [
              for (final task in sorted.take(_visibleTasks))
                _TaskRow(controller: controller, task: task),
              if (hidden > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(l10n.moreFiles(hidden)),
                ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (failed.length > 1)
                    TextButton.icon(
                      onPressed: () => controller.retryTransfers(failed),
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.retryFailed(failed.length)),
                    ),
                  if (tasks.length > 1)
                    TextButton.icon(
                      onPressed: controller.transfers.cancelAll,
                      icon: const Icon(Icons.close),
                      label: Text(
                        controller.transfers.hasActive
                            ? l10n.cancelAll
                            : l10n.clear,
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
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final failed = task.state == TransferTaskState.failed;
    final color = failed
        ? colors.error
        : task.isOutgoing
        ? colors.primary
        : colors.secondary;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        failed
            ? Icons.error_outline
            : task.isOutgoing
            ? Icons.arrow_upward_rounded
            : Icons.arrow_downward_rounded,
        color: color,
      ),
      title: Text(task.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (task.state == TransferTaskState.running) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: task.progress,
              color: color,
              minHeight: 6,
            ),
            const SizedBox(height: 4),
          ],
          Text(
            _describeTask(task, l10n),
            style: failed ? TextStyle(color: colors.error) : null,
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (failed)
            IconButton(
              tooltip: l10n.retry,
              onPressed: () => controller.retryTransfers([task]),
              icon: const Icon(Icons.refresh),
            ),
          IconButton(
            tooltip: failed ? l10n.remove : l10n.cancel,
            onPressed: () => controller.transfers.cancel(task),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

String _describeTask(TransferTask task, AppLocalizations l10n) {
  final peer = task.isOutgoing
      ? l10n.taskTo(task.peerName)
      : l10n.taskFrom(task.peerName);
  return switch (task.state) {
    TransferTaskState.queued => '$peer · ${l10n.waiting}',
    TransferTaskState.failed => switch (task.error) {
      final error? => friendlyError(error, l10n),
      null => l10n.transferFailed,
    },
    TransferTaskState.running => [
      peer,
      task.total < 0
          ? formatBytes(task.transferred)
          : '${formatBytes(task.transferred)} / ${formatBytes(task.total)}',
      if (task.bytesPerSecond > 0)
        '${formatBytes(task.bytesPerSecond.round())}/s',
      if (task.remaining case final remaining?)
        l10n.timeLeft(formatDuration(l10n, remaining)),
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
    final l10n = context.l10n;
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
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          child: InkWell(
            onTap: onTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: running.length == 1 ? running.single.progress : null,
                  minHeight: 3,
                  borderRadius: BorderRadius.zero,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: 12,
                    children: [
                      Flexible(
                        child: Text(
                          running.isEmpty
                              ? l10n.preparing
                              : l10n.transferring(running.first.fileName),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Flexible(
                        child: Text(
                          [
                            if (speed > 0) '${formatBytes(speed.round())}/s',
                            l10n.filesLeft(active.length),
                          ].join(' · '),
                          textAlign: TextAlign.end,
                        ),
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
