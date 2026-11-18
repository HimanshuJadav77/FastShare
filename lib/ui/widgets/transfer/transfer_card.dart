import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:fastshare/core/transfer/file_transfer_service.dart';
import 'package:fastshare/core/transfer/transfer_queue.dart';
import 'package:fastshare/core/transfer/transfer_telemetry.dart';
import 'package:fastshare/ui/theme/app_animations.dart';
import 'package:fastshare/ui/theme/app_theme.dart';

/// Reusable Card displaying individual file transfer progress, status, and controls.
class TransferCard extends StatelessWidget {
  final TransferItem item;
  final AppThemeExtension ext;
  final int index;
  final VoidCallback onPause;
  final VoidCallback onCancel;
  final VoidCallback onResume;
  final VoidCallback onRetry;
  final VoidCallback onRemove;

  const TransferCard({
    super.key,
    required this.item,
    required this.ext,
    required this.index,
    required this.onPause,
    required this.onCancel,
    required this.onResume,
    required this.onRetry,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final isCompleted = item.status == TransferItemStatus.completed;
    final statusColor = switch (item.status) {
      TransferItemStatus.waiting => ext.textMuted,
      TransferItemStatus.transferring => Theme.of(context).primaryColor,
      TransferItemStatus.stalled => ext.warning,
      TransferItemStatus.recovering => Theme.of(context).primaryColor,
      TransferItemStatus.paused => ext.warning,
      TransferItemStatus.completed => ext.success,
      TransferItemStatus.failed => ext.danger,
    };
    final String statusLabel = switch (item.status) {
      TransferItemStatus.waiting => 'Queued',
      TransferItemStatus.transferring => item.direction == TransferDirection.sending ? 'Sending' : 'Receiving',
      TransferItemStatus.stalled => 'Stalled',
      TransferItemStatus.recovering => 'Recovering',
      TransferItemStatus.paused => 'Paused',
      TransferItemStatus.completed => 'Completed',
      TransferItemStatus.failed => 'Failed',
    };

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(24),
          boxShadow: ext.antiGravityShadow,
        ),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isCompleted
                        ? Icons.check_circle_rounded
                        : item.status == TransferItemStatus.recovering
                        ? Icons.sync_rounded
                        : item.status == TransferItemStatus.stalled
                        ? Icons.wifi_off_rounded
                        : item.isPaused
                        ? Icons.pause_rounded
                        : Icons.insert_drive_file_rounded,
                    color: statusColor,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.fileName,
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                letterSpacing: -0.3,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (item.batchTotal > 1)
                            Container(
                              margin: const EdgeInsets.only(left: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${item.batchIndex} Of ${item.batchTotal}',
                                style: TextStyle(
                                  color: statusColor,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.canResume
                            ? '${item.bytesTransferredFormatted} / ${item.fileSizeFormatted} • $statusLabel'
                            : (item.batchTotal > 1
                                  ? '${item.batchIndex} Of ${item.batchTotal} • ${item.fileSizeFormatted} • $statusLabel'
                                  : '${item.fileSizeFormatted} • $statusLabel'),
                        style: TextStyle(
                          color: item.status == TransferItemStatus.failed
                              ? ext.danger
                              : (item.status == TransferItemStatus.stalled ||
                                      item.status == TransferItemStatus.paused
                                  ? ext.warning
                                  : (item.status == TransferItemStatus.recovering
                                      ? Theme.of(context).primaryColor
                                      : (item.canResume
                                          ? Theme.of(context).primaryColor.withValues(alpha: 0.7)
                                          : ext.textMuted))),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isCompleted)
                  AppAnimations.scaleOnTap(
                    onTap: () => item.localFile != null
                        ? OpenFilex.open(item.localFile!.path)
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: ext.success.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Open',
                        style: TextStyle(
                          color: ext.success,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else if (item.status == TransferItemStatus.stalled)
                  Row(
                    children: [
                      AppAnimations.scaleOnTap(
                        onTap: onRetry,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: ext.warning.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.refresh_rounded,
                                color: ext.warning,
                                size: 14,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Resume',
                                style: TextStyle(
                                  color: ext.warning,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppAnimations.scaleOnTap(
                        onTap: onCancel,
                        child: Icon(
                          Icons.close_rounded,
                          color: ext.danger,
                          size: 24,
                        ),
                      ),
                    ],
                  )
                else if (item.status == TransferItemStatus.failed)
                  Row(
                    children: [
                      AppAnimations.scaleOnTap(
                        onTap: onRetry,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).primaryColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.refresh_rounded,
                                color: Theme.of(context).primaryColor,
                                size: 14,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Retry',
                                style: TextStyle(
                                  color: Theme.of(context).primaryColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      AppAnimations.scaleOnTap(
                        onTap: onRemove,
                        child: Icon(
                          Icons.delete_outline_rounded,
                          color: ext.textMuted,
                          size: 24,
                        ),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        label: item.isPaused
                            ? 'Resume Transfer'
                            : 'Pause Transfer',
                        child: AppAnimations.scaleOnTap(
                          onTap: onPause,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                              child: Icon(
                                item.isPaused
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_rounded,
                                color: ext.warning,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!item.isCancelled) ...[
                        const SizedBox(width: 4),
                        Semantics(
                          button: true,
                          label: 'Cancel Transfer',
                          child: AppAnimations.scaleOnTap(
                            onTap: onCancel,
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: Icon(
                                  Icons.close_rounded,
                                  color: ext.danger,
                                  size: 24,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (item.isCancelled) ...[
                        const SizedBox(width: 4),
                        Semantics(
                          button: true,
                          label: 'Remove Transfer Record',
                          child: AppAnimations.scaleOnTap(
                            onTap: onRemove,
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: Icon(
                                  Icons.delete_outline_rounded,
                                  color: ext.textMuted,
                                  size: 24,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
              ],
            ),
            if (!isCompleted)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: TelemetryProgressBar(
                  itemId: item.id,
                  isPaused: item.isPaused,
                  status: item.status,
                  fallbackProgress: item.progress,
                  color: statusColor,
                  ext: ext,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Linear progress bar wired to real-time isolate telemetry
class TelemetryProgressBar extends StatelessWidget {
  final String itemId;
  final bool isPaused;
  final TransferItemStatus status;
  final double fallbackProgress;
  final Color color;
  final AppThemeExtension ext;

  const TelemetryProgressBar({
    super.key,
    required this.itemId,
    required this.isPaused,
    this.status = TransferItemStatus.transferring,
    this.fallbackProgress = 0.0,
    required this.color,
    required this.ext,
  });

  @override
  Widget build(BuildContext context) {
    final notifier = FileTransferService().telemetry[itemId];
    if (notifier == null) {
      return _bar(fallbackProgress, isPaused, 0.0, '--');
    }
    return ValueListenableBuilder<TransferTelemetry>(
      valueListenable: notifier,
      builder: (_, t, __) => _bar(
        t.progress > 0 ? t.progress : fallbackProgress,
        t.state == TelemetryState.paused || isPaused,
        t.speedMBs,
        t.eta,
      ),
    );
  }

  Widget _bar(double progress, bool paused, double mbPerSec, String eta) {
    final isStalled = status == TransferItemStatus.stalled;
    final isRecovering = status == TransferItemStatus.recovering;

    return RepaintBoundary(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                paused
                    ? 'Paused'
                    : (isStalled
                        ? 'Stalled'
                        : (isRecovering
                            ? 'Recovering'
                            : '${(progress * 100).toInt()}%')),
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              if (isStalled)
                Text(
                  'Reconnecting',
                  style: TextStyle(
                    color: ext.warning,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else if (isRecovering)
                Text(
                  'Reconnecting',
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else if (!paused)
                Text(
                  '${mbPerSec.toStringAsFixed(1)} MB/s • ETA $eta',
                  style: TextStyle(
                    color: ext.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: color.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation<Color>(color),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }
}
