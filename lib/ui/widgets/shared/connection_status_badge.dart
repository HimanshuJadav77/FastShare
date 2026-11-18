import 'package:flutter/material.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/ui/theme/app_theme.dart';

/// Reusable connection status indicator pill.
/// Displays an active status dot with contextual device, scan state, or readiness label.
class ConnectionStatusBadge extends StatelessWidget {
  final bool isConnected;
  final DeviceModel? connectedDevice;
  final bool isScanning;
  final int connectedCount;
  final String? customLabel;
  final VoidCallback? onTap;

  const ConnectionStatusBadge({
    super.key,
    required this.isConnected,
    this.connectedDevice,
    this.isScanning = false,
    this.connectedCount = 0,
    this.customLabel,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ext = context.appColors;

    final String label;
    final Color badgeColor;
    final Color dotColor;

    if (customLabel != null) {
      label = customLabel!;
      badgeColor = isConnected ? const Color(0x262ECC71) : const Color(0x14FFFFFF);
      dotColor = isConnected ? ext.success : ext.textMuted;
    } else if (connectedCount > 1) {
      label = 'Connected ($connectedCount)';
      badgeColor = const Color(0x262ECC71);
      dotColor = ext.success;
    } else if (isConnected && connectedDevice != null) {
      label = connectedDevice!.deviceName;
      badgeColor = const Color(0x262ECC71);
      dotColor = ext.success;
    } else if (isScanning) {
      label = 'Scanning…';
      badgeColor = ext.primaryOrange.withValues(alpha: 0.15);
      dotColor = ext.primaryOrange;
    } else {
      label = 'Ready';
      badgeColor = const Color(0x14FFFFFF);
      dotColor = ext.textMuted;
    }

    final isHighlight = (connectedCount > 1) || isConnected || isScanning;

    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: badgeColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isHighlight
              ? dotColor.withValues(alpha: 0.45)
              : const Color(0x26FFFFFF),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dotColor,
              boxShadow: isHighlight
                  ? [
                      BoxShadow(
                        color: dotColor.withValues(alpha: 0.6),
                        blurRadius: 6,
                        spreadRadius: 1,
                      )
                    ]
                  : null,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isHighlight ? (isScanning ? ext.primaryOrange : ext.success) : Colors.white70,
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: badge,
      );
    }
    return badge;
  }
}
