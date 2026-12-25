import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/networking/app_connection.dart' as app;
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/utilities/permission_helper.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';
import 'package:fastshare/ui/screens/discovery_screen.dart';
import 'package:fastshare/ui/adaptive/adaptive_file_picker.dart';
import 'package:fastshare/ui/widgets/fs_app_bar.dart';
import 'package:fastshare/ui/widgets/qr_pair_sheet.dart';
import 'package:fastshare/ui/widgets/shared/connection_status_badge.dart';
import 'package:fastshare/ui/widgets/shared/confirm_disconnect_dialog.dart';

/// Minimalist, unslopped Home Screen for FastShare.
/// Features a unified FsAppBar with platform-aware device icon,
/// dynamic status pill (Ready / Scanning / Device / Connected (N)),
/// and exactly two perfectly-aligned action containers: Scan & QR Code.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      PermissionHelper.requestAppPermissions();
    }
  }

  Future<void> _checkPermissions() async {
    if (Platform.isAndroid) {
      await PermissionHelper.requestAppPermissions();
    }
  }

  Future<void> _handleQuickSend(BuildContext context) async {
    final conn = ref.read(appConnectionProvider);
    if (!conn.isConnected) {
      await _checkPermissions();
      ref.read(navigationIndexProvider.notifier).setIndex(0);
      if (context.mounted) {
        context.showAppSnackBar('Connect Device First');
      }
      return;
    }

    final files = await AdaptiveFilePicker.pickFiles(context);
    if (files != null && files.isNotEmpty && context.mounted) {
      final result = await ref.read(sendFilesUseCaseProvider).call(files);
      if (context.mounted) {
        result.when(
          success: (count) {
            ref.read(navigationIndexProvider.notifier).setIndex(1);
            context.showAppSnackBar('Sending $count ${count == 1 ? "File" : "Files"}');
          },
          error: (f) => context.showAppSnackBar(f.message, isError: true),
        );
      }
    }
  }

  IconData _getPlatformIcon() {
    if (Platform.isAndroid) return Icons.phone_android_rounded;
    if (Platform.isIOS) return Icons.phone_iphone_rounded;
    if (Platform.isWindows) return Icons.desktop_windows_rounded;
    if (Platform.isMacOS) return Icons.laptop_mac_rounded;
    if (Platform.isLinux) return Icons.laptop_chromebook_rounded;
    return Icons.devices_rounded;
  }

  void _showConnectedDevicesModal(BuildContext context, app.AppConnection connection) {
    final ext = context.appColors;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          decoration: BoxDecoration(
            color: const Color(0xFF111115),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: const Color(0x33FFFFFF), width: 0.8),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Connected Devices (${connection.connectedDevices.length})',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                      onPressed: () => Navigator.pop(sheetContext),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Select Target Device',
                  style: TextStyle(fontSize: 13, color: ext.textMuted),
                ),
                const SizedBox(height: 16),
                ...connection.connectedDevices.map((device) {
                  final isActive = device.ip == connection.connectedDevice?.ip;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isActive
                          ? ext.primaryOrange.withValues(alpha: 0.12)
                          : Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isActive
                            ? ext.primaryOrange.withValues(alpha: 0.4)
                            : const Color(0x1FFFFFFF),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: isActive
                                ? ext.primaryOrange.withValues(alpha: 0.2)
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            device.deviceType == 'pc' ||
                                    device.deviceType == 'windows' ||
                                    device.deviceType == 'macos'
                                ? Icons.laptop_mac_rounded
                                : Icons.smartphone_rounded,
                            color: isActive ? ext.primaryOrange : Colors.white70,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                device.deviceName,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isActive ? 'Active' : 'Connected',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isActive ? ext.primaryOrange : ext.textMuted,
                                  fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!isActive)
                          TextButton(
                            onPressed: () {
                              connection.selectActiveDevice(device);
                              Navigator.pop(sheetContext);
                              context.showAppSnackBar('Selected: ${device.deviceName}');
                            },
                            child: const Text('Select', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        IconButton(
                          icon: Icon(Icons.close_rounded, color: ext.danger, size: 18),
                          tooltip: 'Disconnect',
                          onPressed: () {
                            ConfirmDisconnectDialog.show(
                              context,
                              deviceName: device.deviceName,
                              onDisconnect: () {
                                connection.disconnectDevice(device);
                                if (sheetContext.mounted) Navigator.pop(sheetContext);
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final connection = ref.watch(appConnectionProvider);
    final settings = ref.watch(settingsProvider);
    final ext = context.appColors;
    final isDesktop = (Platform.isWindows || Platform.isMacOS || Platform.isLinux) &&
        MediaQuery.sizeOf(context).width >= 720;

    final isConnected = connection.isConnected;
    final connectedDevice = connection.connectedDevice;
    final connectedDevices = connection.connectedDevices;
    final isScanning = connection.isDiscovering;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isDesktop ? 920 : double.infinity),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isDesktop ? 32 : 18,
                  ).copyWith(
                    top: FsAppBar.bodyTopPadding(context) - MediaQuery.paddingOf(context).top + 8,
                    bottom: isDesktop ? 24 : 88,
                  ),
                  child: Column(
                    children: [
                      // ── Active Connected Device ListTile Container (compact) ──
                      if (isConnected && connectedDevice != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                ext.primaryOrange.withValues(alpha: 0.14),
                                const Color(0xFF111115),
                              ],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: ext.primaryOrange.withValues(alpha: 0.45),
                              width: 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: ext.primaryOrange.withValues(alpha: 0.10),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: ext.primaryOrange.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                connectedDevice.deviceType == 'pc' ||
                                        connectedDevice.deviceType == 'windows' ||
                                        connectedDevice.deviceType == 'macos'
                                    ? Icons.laptop_mac_rounded
                                    : Icons.smartphone_rounded,
                                color: ext.primaryOrange,
                                size: 22,
                              ),
                            ),
                            title: Text(
                              connectedDevice.deviceName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            subtitle: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: ext.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Connected',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: ext.success,
                                  ),
                                ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(Icons.send_rounded, color: ext.primaryOrange),
                                  tooltip: 'Send Files',
                                  onPressed: () => _handleQuickSend(context),
                                ),
                                IconButton(
                                  icon: Icon(Icons.close_rounded, color: ext.danger),
                                  tooltip: 'Disconnect',
                                  onPressed: () => ConfirmDisconnectDialog.show(
                                    context,
                                    deviceName: connectedDevice.deviceName,
                                    onDisconnect: () => connection.disconnect(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      // ── Centered Radar Scanner + Nearby Devices List ──
                      const Expanded(
                        child: DiscoveryScreen(embedded: true),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── FastShare Floating Glassmorphic App Bar ──
          FsAppBar(
            title: 'FastShare',
            titleFontSize: 20,
            leading: Tooltip(
              message: settings.deviceName,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: ext.primaryOrange.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _getPlatformIcon(),
                  size: 18,
                  color: ext.primaryOrange,
                ),
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.qr_code_2_rounded, color: Colors.white),
                  tooltip: 'QR Code',
                  onPressed: () => QrPairSheet.show(context),
                ),
                const SizedBox(width: 6),
                ConnectionStatusBadge(
                  isConnected: isConnected,
                  connectedDevice: connectedDevice,
                  connectedCount: connectedDevices.length,
                  isScanning: isScanning,
                  onTap: connectedDevices.length > 1
                      ? () => _showConnectedDevicesModal(context, connection)
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

}
