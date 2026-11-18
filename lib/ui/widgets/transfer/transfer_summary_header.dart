import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/transfer/file_transfer_service.dart';
import 'package:fastshare/core/transfer/transfer_queue.dart';
import 'package:fastshare/core/transfer/transfer_telemetry.dart';
import 'package:fastshare/ui/theme/app_theme.dart';

/// Summary card displaying connection state, aggregate throughput badge, and queue lanes.
class TransferSummaryHeader extends ConsumerWidget {
  final AppThemeExtension ext;

  const TransferSummaryHeader({super.key, required this.ext});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(transferQueueProvider);
    final notifier = ref.read(transferQueueProvider.notifier);

    final activeSending = notifier.activeSendingCount;
    final activeReceiving = notifier.activeReceivingCount;
    final waitingSending = q
        .where(
          (i) =>
              i.direction == TransferDirection.sending &&
              i.status == TransferItemStatus.waiting,
        )
        .length;
    final waitingReceiving = q
        .where(
          (i) =>
              i.direction == TransferDirection.receiving &&
              i.status == TransferItemStatus.waiting,
        )
        .length;
    final conn = ref.watch(appConnectionProvider);
    final totalActive = activeSending + activeReceiving;

    final currentActiveItem = q.where((i) => i.status == TransferItemStatus.transferring).firstOrNull;
    final deviceName = conn.connectedDevice?.deviceName;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(28),
        boxShadow: ext.antiGravityShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      !conn.isConnected
                          ? 'Disconnected'
                          : (totalActive > 0 ? 'Transferring' : 'Ready'),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        letterSpacing: -0.4,
                        color: !conn.isConnected ? ext.danger : Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (!conn.isConnected)
                      Text(
                        'Not Connected',
                        style: TextStyle(
                          color: ext.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    else if (totalActive > 0 && currentActiveItem != null)
                      Row(
                        children: [
                          if (deviceName != null) ...[
                            Flexible(
                              child: Text(
                                deviceName,
                                style: TextStyle(
                                  color: ext.textMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                            Text(
                              ' • ',
                              style: TextStyle(
                                color: ext.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          Expanded(
                            child: Text(
                              currentActiveItem.fileName,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      )
                    else
                      Text(
                        deviceName != null
                            ? 'Connected: $deviceName'
                            : (q.isEmpty
                                ? 'Ready'
                                : '${q.length} In Queue'),
                        style: TextStyle(
                          color: ext.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                  ],
                ),
              ),
              if (conn.isConnected && totalActive > 0)
                AggregateSpeedBadge(ext: ext),
            ],
          ),
          if (q.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: QueueLane(
                    icon: Icons.upload_rounded,
                    label: 'Sending',
                    active: activeSending,
                    waiting: waitingSending,
                    color: Theme.of(context).primaryColor,
                    ext: ext,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: QueueLane(
                    icon: Icons.download_rounded,
                    label: 'Receiving',
                    active: activeReceiving,
                    waiting: waitingReceiving,
                    color: ext.success,
                    ext: ext,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Lane chip displaying count of active and queued items
class QueueLane extends StatelessWidget {
  final IconData icon;
  final String label;
  final int active;
  final int waiting;
  final Color color;
  final AppThemeExtension ext;

  const QueueLane({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.waiting,
    required this.color,
    required this.ext,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  active > 0
                      ? '$active Active${waiting > 0 ? ' • $waiting Waiting' : ''}'
                      : waiting > 0
                          ? '$waiting Waiting'
                          : 'Idle',
                  style: TextStyle(color: ext.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Animated throughput badge showing real-time aggregate MB/s
class AggregateSpeedBadge extends StatefulWidget {
  final AppThemeExtension ext;

  const AggregateSpeedBadge({super.key, required this.ext});

  @override
  State<AggregateSpeedBadge> createState() => _AggregateSpeedBadgeState();
}

class _AggregateSpeedBadgeState extends State<AggregateSpeedBadge>
    with SingleTickerProviderStateMixin {
  late AnimationController _glow;

  @override
  void initState() {
    super.initState();
    _glow = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalMBs = FileTransferService()
        .telemetry
        .values
        .where((n) => n.value.state == TelemetryState.active)
        .fold<double>(0, (sum, n) => sum + n.value.speedMBs);

    return AnimatedBuilder(
      animation: _glow,
      builder: (_, __) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context)
                  .primaryColor
                  .withValues(alpha: 0.2 * _glow.value),
              blurRadius: 15,
            ),
          ],
        ),
        child: Text(
          '${totalMBs.toStringAsFixed(1)} MB/s',
          style: TextStyle(
            color: Theme.of(context).primaryColor,
            fontWeight: FontWeight.w900,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
