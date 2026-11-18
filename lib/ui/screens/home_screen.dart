import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/core/networking/app_connection.dart' as app;
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/utilities/permission_helper.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/theme/app_animations.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';
import 'package:fastshare/ui/adaptive/adaptive_file_picker.dart';
import 'package:fastshare/ui/widgets/fs_app_bar.dart';
import 'package:fastshare/ui/widgets/qr_pair_sheet.dart';
import 'package:fastshare/ui/widgets/shared/connection_status_badge.dart';
import 'package:fastshare/ui/widgets/shared/confirm_disconnect_dialog.dart';
import 'package:fastshare/ui/widgets/shared/section_header.dart';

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
      ref.read(navigationIndexProvider.notifier).setIndex(1);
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
            ref.read(navigationIndexProvider.notifier).setIndex(2);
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
                child: ListView(
                  physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                  padding: EdgeInsets.symmetric(
                    horizontal: isDesktop ? 32 : 18,
                    vertical: 14,
                  ).copyWith(
                    top: FsAppBar.bodyTopPadding(context) - MediaQuery.paddingOf(context).top + 4,
                    bottom: isDesktop ? 40 : 96,
                  ),
                  children: [
                    // ── Active Connected Device Session Card (if connected) ──
                    if (isConnected && connectedDevice != null) ...[
                      _buildActiveSessionCard(context, ref, connection, connectedDevice, ext),
                      const SizedBox(height: 16),
                    ],

                    // ── TWO Action Containers: Scan & QR Code ──
                    _buildTwoActionPanels(context, ref, ext, isDesktop),

                    const SizedBox(height: 16),

                    // ── Recent Device (if available) ──
                    if (settings.lastDeviceName != null && settings.lastDeviceName!.isNotEmpty) ...[
                      const SectionHeader(title: 'Device'),
                      const SizedBox(height: 6),
                      _buildRecentDeviceCard(context, ref, settings.lastDeviceName!, ext),
                      const SizedBox(height: 16),
                    ],

                    // ── Storage Destination ──
                    const SectionHeader(title: 'Storage'),
                    const SizedBox(height: 6),
                    _buildStorageCard(context, ref, settings.downloadPath, ext),
                  ],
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
            trailing: ConnectionStatusBadge(
              isConnected: isConnected,
              connectedDevice: connectedDevice,
              connectedCount: connectedDevices.length,
              isScanning: isScanning,
              onTap: connectedDevices.length > 1
                  ? () => _showConnectedDevicesModal(context, connection)
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveSessionCard(
    BuildContext context,
    WidgetRef ref,
    app.AppConnection connection,
    DeviceModel device,
    AppThemeExtension ext,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF111115),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: ext.success.withValues(alpha: 0.35), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: ext.success.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ext.success,
                      boxShadow: [
                        BoxShadow(color: ext.success, blurRadius: 6, spreadRadius: 1),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Connected',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: ext.success,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_outlined, size: 12, color: ext.success),
                    const SizedBox(width: 4),
                    Text(
                      'Secure',
                      style: TextStyle(
                        color: ext.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            device.deviceName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Ready To Share',
            style: TextStyle(
              color: ext.textMuted,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ext.primaryOrange,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.file_upload_outlined, size: 18),
                  label: const Text(
                    'Send',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  onPressed: () => _handleQuickSend(context),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ext.danger,
                  side: BorderSide(color: ext.danger.withValues(alpha: 0.4), width: 0.8),
                  minimumSize: const Size(100, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  ConfirmDisconnectDialog.show(
                    context,
                    deviceName: device.deviceName,
                    onDisconnect: () => connection.disconnect(),
                  );
                },
                child: const Text(
                  'Disconnect',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Exactly TWO action containers: Scan & QR Code (Receive), perfectly aligned.
  Widget _buildTwoActionPanels(
    BuildContext context,
    WidgetRef ref,
    AppThemeExtension ext,
    bool isDesktop,
  ) {
    final cardScan = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111115),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x1FFFFFFF), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: ext.primaryOrange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.radar_rounded, color: ext.primaryOrange, size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Scan',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Find Nearby Devices',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: ext.textMuted, height: 1.3),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: ext.primaryOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () async {
                await _checkPermissions();
                ref.read(navigationIndexProvider.notifier).setIndex(1); // Jump to Radar
              },
              child: const Text(
                'Scan',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );

    final cardQr = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111115),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x1FFFFFFF), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.qr_code_2_rounded, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'QR Code',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Receive Via QR Code',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: ext.textMuted, height: 1.3),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0x26FFFFFF), width: 0.8),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => QrPairSheet.show(context),
              child: const Text(
                'QR Code',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: cardScan),
        SizedBox(width: isDesktop ? 16 : 10),
        Expanded(child: cardQr),
      ],
    );
  }

  Widget _buildRecentDeviceCard(
    BuildContext context,
    WidgetRef ref,
    String lastDeviceName,
    AppThemeExtension ext,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF111115),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x1FFFFFFF), width: 0.8),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: ext.primaryOrange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.devices_rounded, color: ext.primaryOrange, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lastDeviceName,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  'Paired Device',
                  style: TextStyle(fontSize: 11, color: ext.textMuted),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Connect To $lastDeviceName',
            child: AppAnimations.scaleOnTap(
              onTap: () {
                ref.read(navigationIndexProvider.notifier).setIndex(1);
              },
              child: Container(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 44),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: ext.primaryOrange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Connect',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ext.primaryOrange,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStorageCard(
    BuildContext context,
    WidgetRef ref,
    String downloadPath,
    AppThemeExtension ext,
  ) {
    return Semantics(
      button: true,
      label: 'Save Path: $downloadPath. Tap To Change.',
      child: AppAnimations.scaleOnTap(
        onTap: () {
          ref.read(navigationIndexProvider.notifier).setIndex(4); // Settings Screen
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF111115),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0x1FFFFFFF), width: 0.8),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.folder_outlined, color: Colors.white70, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Save Path',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      downloadPath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: ext.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: ext.textMuted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
