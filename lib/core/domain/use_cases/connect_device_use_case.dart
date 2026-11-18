import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/core/errors/failures.dart';
import 'package:fastshare/core/providers.dart';

/// Use Case: Coordinates connecting to a discovered peer device,
/// updating settings with last-paired device, and synchronizing state.
class ConnectDeviceUseCase {
  final Ref _ref;

  const ConnectDeviceUseCase(this._ref);

  Future<Result<DeviceModel>> call(DeviceModel device, [List<String>? candidateIps]) async {
    try {
      final connection = _ref.read(appConnectionProvider);
      final success = await connection.connectToDevice(device, candidateIps);

      if (success) {
        final activeDevice = connection.connectedDevice ?? device;
        _ref.read(settingsProvider.notifier).setLastDevice(
          activeDevice.deviceName,
          activeDevice.deviceType,
        );
        return Success(activeDevice);
      } else {
        final errorMsg = connection.lastConnectionError ?? 'Could not establish connection to ${device.deviceName}';
        return Error(NetworkFailure(errorMsg));
      }
    } catch (e) {
      return Error(NetworkFailure('Unexpected connection error: $e', cause: e));
    }
  }
}

final connectDeviceUseCaseProvider = Provider<ConnectDeviceUseCase>((ref) {
  return ConnectDeviceUseCase(ref);
});
