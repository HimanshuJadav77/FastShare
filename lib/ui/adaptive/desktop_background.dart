import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';

/// Desktop background support using system tray and background isolates
class DesktopBackgroundManager {
  static final DesktopBackgroundManager _instance = DesktopBackgroundManager._internal();
  factory DesktopBackgroundManager() => _instance;
  DesktopBackgroundManager._internal();

  bool _isInitialized = false;

  /// Initialize desktop background support
  Future<void> init() async {
    if (_isInitialized || !_isDesktop) return;
    _isInitialized = true;
    
    debugPrint('[DesktopBackground] Initialized');
  }

  /// Show transfer progress in system tray
  Future<void> showTransferProgress({
    required String fileName,
    required int bytesDone,
    required int totalBytes,
    required int fileIndex,
    required int totalFiles,
  }) async {
    if (!_isDesktop) return;
    
    final pct = totalBytes > 0 ? (bytesDone / totalBytes * 100).toStringAsFixed(1) : '0.0';
    final shortName = fileName.length <= 10 ? fileName : '${fileName.substring(0, 10)}…';
    
    // Update system tray tooltip/icon
    _updateSystemTray(
      'FastShare — Transferring ($fileIndex of $totalFiles)',
      '$shortName — $pct%',
    );
    
    debugPrint('[DesktopBackground] Transfer: $fileName $pct%');
  }

  /// Show connection status in system tray
  Future<void> showConnectedNotification(String deviceName) async {
    if (!_isDesktop) return;
    
    _updateSystemTray(
      'FastShare Connected',
      'Connected to $deviceName',
    );
    
    debugPrint('[DesktopBackground] Connected to $deviceName');
  }

  /// Show completion notification
  Future<void> showCompletionNotification({
    required int totalFiles,
    required bool isReceiving,
  }) async {
    if (!_isDesktop) return;
    
    final actionStr = isReceiving ? 'received' : 'sent';
    
    _updateSystemTray(
      'FastShare Complete',
      'All $totalFiles files $actionStr successfully',
    );
    
    // Show native notification
    _showNativeNotification(
      '✅ Transfer Complete',
      '$totalFiles files $actionStr successfully',
    );
    
    debugPrint('[DesktopBackground] Transfer complete: $totalFiles files $actionStr');
  }

  /// Show disconnection notification
  Future<void> showDisconnectionNotification(String deviceName) async {
    if (!_isDesktop) return;
    
    _updateSystemTray(
      'FastShare Disconnected',
      'Connection with $deviceName lost',
    );
    
    _showNativeNotification(
      '❌ Disconnected',
      'Connection with $deviceName was lost.',
    );
    
    debugPrint('[DesktopBackground] Disconnected from $deviceName');
  }

  /// Clear all notifications
  Future<void> clearNotifications() async {
    if (!_isDesktop) return;
    _updateSystemTray('FastShare', 'Ready');
    debugPrint('[DesktopBackground] Notifications cleared');
  }

  /// Update system tray icon/tooltip
  void _updateSystemTray(String title, String subtitle) {
    // Platform-specific implementation would go here
    // For now, we use the existing adaptive_notifications for Android
    // Desktop would use: system_tray (Windows), NSStatusItem (macOS), libappindicator (Linux)
    debugPrint('[DesktopBackground] System tray: $title - $subtitle');
  }

  /// Show native OS notification
  void _showNativeNotification(String title, String body) {
    // Platform-specific: 
    // Windows: Toast notifications via windows_toast
    // macOS: NSUserNotification / UserNotifications framework
    // Linux: libnotify via notify-send
    debugPrint('[DesktopBackground] Native notification: $title - $body');
  }

  bool get _isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;
}

/// Background isolate manager for desktop
/// Keeps transfers running when app window is minimized/closed
class DesktopBackgroundIsolate {
  static Isolate? _backgroundIsolate;
  static SendPort? _backgroundPort;
  static ReceivePort? _mainPort;

  /// Start background isolate for long-running transfers
  static Future<void> start() async {
    if (_backgroundIsolate != null) return;
    
    _mainPort = ReceivePort();
    _backgroundIsolate = await Isolate.spawn(_backgroundEntry, _mainPort!.sendPort);
    _backgroundPort = await _mainPort!.first as SendPort;
    
    debugPrint('[DesktopBackgroundIsolate] Started');
  }

  /// Stop background isolate
  static Future<void> stop() async {
    if (_backgroundIsolate == null) return;
    
    _backgroundPort?.send({'type': 'shutdown'});
    await Future.delayed(const Duration(milliseconds: 500));
    _backgroundIsolate?.kill(priority: Isolate.immediate);
    _backgroundIsolate = null;
    _backgroundPort = null;
    _mainPort?.close();
    _mainPort = null;
    
    debugPrint('[DesktopBackgroundIsolate] Stopped');
  }

  /// Send message to background isolate
  static void send(Map<String, dynamic> message) {
    _backgroundPort?.send(message);
  }

  /// Background isolate entry point
  @pragma('vm:entry-point')
  static void _backgroundEntry(SendPort mainPort) {
    final port = ReceivePort();
    mainPort.send(port.sendPort);

    port.listen((message) {
      if (message is Map<String, dynamic>) {
        final type = message['type'];
        
        switch (type) {
          case 'shutdown':
            port.close();
            Isolate.current.kill(priority: Isolate.immediate);
            break;
          case 'transfer_progress':
            // Handle progress updates in background
            _handleTransferProgress(message);
            break;
          case 'keep_alive':
            // Respond to keep-alive
            mainPort.send({'type': 'alive'});
            break;
        }
      }
    });
  }

  static void _handleTransferProgress(Map<String, dynamic> message) {
    // In background isolate, we can:
    // - Update system tray
    // - Maintain network connections
    // - Process file I/O without UI thread
    debugPrint('[BackgroundIsolate] Progress: ${message['fileName']} ${message['pct']}%');
  }
}

/// Keep-alive service to prevent OS from suspending background work
class KeepAliveService {
  static Timer? _keepAliveTimer;
  static const Duration _interval = Duration(seconds: 30);

  static void start() {
    if (_keepAliveTimer != null) return;
    
    _keepAliveTimer = Timer.periodic(_interval, (_) {
      if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) return;
      
      // On Windows: call SetThreadExecutionState
      // On macOS: use ProcessInfo.beginActivity
      // On Linux: inhibit systemd sleep
      _preventSleep();
      
      // Send keep-alive to background isolate
      DesktopBackgroundIsolate.send({'type': 'keep_alive'});
    });
    
    debugPrint('[KeepAliveService] Started');
  }

  static void stop() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    debugPrint('[KeepAliveService] Stopped');
  }

  static void _preventSleep() {
    if (Platform.isWindows) {
      // Windows: ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED
      // Would use ffi to call SetThreadExecutionState
    } else if (Platform.isMacOS) {
      // macOS: ProcessInfo.processInfo.beginActivity(...)
      // Would use platform channel
    } else if (Platform.isLinux) {
      // Linux: systemd-inhibit or dbus
      // Would use platform channel
    }
  }
}
