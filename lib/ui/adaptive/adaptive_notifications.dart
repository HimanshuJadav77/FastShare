import 'dart:io';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:fastshare/ui/adaptive/desktop_background.dart';

abstract class AdaptiveNotifications {
  static final DesktopBackgroundManager _desktopManager = DesktopBackgroundManager();
  static final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();
  static bool _isDesktopInitialized = false;

  static Future<void> initialize() async {
    if (Platform.isAndroid) {
      await _initializeAndroid();
    } else if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      await _initializeDesktop();
    }
  }

  static Future<void> _initializeAndroid() async {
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
        // Handle notification actions if needed
      },
    );
  }

  static Future<void> _initializeDesktop() async {
    if (_isDesktopInitialized) return;
    
    await _desktopManager.init();
    await DesktopBackgroundIsolate.start();
    KeepAliveService.start();
    
    _isDesktopInitialized = true;
  }

  static Future<void> showConnectedNotification(String deviceName) async {
    if (Platform.isAndroid) {
      await FlutterForegroundTask.startService(
        serviceId: 777,
        notificationTitle: 'Connected to $deviceName',
        notificationText: 'Tap to view transfer dashboard',
      );

      await _notificationsPlugin.show(
        id: 777,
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
    } else {
      await _desktopManager.showConnectedNotification(deviceName);
    }
  }

  static Future<void> showTransferProgress({
    required String fileName,
    required int bytesDone,
    required int totalBytes,
    required int fileIndex,
    required int totalFiles,
  }) async {
    if (Platform.isAndroid) {
      final pct = totalBytes > 0 ? (bytesDone / totalBytes * 100).toStringAsFixed(1) : '0.0';
      final shortName = fileName.length <= 10 ? fileName : '${fileName.substring(0, 10)}…';
      final title = 'FastShare — Transferring ($fileIndex of $totalFiles)';

      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: '$shortName — $pct%',
      );

      final collapsedBody = '$fileIndex of $totalFiles files • $shortName ($pct%)';
      final expandedBody = '$fileName\n$pct% complete  •  ${_formatBytes(bytesDone)} of ${_formatBytes(totalBytes)}';

      await _notificationsPlugin.show(
        id: 888,
        title: title,
        body: collapsedBody,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'fastshare_transfer_channel',
            'File Transfers',
            channelDescription: 'Maintains background file transfers',
            importance: Importance.low,
            priority: Priority.low,
            showProgress: true,
            maxProgress: totalBytes > 0 ? totalBytes : 100,
            progress: bytesDone.clamp(0, totalBytes > 0 ? totalBytes : 100),
            indeterminate: false,
            ongoing: true,
            onlyAlertOnce: true,
            styleInformation: BigTextStyleInformation(
              expandedBody,
              contentTitle: title,
              summaryText: collapsedBody,
            ),
          ),
        ),
      );
    } else {
      await _desktopManager.showTransferProgress(
        fileName: fileName,
        bytesDone: bytesDone,
        totalBytes: totalBytes,
        fileIndex: fileIndex,
        totalFiles: totalFiles,
      );
    }
  }

  static Future<void> showCompletionNotification({
    required int totalFiles,
    required bool isReceiving,
  }) async {
    if (Platform.isAndroid) {
      await FlutterForegroundTask.stopService();
      
      final actionStr = isReceiving ? 'received' : 'sent';
      final title = '✅ All $totalFiles files $actionStr';
      final summary = '$totalFiles files $actionStr successfully';

      await _notificationsPlugin.show(
        id: 888,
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
              'Transfer completed',
              contentTitle: title,
              summaryText: summary,
            ),
          ),
        ),
      );
    } else {
      await _desktopManager.showCompletionNotification(
        totalFiles: totalFiles,
        isReceiving: isReceiving,
      );
    }
  }

  static Future<void> showDisconnectionNotification(String deviceName) async {
    if (Platform.isAndroid) {
      await _notificationsPlugin.cancel(id: 777);
      await _notificationsPlugin.cancel(id: 888);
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
    } else {
      await _desktopManager.showDisconnectionNotification(deviceName);
    }
  }

  static Future<void> cleanup() async {
    if (Platform.isAndroid) {
      await _notificationsPlugin.cancel(id: 777);
      await _notificationsPlugin.cancel(id: 888);
      await FlutterForegroundTask.stopService();
    } else {
      await _desktopManager.clearNotifications();
      await DesktopBackgroundIsolate.stop();
      KeepAliveService.stop();
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
