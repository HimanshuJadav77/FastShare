import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:wifi_ftp/core/networking/app_connection.dart';
import 'package:wifi_ftp/core/providers.dart';
import 'package:wifi_ftp/core/transfer/transfer_queue.dart';
import 'package:wifi_ftp/main.dart';

class BackgroundService {
  static final BackgroundService _instance = BackgroundService._internal();
  factory BackgroundService() => _instance;
  BackgroundService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;

  bool showProgressEnabled = true;

  static const int connectionNotifId = 777;
  static const int transferNotifId = 888;

  // Notification batching
  Timer? _batchTimer;
  final Duration _batchInterval = const Duration(seconds: 1);
  _TransferProgressBatch? _pendingBatch;

  Future<void> init() async {
    if (_isInitialized) return;
    if (!Platform.isAndroid) return;

    await FlutterForegroundTask.requestNotificationPermission();

    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'fastshare_transfer_channel',
        channelName: 'File Transfers',
        channelDescription: 'Maintains background file transfers and connection status',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );

    const AndroidInitializationSettings initAndroid = AndroidInitializationSettings('@mipmap/ic_launcher');
    const InitializationSettings initSettings = InitializationSettings(android: initAndroid);
    
    await _notificationsPlugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (details) async {
        final conn = AppConnection();
        final ctx = AppConnection.navigatorKey?.currentContext;

        if (details.actionId == 'disconnect') {
          conn.disconnect();
        } else {
          if (conn.isConnected && ctx != null) {
            Navigator.pushNamed(ctx, '/dashboard');
            // Ensure persistent notification remains active after tap
            if (conn.connectedDevice != null) {
              showConnectedNotification(conn.connectedDevice!.deviceName);
            }
          } else {
            // App was closed or session ended — clear zombie notification & return to home
            await _notificationsPlugin.cancel(id: connectionNotifId);
            await FlutterForegroundTask.stopService();
            final freshCtx = AppConnection.navigatorKey?.currentContext;
            if (freshCtx != null && freshCtx.mounted) {
              Navigator.pushNamed(freshCtx, '/home');
            }
          }
        }
      },
    );

    // If app re-opened without an active connection, clean up leftover notifications from dead process
    if (!AppConnection().isConnected) {
      await _notificationsPlugin.cancel(id: connectionNotifId);
      await FlutterForegroundTask.stopService();
    }

    _isInitialized = true;
  }

  /// Show persistent connection notification when device pairs (ID 777)
  Future<void> showConnectedNotification(String deviceName) async {
    if (!Platform.isAndroid) return;
    try {
      await FlutterForegroundTask.startService(
        serviceId: connectionNotifId,
        notificationTitle: 'Connected to $deviceName',
        notificationText: 'Tap to view transfer dashboard',
      );

      await _notificationsPlugin.show(
        id: connectionNotifId,
        title: 'Connected to $deviceName',
        body: 'FastShare session active • Tap to open transfer dashboard',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'fastshare_connection_channel',
            'Connection Status',
            channelDescription: 'Maintains background connection status',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            onlyAlertOnce: true,
            autoCancel: false,
            actions: [
              AndroidNotificationAction(
                'open_dashboard',
                'View Transfer',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                'disconnect',
                'Disconnect',
                showsUserInterface: true,
              ),
            ],
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> startBackgroundTransfer(String fileName, {int fileIndex = 1, int totalFiles = 1, int initialProgress = 0, int initialMax = 100}) async {
    if (!Platform.isAndroid) return;
    final shortName = _truncateName(fileName);
    final title = 'FastShare — Transferring ($fileIndex of $totalFiles)';
    final pct = initialMax > 0 ? (initialProgress / initialMax * 100).toStringAsFixed(1) : '0.0';
    try {
      await FlutterForegroundTask.startService(
        serviceId: transferNotifId,
        notificationTitle: title,
        notificationText: '$shortName — $pct%',
      );
      _scheduleProgressNotification(
        fileName: fileName,
        progress: initialProgress,
        maxProgress: initialMax,
        fileIndex: fileIndex,
        totalFiles: totalFiles,
      );
    } catch (_) {}
  }

  Future<void> updateProgress({
    required String fileName,
    required int bytesDone,
    required int totalBytes,
    required int fileIndex,
    required int totalFiles,
  }) async {
    if (!Platform.isAndroid) return;
    _scheduleProgressNotification(
      fileName: fileName,
      progress: bytesDone,
      maxProgress: totalBytes,
      fileIndex: fileIndex,
      totalFiles: totalFiles,
    );
  }

  void _scheduleProgressNotification({
    required String fileName,
    required int progress,
    required int maxProgress,
    required int fileIndex,
    required int totalFiles,
  }) {
    if (!showProgressEnabled) return;

    _pendingBatch = _TransferProgressBatch(
      fileName: fileName,
      progress: progress,
      maxProgress: maxProgress,
      fileIndex: fileIndex,
      totalFiles: totalFiles,
      timestamp: DateTime.now(),
    );

    // Start batch timer if not already running
    _batchTimer ??= Timer.periodic(_batchInterval, (_) => _flushBatch());
  }

  void _flushBatch() {
    if (_pendingBatch == null) {
      _batchTimer?.cancel();
      _batchTimer = null;
      return;
    }

    final batch = _pendingBatch!;
    _pendingBatch = null;
    _showProgressNotification(
      fileName: batch.fileName,
      progress: batch.progress,
      maxProgress: batch.maxProgress,
      fileIndex: batch.fileIndex,
      totalFiles: batch.totalFiles,
    );
  }

  String _truncateName(String name) {
    if (name.length <= 10) return name;
    return '${name.substring(0, 10)}…';
  }

  void _showProgressNotification({
    required String fileName,
    required int progress,
    required int maxProgress,
    required int fileIndex,
    required int totalFiles,
  }) {
    if (!showProgressEnabled) return;

    final pct = maxProgress > 0 ? (progress / maxProgress * 100).toStringAsFixed(1) : '0.0';
    final shortName = _truncateName(fileName);
    final collapsedBody = '$fileIndex of $totalFiles files • $shortName ($pct%)';
    
    final queue = appProviderContainer.read(transferQueueProvider);
    final waiting = queue.where((i) => i.status == TransferItemStatus.waiting).toList();
    String expandedBody = '$fileName\n$pct% complete  •  ${_formatBytes(progress)} of ${_formatBytes(maxProgress)}';
    
    if (waiting.isNotEmpty) {
      final names = waiting.take(3).map((i) => '• ${i.fileName}').join('\n');
      expandedBody += '\n\nUpcoming:\n$names';
      if (waiting.length > 3) expandedBody += '\n...and ${waiting.length - 3} more';
    }

    try {
      _notificationsPlugin.show(
        id: transferNotifId,
        title: 'FastShare — Transferring ($fileIndex of $totalFiles)',
        body: collapsedBody,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'fastshare_transfer_channel',
            'File Transfers',
            channelDescription: 'Maintains background file transfers',
            importance: Importance.low,
            priority: Priority.low,
            showProgress: true,
            maxProgress: maxProgress > 0 ? maxProgress : 100,
            progress: progress.clamp(0, maxProgress > 0 ? maxProgress : 100),
            indeterminate: false,
            ongoing: true,
            onlyAlertOnce: true,
            styleInformation: BigTextStyleInformation(
              expandedBody,
              contentTitle: 'FastShare — Transferring ($fileIndex of $totalFiles)',
              summaryText: collapsedBody,
            ),
          ),
        ),
      );
    } catch (_) {}
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Future<void> stopBackgroundTransfer() async {
    if (!Platform.isAndroid) return;
    try {
      _batchTimer?.cancel();
      _batchTimer = null;
      _pendingBatch = null;
      await FlutterForegroundTask.stopService();
      await _notificationsPlugin.cancel(id: transferNotifId);
    } catch (_) {}
  }

  Future<void> showCompletionNotification([String? customMessage]) async {
    if (!Platform.isAndroid) return;
    try {
      await FlutterForegroundTask.stopService();
      
      final queue = appProviderContainer.read(transferQueueProvider);
      final completed = queue.where((i) => i.status == TransferItemStatus.completed).toList();
      final total = queue.length;
      
      final isReceiving = queue.any((i) => i.direction == TransferDirection.receiving);
      final actionStr = isReceiving ? 'received' : 'sent';
      
      final title = '✅ All $total files $actionStr';
      final summary = customMessage ?? '$total files $actionStr successfully';
      
      final fileList = completed.take(8).map((i) => '✓ ${i.fileName}').join('\n');
      String expandedBody = fileList;
      if (completed.length > 8) expandedBody += '\n...and ${completed.length - 8} more';

      await _notificationsPlugin.show(
        id: transferNotifId,
        title: title,
        body: summary,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'fastshare_transfer_channel',
            'File Transfers',
            importance: Importance.high,
            priority: Priority.high,
            ongoing: false,
            showProgress: true,
            maxProgress: 100,
            progress: 100,
            indeterminate: false,
            styleInformation: BigTextStyleInformation(
              expandedBody,
              contentTitle: title,
              summaryText: summary,
            ),
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> showDisconnectionNotification(String deviceName) async {
    if (!Platform.isAndroid) return;
    try {
      await _notificationsPlugin.cancel(id: connectionNotifId);
      await _notificationsPlugin.cancel(id: transferNotifId);
      await FlutterForegroundTask.stopService();

      await _notificationsPlugin.show(
        id: 999,
        title: '❌ Disconnected',
        body: 'Connection with $deviceName was lost.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'fastshare_disconnection_channel',
            'Disconnection Alerts',
            importance: Importance.high,
            priority: Priority.high,
            ongoing: false,
          ),
        ),
      );
    } catch (_) {}
  }
}

class _TransferProgressBatch {
  final String fileName;
  final int progress;
  final int maxProgress;
  final int fileIndex;
  final int totalFiles;
  final DateTime timestamp;

  _TransferProgressBatch({
    required this.fileName,
    required this.progress,
    required this.maxProgress,
    required this.fileIndex,
    required this.totalFiles,
    required this.timestamp,
  });
}