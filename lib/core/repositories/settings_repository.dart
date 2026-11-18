import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Domain state model for persistent app settings
class SettingsData {
  final String deviceName;
  final String? lastDeviceName;
  final String? lastDeviceType;
  final String downloadPath;
  final String transferSpeed;

  const SettingsData({
    required this.deviceName,
    this.lastDeviceName,
    this.lastDeviceType,
    required this.downloadPath,
    this.transferSpeed = 'high',
  });

  SettingsData copyWith({
    String? deviceName,
    String? lastDeviceName,
    String? lastDeviceType,
    String? downloadPath,
    String? transferSpeed,
  }) {
    return SettingsData(
      deviceName: deviceName ?? this.deviceName,
      lastDeviceName: lastDeviceName ?? this.lastDeviceName,
      lastDeviceType: lastDeviceType ?? this.lastDeviceType,
      downloadPath: downloadPath ?? this.downloadPath,
      transferSpeed: transferSpeed ?? this.transferSpeed,
    );
  }
}

/// Abstract contract for settings persistence
abstract class ISettingsRepository {
  Future<SettingsData> loadSettings();
  Future<void> saveDeviceName(String name);
  Future<void> saveDownloadPath(String path);
  Future<void> saveLastDevice(String name, String type);
  Future<void> saveTransferSpeed(String speed);
}

/// Implementation using SharedPreferences and platform default directories
class SettingsRepositoryImpl implements ISettingsRepository {
  static const _nameKey = 'custom_device_name';
  static const _lastDeviceNameKey = 'last_device_name';
  static const _lastDeviceTypeKey = 'last_device_type';
  static const _downloadPathKey = 'download_path';
  static const _transferSpeedKey = 'transfer_speed';

  final SharedPreferences? _prefsOverride;

  SettingsRepositoryImpl([this._prefsOverride]);

  Future<SharedPreferences> get _prefs async =>
      _prefsOverride ?? await SharedPreferences.getInstance();

  @override
  Future<SettingsData> loadSettings() async {
    final prefs = await _prefs;
    String? name = prefs.getString(_nameKey);
    final lastName = prefs.getString(_lastDeviceNameKey);
    final lastType = prefs.getString(_lastDeviceTypeKey);
    String? path = prefs.getString(_downloadPathKey);
    final speed = prefs.getString(_transferSpeedKey) ?? 'high';

    if (name == null || name.trim().isEmpty) {
      name = await _resolveDefaultDeviceName();
    }

    if (path == null || path.trim().isEmpty) {
      path = await _resolveDefaultDownloadPath();
    }

    return SettingsData(
      deviceName: name,
      lastDeviceName: lastName,
      lastDeviceType: lastType,
      downloadPath: path,
      transferSpeed: speed,
    );
  }

  @override
  Future<void> saveDeviceName(String name) async {
    final prefs = await _prefs;
    await prefs.setString(_nameKey, name);
  }

  @override
  Future<void> saveDownloadPath(String path) async {
    final prefs = await _prefs;
    await prefs.setString(_downloadPathKey, path);
  }

  @override
  Future<void> saveLastDevice(String name, String type) async {
    final prefs = await _prefs;
    await prefs.setString(_lastDeviceNameKey, name);
    await prefs.setString(_lastDeviceTypeKey, type);
  }

  @override
  Future<void> saveTransferSpeed(String speed) async {
    final prefs = await _prefs;
    await prefs.setString(_transferSpeedKey, speed);
  }

  Future<String> _resolveDefaultDeviceName() async {
    try {
      final deviceInfo = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        return androidInfo.model.isNotEmpty ? androidInfo.model : 'Android Device';
      } else if (Platform.isWindows) {
        final windowsInfo = await deviceInfo.windowsInfo;
        return windowsInfo.computerName.isNotEmpty ? windowsInfo.computerName : 'Windows PC';
      } else if (Platform.isMacOS) {
        final macInfo = await deviceInfo.macOsInfo;
        return macInfo.computerName.isNotEmpty ? macInfo.computerName : 'Mac Device';
      } else if (Platform.isLinux) {
        final linuxInfo = await deviceInfo.linuxInfo;
        return linuxInfo.name.isNotEmpty ? linuxInfo.name : 'Linux PC';
      }
    } catch (_) {}
    return 'FastShare Device';
  }

  Future<String> _resolveDefaultDownloadPath() async {
    try {
      Directory? dir;
      if (Platform.isAndroid) {
        dir = Directory('/storage/emulated/0/Download');
        if (!dir.existsSync()) {
          dir = await getExternalStorageDirectory();
        }
      } else {
        dir = await getDownloadsDirectory();
        dir ??= await getApplicationDocumentsDirectory();
      }
      if (dir != null) {
        return p.join(dir.path, 'FastShare');
      }
    } catch (_) {}
    if (Platform.isAndroid) {
      return '/storage/emulated/0/Download/FastShare';
    }
    return p.join(Directory.current.path, 'Downloads', 'FastShare');
  }
}

final settingsRepositoryProvider = Provider<ISettingsRepository>((ref) {
  return SettingsRepositoryImpl();
});

