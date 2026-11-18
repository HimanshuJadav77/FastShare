import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/repositories/settings_repository.dart';
import 'package:fastshare/core/transfer/file_transfer_service.dart';
import 'package:fastshare/core/networking/app_connection.dart';
import 'package:fastshare/core/transfer/background_service.dart';

final settingsProvider = NotifierProvider<SettingsNotifier, SettingsState>(() {
  return SettingsNotifier();
});

class SettingsState {
  final String deviceName;
  final String? lastDeviceName;
  final String? lastDeviceType;
  final String downloadPath;
  final String transferSpeed;

  SettingsState({
    required this.deviceName,
    this.lastDeviceName,
    this.lastDeviceType,
    required this.downloadPath,
    this.transferSpeed = 'high',
  });

  SettingsState copyWith({
    String? deviceName,
    String? lastDeviceName,
    String? lastDeviceType,
    String? downloadPath,
    String? transferSpeed,
  }) {
    return SettingsState(
      deviceName: deviceName ?? this.deviceName,
      lastDeviceName: lastDeviceName ?? this.lastDeviceName,
      lastDeviceType: lastDeviceType ?? this.lastDeviceType,
      downloadPath: downloadPath ?? this.downloadPath,
      transferSpeed: transferSpeed ?? this.transferSpeed,
    );
  }
}

class SettingsNotifier extends Notifier<SettingsState> {
  ISettingsRepository get _repo => ref.read(settingsRepositoryProvider);

  @override
  SettingsState build() {
    loadSettings();
    final defaultPath = Platform.isAndroid
        ? '/storage/emulated/0/Download/FastShare'
        : p.join(Directory.current.path, 'Downloads', 'FastShare');
    return SettingsState(
      deviceName: 'Device',
      downloadPath: defaultPath,
      transferSpeed: 'high',
    );
  }

  Future<void> loadSettings() async {
    final data = await _repo.loadSettings();

    state = state.copyWith(
      deviceName: data.deviceName,
      lastDeviceName: data.lastDeviceName,
      lastDeviceType: data.lastDeviceType,
      downloadPath: data.downloadPath,
      transferSpeed: data.transferSpeed,
    );

    _syncServicesWithSettings(state);
  }

  void _syncServicesWithSettings(SettingsState s) {
    final svc = FileTransferService();
    svc.customDownloadPath = s.downloadPath;
    svc.transferSpeedMode = s.transferSpeed;

    final conn = AppConnection();
    conn.orchestrator.wifiService.discoveryPort = 45555;
    conn.orchestrator.wifiService.broadcastIntervalSeconds = 1;

    BackgroundService().showProgressEnabled = true;
  }

  Future<void> setDownloadPath(String path) async {
    state = state.copyWith(downloadPath: path);
    FileTransferService().customDownloadPath = path;
    await _repo.saveDownloadPath(path);
  }

  Future<void> setTransferSpeed(String speed) async {
    state = state.copyWith(transferSpeed: speed);
    FileTransferService().transferSpeedMode = speed;
    await _repo.saveTransferSpeed(speed);
  }

  Future<void> setLastDevice(String name, String type) async {
    state = state.copyWith(lastDeviceName: name, lastDeviceType: type);
    await _repo.saveLastDevice(name, type);
  }

  Future<void> setDeviceName(String name) async {
    state = state.copyWith(deviceName: name);
    await _repo.saveDeviceName(name);
  }
}
