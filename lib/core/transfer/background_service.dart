import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:fastshare/core/networking/app_connection.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/transfer/transfer_queue.dart';
import 'package:fastshare/core/services/service_registry.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';

class BackgroundService {
  static final BackgroundService _instance = BackgroundService._internal();
  factory BackgroundService() => _instance;
  BackgroundService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;
  bool showProgressEnabled = true;

  static const int connectionNotifId = 777;
  static const int transferNotifId = 888;

  // Notification throttle: 500ms max update frequency to prevent notification manager throttling
  Timer? _batchTimer;
  final Duration _batchInterval = const Duration(milliseconds: 500);
  _TransferProgressBatch? _pendingBatch;

  Future<void> init() async {
    if (_isInitialized || !Platform.isAndroid) return;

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
          ServiceRegistry.read(navigationIndexProvider.notifier).setIndex(0);
        } else {
          ServiceRegistry.read(navigationIndexProvider.notifier).setIndex(1);
          if (ctx != null) {
            try {
              Navigator.popUntil(ctx, (route) => route.isFirst);
            } catch (_) {}
          }
        }
      },
    );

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
        notificationText: 'FastShare session active • Tap to view dashboard',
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
              AndroidNotificationAction('open_dashboard', 'View Transfer', showsUserInterface: true),
              AndroidNotificationAction('disconnect', 'Disconnect', showsUserInterface: true),
            ],
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> startBackgroundTransfer(
    String fileName, {
    int fileIndex = 1,
    int totalFiles = 1,
    int initialProgress = 0,
    int initialMax = 100,
  }) async {
    if (!Platform.isAndroid) return;
    final shortName = _truncateName(fileName);
    final title = 'FastShare — ($fileIndex of $totalFiles)';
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
        speedBps: 0,
      );
    } catch (_) {}
  }

  Future<void> updateProgress({
    required String fileName,
    required int bytesDone,
    required int totalBytes,
    required int fileIndex,
    required int totalFiles,
    double speedBps = 0,
  }) async {
    if (!Platform.isAndroid) return;
    _scheduleProgressNotification(
      fileName: fileName,
      progress: bytesDone,
      maxProgress: totalBytes,
      fileIndex: fileIndex,
      totalFiles: totalFiles,
      speedBps: speedBps,
    );
  }

  void _scheduleProgressNotification({
    required String fileName,
    required int progress,
    required int maxProgress,
    required int fileIndex,
    required int totalFiles,
    required double speedBps,
  }) {
    if (!showProgressEnabled) return;

    _pendingBatch = _TransferProgressBatch(
      fileName: fileName,
      progress: progress,
      maxProgress: maxProgress,
      fileIndex: fileIndex,
      totalFiles: totalFiles,
      speedBps: speedBps,
      timestamp: DateTime.now(),
    );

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
      speedBps: batch.speedBps,
    );
  }

  String _truncateName(String name) {
    if (name.length <= 16) return name;
    return '${name.substring(0, 14)}…';
  }

  void _showProgressNotification({
    required String fileName,
    required int progress,
    required int maxProgress,
    required int fileIndex,
    required int totalFiles,
    required double speedBps,
  }) {
    if (!showProgressEnabled) return;

    final pct = maxProgress > 0 ? (progress / maxProgress * 100).toStringAsFixed(1) : '0.0';
    final shortName = _truncateName(fileName);

    // CRITICAL FIX: Normalize progress to 0 .. 1000 to prevent 32-bit integer overflow on >2.14GB files
    const int normalizedMax = 1000;
    final int normalizedProgress = maxProgress > 0
        ? ((progress / maxProgress) * normalizedMax).clamp(0, normalizedMax).toInt()
        : 0;

    final speedStr = speedBps > 0 ? ' • ${_formatSpeed(speedBps)}' : '';
    final title = 'FastShare • $pct%$speedStr';
    final body = 'File $fileIndex of $totalFiles • $shortName • ${_formatBytes(progress)} / ${_formatBytes(maxProgress)}';

    try {
      _notificationsPlugin.show(
        id: transferNotifId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'fastshare_transfer_channel',
            'File Transfers',
            channelDescription: 'Maintains background file transfers',
            importance: Importance.low,
            priority: Priority.low,
            showProgress: true,
            maxProgress: normalizedMax,
            progress: normalizedProgress,
            indeterminate: false,
            ongoing: true,
            onlyAlertOnce: true,
          ),
        ),
      );
    } catch (_) {}
  }

  String _formatSpeed(double bps) {
    final mbs = bps / (1024 * 1024);
    if (mbs >= 1.0) {
      return '${mbs.toStringAsFixed(1)} MB/s';
    }
    final kbs = bps / 1024;
    return '${kbs.toStringAsFixed(0)} KB/s';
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

      final queue = ServiceRegistry.read(transferQueueProvider);
      final total = queue.length;
      final isReceiving = queue.any((i) => i.direction == TransferDirection.receiving);
      final actionStr = isReceiving ? 'received' : 'sent';

      const title = 'FastShare • Complete';
      final summary = customMessage ?? '$total files $actionStr successfully';

      await _notificationsPlugin.show(
        id: transferNotifId,
        title: title,
        body: summary,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'fastshare_transfer_channel',
            'File Transfers',
            channelDescription: 'Maintains background file transfers',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            ongoing: false,
            autoCancel: true,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> showDisconnectionNotification(String deviceName) async {
    if (!Platform.isAndroid) return;
    try {
      await _notificationsPlugin.cancel(id: connectionNotifId);
      await FlutterForegroundTask.stopService();

      await _notificationsPlugin.show(
        id: 999,
        title: 'FastShare • Disconnected',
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
  final double speedBps;
  final DateTime timestamp;

  _TransferProgressBatch({
    required this.fileName,
    required this.progress,
    required this.maxProgress,
    required this.fileIndex,
    required this.totalFiles,
    required this.speedBps,
    required this.timestamp,
  });
}
