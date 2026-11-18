import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:fastshare/core/networking/dialog_manager.dart';
import 'package:fastshare/ui/theme/app_theme.dart';

/// Pitch-black OLED styled confirmation dialog before terminating an active connection.
class ConfirmDisconnectDialog extends StatelessWidget {
  final VoidCallback onDisconnect;
  final String? deviceName;

  const ConfirmDisconnectDialog({
    super.key,
    required this.onDisconnect,
    this.deviceName,
  });

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onDisconnect,
    String? deviceName,
  }) async {
    return DialogManager().showAppDialog(
      context: context,
      tag: 'confirm_disconnect',
      builder: (ctx) => ConfirmDisconnectDialog(
        onDisconnect: onDisconnect,
        deviceName: deviceName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ext = context.appColors;
    final name = deviceName != null && deviceName!.trim().isNotEmpty
        ? deviceName!.trim()
        : 'the connected device';

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
      child: AlertDialog(
        backgroundColor: const Color(0xFF121216),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: ext.surfaceBorder, width: 0.8),
        ),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        actionsPadding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: ext.danger.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.link_off_rounded,
                color: ext.danger,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Disconnect?',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Disconnect from $name?',
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: ext.textMuted,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: ext.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              onDisconnect();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: ext.danger,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Disconnect',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

