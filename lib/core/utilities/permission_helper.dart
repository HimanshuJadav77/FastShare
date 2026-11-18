import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Centralized helper for managing Android permissions and storage destinations
class PermissionHelper {
  PermissionHelper._();

  /// Requests all necessary permissions for file transfer and device discovery on Android.
  static Future<void> requestAppPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      // 1. Manage External Storage (Android 11+ / API 30+)
      final manageStatus = await Permission.manageExternalStorage.status;
      if (!manageStatus.isGranted) {
        await Permission.manageExternalStorage.request();
      }

      // 2. Storage permissions for Android 10 and below
      final storageStatus = await Permission.storage.status;
      if (!storageStatus.isGranted) {
        await Permission.storage.request();
      }

      // 3. Notification permission (Android 13+ / API 33+)
      final notifStatus = await Permission.notification.status;
      if (!notifStatus.isGranted) {
        await Permission.notification.request();
      }

      // 4. Nearby WiFi devices (Android 13+ / API 33+)
      final nearbyStatus = await Permission.nearbyWifiDevices.status;
      if (!nearbyStatus.isGranted) {
        await Permission.nearbyWifiDevices.request();
      }

      // 5. Ensure public Download/FastShare directory exists
      final dir = Directory('/storage/emulated/0/Download/FastShare');
      if (!dir.existsSync()) {
        try {
          dir.createSync(recursive: true);
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[PERMISSIONS] Request app permissions error: $e');
    }
  }

  /// Checks if required storage permission is granted
  static Future<bool> hasStoragePermission() async {
    if (!Platform.isAndroid) return true;
    try {
      if (await Permission.manageExternalStorage.isGranted) return true;
      if (await Permission.storage.isGranted) return true;
    } catch (_) {}
    return false;
  }
}
