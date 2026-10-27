import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:io';
import 'package:wifi_ftp/core/transfer/file_transfer_service.dart';
import 'package:wifi_ftp/core/networking/app_connection.dart';
import 'package:wifi_ftp/core/transfer/background_service.dart';

final settingsProvider = NotifierProvider<SettingsNotifier, SettingsState>(() {
  return SettingsNotifier();
});

class SettingsState {
  final String deviceName;
  final String? lastDeviceName;
  final String? lastDeviceType;
  final String downloadPath;

  SettingsState({
    required this.deviceName,
    this.lastDeviceName,
    this.lastDeviceType,
    required this.downloadPath,
  });

  SettingsState copyWith({
    String? deviceName,
    String? lastDeviceName,
    String? lastDeviceType,
    String? downloadPath,
  }) {
    return SettingsState(
      deviceName: deviceName ?? this.deviceName,
      lastDeviceName: lastDeviceName ?? this.lastDeviceName,
      lastDeviceType: lastDeviceType ?? this.lastDeviceType,
      downloadPath: downloadPath ?? this.downloadPath,
    );
  }
}

class SettingsNotifier extends Notifier<SettingsState> {
  static const _nameKey = 'custom_device_name';
  static const _lastDeviceNameKey = 'last_device_name';
  static const _lastDeviceTypeKey = 'last_device_type';
  static const _downloadPathKey = 'download_path';

  @override
  SettingsState build() {
    loadSettings();
    return SettingsState(deviceName: 'Device', downloadPath: '/Downloads/Fastshare');
  }

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    String? name = prefs.getString(_nameKey);
    String? lastName = prefs.getString(_lastDeviceNameKey);
    String? lastType = prefs.getString(_lastDeviceTypeKey);
    String? path = prefs.getString(_downloadPathKey);

    if (name == null || name.isEmpty) {
      name = await _getOSDeviceName();
    }

    if (path == null) {
      if (Platform.isAndroid) {
        path = '/storage/emulated/0/Download/Fastshare';
      } else if (Platform.isWindows) {
        final userDir = Platform.environment['USERPROFILE'] ?? 'C:\\Users\\Public';
        path = '$userDir\\Downloads\\Fastshare';
      } else {
        path = 'Downloads/Fastshare';
      }
    }

    state = state.copyWith(
      deviceName: name,
      lastDeviceName: lastName,
      lastDeviceType: lastType,
      downloadPath: path,
    );

    _syncServicesWithSettings(state);
  }

  void _syncServicesWithSettings(SettingsState s) {
    final svc = FileTransferService();
    svc.customDownloadPath = s.downloadPath;

    final conn = AppConnection();
    conn.orchestrator.wifiService.discoveryPort = 45555;
    conn.orchestrator.wifiService.broadcastIntervalSeconds = 1;

    BackgroundService().showProgressEnabled = true;
  }

  Future<void> setDownloadPath(String path) async {
    state = state.copyWith(downloadPath: path);
    FileTransferService().customDownloadPath = path;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_downloadPathKey, path);
  }

  Future<void> setLastDevice(String name, String type) async {
    state = state.copyWith(lastDeviceName: name, lastDeviceType: type);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastDeviceNameKey, name);
    await prefs.setString(_lastDeviceTypeKey, type);
  }

  Future<void> setDeviceName(String name) async {
    state = state.copyWith(deviceName: name);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nameKey, name);
  }

  Future<String> _getOSDeviceName() async {
    try {
      final deviceInfo = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        return androidInfo.model;
      } else if (Platform.isWindows) {
        final windowsInfo = await deviceInfo.windowsInfo;
        return windowsInfo.computerName;
      } else if (Platform.isMacOS) {
        final macInfo = await deviceInfo.macOsInfo;
        return macInfo.computerName;
      } else if (Platform.isLinux) {
        final linuxInfo = await deviceInfo.linuxInfo;
        return linuxInfo.name;
      }
    } catch (_) {}
    return 'FastShare Device';
  }
}