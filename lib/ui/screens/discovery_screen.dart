import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/core/networking/app_connection.dart' as app;
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/theme/app_animations.dart';
import 'package:fastshare/ui/widgets/fs_app_bar.dart';
import 'package:fastshare/ui/widgets/qr_pair_sheet.dart';
import 'package:fastshare/ui/widgets/shared/section_header.dart';
import 'package:fastshare/ui/widgets/shared/confirm_disconnect_dialog.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';

/// Minimalist, unslopped Radar Discovery Screen.
/// Follows strict manual discovery and auto-stop rules:
/// - Auto-stops scanning immediately once a device is connected
/// - Prominently displays the connected device list and status
/// - Allows the user to manually scan for additional / second devices
/// - Zero layout shifts on pulse animation via rigid 220x220 bounding box
class DiscoveryScreen extends ConsumerStatefulWidget {
  final bool embedded;
  const DiscoveryScreen({super.key, this.embedded = false});

  @override
  ConsumerState<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends ConsumerState<DiscoveryScreen>
    with
        SingleTickerProviderStateMixin,
        AutomaticKeepAliveClientMixin<DiscoveryScreen> {
  @override
  bool get wantKeepAlive => true;

  late final app.AppConnection _connection;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;
  bool _isScanning = false;
  String? _connectingDeviceName;

  @override
  void initState() {
    super.initState();
    _connection = ref.read(appConnectionProvider);
    _connection.addListener(_onConnectionStateChanged);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _pulseAnimation = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeOut,
    );
  }

  void _onConnectionStateChanged() {
    if (!mounted) return;
    if (_connection.isConnected) {
      final device = _connection.connectedDevice;
      if (device != null) {
        ref
            .read(settingsProvider.notifier)
            .setLastDevice(device.deviceName, device.deviceType);
      }
      setState(() {
        _connectingDeviceName = null;
      });
    } else {
      if (mounted) setState(() {});
    }
  }

  Future<void> _checkPermissions() async {
    if (Platform.isAndroid) {
      await [Permission.nearbyWifiDevices].request();
    }
  }

  Future<void> _startManualScan() async {
    if (_isScanning) return;
    await _checkPermissions();

    setState(() {
      _isScanning = true;
      _connectingDeviceName = null;
    });

    _pulseController.repeat();
    await ref.read(scanDevicesUseCaseProvider).startScan();
    if (mounted) setState(() {});
  }

  void _pauseScan() {
    if (!_isScanning && !_pulseController.isAnimating) return;
    _pulseController.stop();
    _pulseController.reset();
    ref.read(scanDevicesUseCaseProvider).stopScan();
    if (mounted) {
      setState(() {
        _isScanning = false;
        _connectingDeviceName = null;
      });
    }
  }

  Future<void> _connectToDevice(DeviceModel device) async {
    setState(() {
      _connectingDeviceName = device.deviceName;
    });

    final result = await ref.read(connectDeviceUseCaseProvider).call(device);
    if (!mounted) return;

    result.when(
      success: (_) {
        _pauseScan();
        setState(() {
          _connectingDeviceName = null;
        });
      },
      error: (failure) {
        setState(() {
          _connectingDeviceName = null;
        });
        context.showAppSnackBar(failure.message, isError: true);
      },
    );
  }

  @override
  void dispose() {
    _connection.removeListener(_onConnectionStateChanged);
    _pulseController.dispose();
    _connection.stopDiscovery();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // When switching tabs away from Share/Radar, automatically pause discovery
    ref.listen<int>(navigationIndexProvider, (prev, next) {
      if (next != 0 && _isScanning) {
        _pauseScan();
      }
    });

    ref.watch(appConnectionProvider);
    final ext = context.appColors;
    final isDesktop = MediaQuery.sizeOf(context).width >= 720;
    final isConnected = _connection.isConnected;
    final connectedDevice = _connection.connectedDevice;

    final bodyContent = StreamBuilder<List<DeviceModel>>(
              stream: _connection.orchestrator.discoveredDevices,
              initialData: _connection.orchestrator.currentDevices,
              builder: (context, snapshot) {
                final allDiscovered = snapshot.data ?? [];
                // Filter out the currently connected device from the discovered list
                final otherDevices = allDiscovered
                    .where(
                      (d) =>
                          connectedDevice == null || d.ip != connectedDevice.ip,
                    )
                    .toList();

                if (_connection.state == app.ConnectionState.connecting ||
                    _connectingDeviceName != null) {
                  return _buildConnectingState(ext, _connectingDeviceName);
                }

                final hasDevices =
                    otherDevices.isNotEmpty ||
                    (isConnected && connectedDevice != null);

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final double topSpace = widget.embedded
                        ? (otherDevices.isNotEmpty
                            ? 16.0
                            : ((constraints.maxHeight - 260) / 2).clamp(
                                16.0,
                                280.0,
                              ))
                        : (hasDevices
                            ? 76.0
                            : ((constraints.maxHeight - 290) / 2).clamp(
                                76.0,
                                360.0,
                              ));

                    return Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: isDesktop ? 840 : double.infinity,
                        ),
                        child: CustomScrollView(
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          slivers: [
                            SliverToBoxAdapter(
                              child: SizedBox(height: topSpace),
                            ),

                            // ── 1. Central Beacon / Radar Pulse (Centered in screen) ──
                            SliverToBoxAdapter(
                              child: Center(child: _buildBeacon(ext)),
                            ),

                            // ── 2. Status Indicator ──
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Center(
                                  child: Semantics(
                                    liveRegion: _isScanning,
                                    child: Text(
                                      _isScanning
                                          ? 'Scanning…'
                                          : (isConnected &&
                                                    connectedDevice != null
                                                ? 'Connected: ${connectedDevice.deviceName}'
                                                : 'Tap To Scan'),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: _isScanning
                                            ? ext.primaryOrange
                                            : ext.textMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            const SliverToBoxAdapter(
                              child: SizedBox(height: 24),
                            ),

                            // ── 3. Available Listed Devices UNDER the Radar ──
                            // Active Connected Device (under the radar, standalone mode only)
                            if (!widget.embedded && isConnected && connectedDevice != null) ...[
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 8,
                                  ),
                                  child: _buildConnectedDeviceCard(
                                    connectedDevice,
                                    ext,
                                  ),
                                ),
                              ),
                              const SliverToBoxAdapter(
                                child: SizedBox(height: 12),
                              ),
                            ],

                            // Nearby Discovered Devices (under the radar)
                            if (otherDevices.isNotEmpty) ...[
                              SliverToBoxAdapter(
                                child: SectionHeader(
                                  title: 'Devices (${otherDevices.length})',
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                              SliverPadding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                ),
                                sliver: SliverList(
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) => _buildDeviceCard(
                                      context,
                                      otherDevices[index],
                                      ext,
                                    ),
                                    childCount: otherDevices.length,
                                  ),
                                ),
                              ),
                            ],

                            SliverToBoxAdapter(
                              child: SizedBox(height: widget.embedded ? 24 : 100),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            );

    if (widget.embedded) {
      return bodyContent;
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(child: bodyContent),

          // ── App Bar with Unified QR Trigger ──
          FsAppBar(
            title: 'Radar',
            titleFontSize: 20,
            trailing: IconButton(
              icon: const Icon(
                Icons.qr_code_2_rounded,
                size: 20,
                color: Colors.white70,
              ),
              tooltip: 'QR',
              onPressed: () => QrPairSheet.show(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectedDeviceCard(DeviceModel device, AppThemeExtension ext) {
    IconData icon = Icons.smartphone_rounded;
    if (device.deviceType == 'windows' ||
        device.deviceType == 'macos' ||
        device.deviceType == 'linux' ||
        device.deviceType == 'pc') {
      icon = Icons.laptop_mac_rounded;
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF111115),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: ext.success.withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: ext.success.withValues(alpha: 0.08),
            blurRadius: 20,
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
                        BoxShadow(
                          color: ext.success,
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Device',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: ext.success,
                    ),
                  ),
                ],
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ext.danger,
                  side: BorderSide(
                    color: ext.danger.withValues(alpha: 0.4),
                    width: 0.8,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 30),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  ConfirmDisconnectDialog.show(
                    context,
                    deviceName: device.deviceName,
                    onDisconnect: () => _connection.disconnect(),
                  );
                },
                child: const Text(
                  'Disconnect',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: ext.primaryOrange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: ext.primaryOrange, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.deviceName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: ext.success,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Ready',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: ext.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: ext.primaryOrange,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.file_upload_outlined, size: 16),
                label: const Text(
                  'Send',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                ),
                onPressed: () {
                  ref
                      .read(navigationIndexProvider.notifier)
                      .setIndex(2); // Jump to Transfer
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBeacon(AppThemeExtension ext) {
    return RepaintBoundary(
      child: Semantics(
        button: true,
        label: _isScanning
            ? 'Stop Radar Device Scan'
            : 'Start Radar Device Scan',
        child: AppAnimations.scaleOnTap(
          onTap: () {
            if (_isScanning) {
              _pauseScan();
            } else {
              _startManualScan();
            }
          },
          child: SizedBox(
            width: 220,
            height: 220,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (_isScanning) ...[
                  // Concentric Pulse Ring 1
                  AnimatedBuilder(
                    animation: _pulseAnimation,
                    builder: (context, _) {
                      final val = _pulseAnimation.value;
                      final size = 92.0 + (val * 118.0);
                      final opacity = (1.0 - val).clamp(0.0, 1.0) * 0.45;
                      return Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ext.primaryOrange.withValues(alpha: opacity),
                            width: 1.5,
                          ),
                        ),
                      );
                    },
                  ),
                  // Concentric Pulse Ring 2 (Staggered Phase)
                  AnimatedBuilder(
                    animation: _pulseAnimation,
                    builder: (context, _) {
                      final raw = (_pulseAnimation.value + 0.5) % 1.0;
                      final size = 92.0 + (raw * 96.0);
                      final opacity = (1.0 - raw).clamp(0.0, 1.0) * 0.3;
                      return Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ext.primaryOrange.withValues(alpha: opacity),
                            width: 1.2,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                // Central Radar button (Rigid 88x88)
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isScanning
                        ? const Color(0xFF1E1108)
                        : const Color(0xFF111115),
                    border: Border.all(
                      color: _isScanning
                          ? ext.primaryOrange.withValues(alpha: 0.6)
                          : const Color(0x26FFFFFF),
                      width: 1.5,
                    ),
                    boxShadow: _isScanning
                        ? [
                            BoxShadow(
                              color: ext.primaryOrange.withValues(alpha: 0.35),
                              blurRadius: 28,
                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    _isScanning ? Icons.radar_rounded : Icons.radar_outlined,
                    color: _isScanning ? ext.primaryOrange : Colors.white70,
                    size: 36,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceCard(
    BuildContext context,
    DeviceModel device,
    AppThemeExtension ext,
  ) {
    IconData deviceIcon = Icons.smartphone_rounded;
    if (device.deviceType == 'windows' ||
        device.deviceType == 'macos' ||
        device.deviceType == 'linux' ||
        device.deviceType == 'pc') {
      deviceIcon = Icons.laptop_mac_rounded;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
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
            child: Icon(deviceIcon, color: ext.primaryOrange, size: 20),
          ),
          const SizedBox(width: 14),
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
                  device.deviceType.isNotEmpty
                      ? device.deviceType.toUpperCase()
                      : 'DEVICE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: ext.textMuted,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Connect To ${device.deviceName}',
            child: AppAnimations.scaleOnTap(
              onTap: () => _connectToDevice(device),
              child: Container(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 44),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: ext.primaryOrange,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'Connect',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectingState(AppThemeExtension ext, String? deviceName) {
    final step = _connection.connectionStep;
    final err = _connection.lastConnectionError;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: ext.primaryOrange,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              deviceName != null ? 'Connecting To $deviceName' : 'Connecting',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              step.isNotEmpty ? step : 'Connecting…',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: ext.textMuted, height: 1.4),
            ),
            if (err != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: ext.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: ext.danger.withValues(alpha: 0.3),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  err,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ext.danger, fontSize: 12),
                ),
              ),
            ],
            const SizedBox(height: 24),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white70,
                side: const BorderSide(color: Color(0x33FFFFFF), width: 0.8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 11,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                setState(() {
                  _connectingDeviceName = null;
                });
                _pauseScan();
              },
              child: const Text(
                'Cancel',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
