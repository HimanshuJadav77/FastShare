import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/core/networking/app_connection.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';

/// Unified, secure modal for QR Code pairing and camera scanning.
/// Consolidates pairing into token-based zero-exposure interface:
/// - Tab 0: Code (Renders local QR code + security token for peers to scan)
/// - Tab 1: Scan (Live camera viewfinder on mobile; desktop redirects to Radar)
class QrPairSheet extends ConsumerStatefulWidget {
  final int initialTab;
  const QrPairSheet({super.key, this.initialTab = 0});

  static bool _isShowing = false;

  static Future<void> show(BuildContext context, {int initialTab = 0}) async {
    if (_isShowing) return;
    _isShowing = true;
    try {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => QrPairSheet(initialTab: initialTab),
      );
    } finally {
      _isShowing = false;
    }
  }

  @override
  ConsumerState<QrPairSheet> createState() => _QrPairSheetState();
}

class _QrPairSheetState extends ConsumerState<QrPairSheet>
    with SingleTickerProviderStateMixin {
  late int _selectedTab;
  String? _localIp;
  List<String> _localIps = [];
  late final String _securityToken;

  // Camera scanner state
  MobileScannerController? _scannerController;
  bool _hasCameraPermission = false;
  bool _cameraPermissionChecked = false;
  bool _isProcessingCode = false;
  bool _isTorchOn = false;
  bool _isFetchingIp = false;
  late final AnimationController _laserAnim;

  bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    final currentSession = ref
        .read(appConnectionProvider)
        .sessionManager
        .currentToken;
    if (currentSession.isNotEmpty) {
      _securityToken = currentSession.length >= 8
          ? currentSession.substring(0, 8).toUpperCase()
          : currentSession.toUpperCase();
    } else {
      final rand = Random()
          .nextInt(0xFFFFFF)
          .toRadixString(16)
          .padLeft(6, '0')
          .toUpperCase();
      _securityToken = 'FS-$rand';
    }

    // Desktop devices cannot use camera scanning; clamp initial tab to 0
    _selectedTab = (!_isMobile && widget.initialTab == 1)
        ? 0
        : widget.initialTab;
    _laserAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );
    if (_selectedTab == 1 && _isMobile) {
      _laserAnim.repeat(reverse: true);
    }

    _fetchIp();

    if (_selectedTab == 1 && _isMobile) {
      _initCamera();
    }
  }

  Future<void> _fetchIp() async {
    if (_isFetchingIp) return;
    _isFetchingIp = true;
    try {
      final conn = ref.read(appConnectionProvider);
      await conn.ensureServerListening();
      final allIps = await conn.orchestrator.wifiService.getAllLocalIps();
      final ip = allIps.isNotEmpty
          ? allIps.first
          : await conn.orchestrator.wifiService.getLocalIp();
      if (mounted) {
        setState(() {
          _localIps = allIps;
          _localIp = ip ?? '127.0.0.1';
        });
      }
    } finally {
      _isFetchingIp = false;
    }
  }

  Future<void> _initCamera() async {
    if (!_isMobile) {
      return; // Strict restriction: PCs and laptops do not use camera scanning
    }
    final status = await Permission.camera.status;
    if (status.isGranted) {
      _startScanner();
    } else {
      final req = await Permission.camera.request();
      if (req.isGranted) {
        _startScanner();
      } else {
        if (mounted) {
          setState(() {
            _hasCameraPermission = false;
            _cameraPermissionChecked = true;
          });
        }
      }
    }
  }

  void _startScanner() {
    if (!_isMobile || _scannerController != null) return;
    _scannerController = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
      torchEnabled: false,
    );
    if (mounted) {
      setState(() {
        _hasCameraPermission = true;
        _cameraPermissionChecked = true;
      });
    }
  }

  void _onTabChanged(int index) {
    if (_selectedTab == index) return;
    setState(() => _selectedTab = index);

    if (index == 0) {
      ref.read(appConnectionProvider).ensureServerListening();
      _fetchIp();
    }

    if (_isMobile && index == 1) {
      _laserAnim.repeat(reverse: true);
      if (_scannerController == null) {
        _initCamera();
      }
    } else {
      _laserAnim.stop();
      if (_scannerController != null) {
        _scannerController?.dispose();
        _scannerController = null;
      }
    }
  }

  void _handleBarcode(BarcodeCapture capture) {
    if (_isProcessingCode) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _connectWithPayload(raw);
        break;
      }
    }
  }

  void _connectWithPayload(String payload) async {
    if (_isProcessingCode) return;
    setState(() => _isProcessingCode = true);
    HapticFeedback.mediumImpact();

    String targetIp = '';
    List<String> candidateIps = [];
    int targetPort = 45556;
    String targetName = 'Direct Device';
    String targetType = 'unknown';

    try {
      if (payload.startsWith('{') && payload.endsWith('}')) {
        final json = jsonDecode(payload) as Map<String, dynamic>;

        // TTL / Expiration check
        if (json.containsKey('exp')) {
          final expMs = (json['exp'] as num?)?.toInt() ?? 0;
          if (expMs > 0 && DateTime.now().millisecondsSinceEpoch > expMs) {
            setState(() => _isProcessingCode = false);
            context.showAppSnackBar('QR Expired', isError: true);
            return;
          }
        }

        targetIp = (json['ip'] as String? ?? '').trim();
        targetPort = (json['port'] as num?)?.toInt() ?? 45556;
        targetName = (json['name'] as String? ?? 'Direct Device').trim();
        targetType =
            (json['device_type'] as String? ??
                    json['type'] as String? ??
                    'unknown')
                .trim();
        if (json['ips'] is List) {
          candidateIps = (json['ips'] as List)
              .whereType<String>()
              .where((s) => s.trim().isNotEmpty)
              .toList();
        }
      } else if (payload.startsWith('fastshare://')) {
        final uri = Uri.tryParse(payload);
        if (uri != null) {
          targetIp = uri.host;
          targetPort = uri.hasPort ? uri.port : 45556;
          targetName = uri.queryParameters['name'] ?? 'Direct Device';
          targetType = uri.queryParameters['type'] ?? 'unknown';
        }
      } else {
        final cleaned = payload
            .replaceAll('http://', '')
            .replaceAll('https://', '');
        if (cleaned.contains(':')) {
          final parts = cleaned.split(':');
          targetIp = parts.first.trim();
          targetPort = int.tryParse(parts.last.trim()) ?? 45556;
        } else {
          targetIp = cleaned.trim();
        }
      }
    } catch (_) {
      targetIp = payload.trim();
    }

    if (targetIp.isEmpty && candidateIps.isEmpty) {
      setState(() => _isProcessingCode = false);
      context.showAppSnackBar('Invalid QR Code', isError: true);
      return;
    }

    if (targetIp.isEmpty && candidateIps.isNotEmpty) {
      targetIp = candidateIps.first;
    }
    if (!candidateIps.contains(targetIp)) {
      candidateIps.insert(0, targetIp);
    }

    final targetDevice = DeviceModel(
      deviceId: 'qr-$targetIp',
      deviceName: targetName,
      deviceType: targetType,
      ip: targetIp,
      port: targetPort,
    );

    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);

    final result = await ref
        .read(connectDeviceUseCaseProvider)
        .call(targetDevice, candidateIps);

    result.when(
      success: (connected) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Connected: ${connected.deviceName}'),
            backgroundColor: const Color(0xFF141418),
            behavior: SnackBarBehavior.floating,
          ),
        );
      },
      error: (failure) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(failure.message),
            backgroundColor: const Color(0xFF141418),
            behavior: SnackBarBehavior.floating,
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _laserAnim.dispose();
    _scannerController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppConnection?>(appConnectionProvider, (prev, next) {
      if (next?.isConnected == true && mounted) {
        Navigator.pop(context);
      }
    });

    final settings = ref.watch(settingsProvider);
    final ext = context.appColors;
    final size = MediaQuery.sizeOf(context);
    final isDesktop = size.width >= 720;

    final String deviceType = Platform.isAndroid
        ? 'android'
        : (Platform.isWindows
              ? 'windows'
              : (Platform.isMacOS
                    ? 'macos'
                    : (Platform.isLinux ? 'linux' : 'pc')));

    final qrPayload = jsonEncode({
      'protocol': 'fastshare',
      'version': 2,
      'name': settings.deviceName,
      'device_type': deviceType,
      'token': _securityToken,
      'ip': _localIp ?? '127.0.0.1',
      'ips': _localIps.isNotEmpty
          ? _localIps
          : [if (_localIp != null) _localIp! else '127.0.0.1'],
      'port': 45556,
      'exp':
          DateTime.now().millisecondsSinceEpoch +
          (10 * 60 * 1000), // 10-minute security TTL
    });

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 540 : double.infinity,
        ),
        child: Container(
          constraints: BoxConstraints(maxHeight: size.height * 0.88),
          decoration: BoxDecoration(
            color: const Color(0xFF0D0D11),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: ext.surfaceBorder, width: 0.8),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            14,
            20,
            MediaQuery.paddingOf(context).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),

              // Title Bar
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'QR',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.4,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                      size: 20,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Segmented Navigation (Mobile: Code & Scan)
              if (_isMobile) ...[
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16161C),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0x24FFFFFF),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    children: [
                      _buildSegmentTab(
                        0,
                        'Code',
                        Icons.qr_code_2_outlined,
                        Icons.qr_code_2_rounded,
                        ext,
                      ),
                      _buildSegmentTab(
                        1,
                        'Scan',
                        Icons.qr_code_scanner_outlined,
                        Icons.qr_code_scanner_rounded,
                        ext,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Tab View Body
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: _isMobile
                      ? (_selectedTab == 0
                            ? _buildMyCodeView(qrPayload, ext)
                            : _buildCameraScanView(ext))
                      : _buildMyCodeView(qrPayload, ext),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSegmentTab(
    int index,
    String label,
    IconData icon,
    IconData selectedIcon,
    AppThemeExtension ext,
  ) {
    final isSelected = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => _onTabChanged(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: isSelected ? ext.primaryOrange : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isSelected ? selectedIcon : icon,
                size: 16,
                color: isSelected ? Colors.white : ext.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? Colors.white : ext.textMuted,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMyCodeView(String qrPayload, AppThemeExtension ext) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _isMobile ? 'Scan With Another Device' : 'Scan With FastShare App',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: ext.textMuted),
        ),
        const SizedBox(height: 18),

        // QR Code Container
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: ext.primaryOrange.withValues(alpha: 0.2),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: QrImageView(
            data: qrPayload,
            version: QrVersions.auto,
            size: 190,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(
              eyeShape: QrEyeShape.square,
              color: Color(0xFF101014),
            ),
            dataModuleStyle: const QrDataModuleStyle(
              dataModuleShape: QrDataModuleShape.square,
              color: Color(0xFF101014),
            ),
          ),
        ),
        const SizedBox(height: 18),

        // Security Token card with copy
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFF16161C),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x24FFFFFF), width: 0.8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 18,
                    color: ext.primaryOrange,
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Security Token',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: ext.textMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _securityToken,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(
                  Icons.copy_rounded,
                  size: 16,
                  color: Colors.white70,
                ),
                tooltip: 'Copy Token',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _securityToken));
                  context.showAppSnackBar('Token Copied');
                },
              ),
            ],
          ),
        ),

        if (!_isMobile) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: ext.primaryOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.radar_rounded, size: 18),
              label: const Text(
                'Radar',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              onPressed: () {
                Navigator.pop(context);
                ref.read(navigationIndexProvider.notifier).setIndex(0);
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCameraScanView(AppThemeExtension ext) {
    if (!_isMobile) {
      return const SizedBox.shrink();
    }

    if (!_cameraPermissionChecked) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: ext.primaryOrange,
          ),
        ),
      );
    }

    if (!_hasCameraPermission || _scannerController == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        child: Column(
          children: [
            const Icon(
              Icons.camera_alt_outlined,
              color: Colors.white60,
              size: 40,
            ),
            const SizedBox(height: 14),
            const Text(
              'Camera Access Required',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Enable camera access to scan device QR codes directly.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: ext.textMuted),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: ext.primaryOrange,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _initCamera,
              child: const Text(
                'Grant Camera',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        // Camera Viewport (Pitch-black background, no white container)
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Container(
            height: 270,
            width: double.infinity,
            color: Colors.black,
            child: Stack(
              alignment: Alignment.center,
              children: [
                MobileScanner(
                  controller: _scannerController!,
                  fit: BoxFit.cover,
                  placeholderBuilder: (context) =>
                      const ColoredBox(color: Colors.black),
                  onDetect: _handleBarcode,
                ),
                // Bordered Reticle Frame (Transparent inside, crisp flame orange border)
                Container(
                  width: 195,
                  height: 195,
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: ext.primaryOrange, width: 2.2),
                  ),
                ),
                // Scanning Laser Indicator
                AnimatedBuilder(
                  animation: _laserAnim,
                  builder: (context, _) => Positioned(
                    top: 45 + (_laserAnim.value * 180),
                    left: 55,
                    right: 55,
                    child: Container(
                      height: 2,
                      decoration: BoxDecoration(
                        color: ext.primaryOrange,
                        boxShadow: [
                          BoxShadow(
                            color: ext.primaryOrange,
                            blurRadius: 8,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: Icon(
                _isTorchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                color: _isTorchOn ? ext.primaryOrange : Colors.white70,
                size: 20,
              ),
              onPressed: () async {
                await _scannerController?.toggleTorch();
                setState(() => _isTorchOn = !_isTorchOn);
              },
            ),
            const SizedBox(width: 12),
            IconButton(
              icon: const Icon(
                Icons.flip_camera_ios_rounded,
                color: Colors.white70,
                size: 20,
              ),
              onPressed: () => _scannerController?.switchCamera(),
            ),
          ],
        ),
      ],
    );
  }
}
