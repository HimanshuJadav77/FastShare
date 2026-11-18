import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/core/errors/failures.dart';
import 'package:fastshare/core/providers.dart';

/// Use Case: Coordinates local peer discovery (UDP broadcast + mDNS).
class ScanDevicesUseCase {
  final Ref _ref;

  const ScanDevicesUseCase(this._ref);

  /// Starts discovery advertising and listening.
  Future<Result<void>> startScan() async {
    try {
      final settings = _ref.read(settingsProvider);
      final connection = _ref.read(appConnectionProvider);

      String deviceType = 'pc';
      if (Platform.isAndroid) {
        deviceType = 'android';
      } else if (Platform.isWindows) {
        deviceType = 'windows';
      } else if (Platform.isMacOS) {
        deviceType = 'macos';
      } else if (Platform.isLinux) {
        deviceType = 'linux';
      }

      final localDevice = DeviceModel(
        deviceId: const Uuid().v4(),
        deviceName: settings.deviceName,
        deviceType: deviceType,
        ip: '',
        port: 45556,
      );

      await connection.startDiscovery(localDevice);
      return const Success(null);
    } catch (e) {
      return Error(NetworkFailure('Failed to start peer discovery: $e', cause: e));
    }
  }

  /// Stops discovery advertising and listening.
  void stopScan() {
    try {
      final connection = _ref.read(appConnectionProvider);
      connection.stopDiscovery();
    } catch (_) {}
  }
}

final scanDevicesUseCaseProvider = Provider<ScanDevicesUseCase>((ref) {
  return ScanDevicesUseCase(ref);
});

