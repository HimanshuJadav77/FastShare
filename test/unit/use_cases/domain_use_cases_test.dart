import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/services/service_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Domain Use Cases', () {
    late ProviderContainer container;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      container = ProviderContainer();
      ServiceRegistry.container = container;
    });

    tearDown(() {
      container.dispose();
    });

    test('SendFilesUseCase rejects empty file list with ValidationFailure', () async {
      final useCase = container.read(sendFilesUseCaseProvider);
      final result = await useCase.call([]);

      expect(result.isError, isTrue);
      expect(result.failureOrNull?.message, contains('Pair With A Device First'));
    });

    test('SendFilesUseCase rejects non-existent file paths when uncoupled', () async {
      final useCase = container.read(sendFilesUseCaseProvider);
      final result = await useCase.call(['non_existent_file_path_123.bin']);

      expect(result.isError, isTrue);
    });

    test('ConnectDeviceUseCase returns NetworkFailure when target device is unreachable', () async {
      final useCase = container.read(connectDeviceUseCaseProvider);
      final unreachableDevice = DeviceModel(
        deviceId: 'test-device-id',
        deviceName: 'Unreachable Peer',
        deviceType: 'android',
        ip: '127.0.0.1',
        port: 59999,
      );

      final result = await useCase.call(unreachableDevice);
      expect(result.isError, isTrue);
      expect(result.failureOrNull?.message, isNotEmpty);
    });

    test('ScanDevicesUseCase starts scan and stops scan cleanly without uncaught exceptions', () async {
      final useCase = container.read(scanDevicesUseCaseProvider);

      final result = await useCase.startScan();
      expect(result.isSuccess, isTrue);

      expect(() => useCase.stopScan(), returnsNormally);
    });

    test('ClearHistoryUseCase calls history repository clear and completes successfully', () async {
      final useCase = container.read(clearHistoryUseCaseProvider);
      final result = await useCase.call();

      expect(result.isSuccess, isTrue);
      final history = container.read(transferHistoryProvider);
      expect(history, isEmpty);
    });

    test('DeleteHistoryRecordUseCase executes delete without error', () async {
      final deleteUseCase = container.read(deleteHistoryRecordUseCaseProvider);
      final record = TransferRecord(
        fileName: 'sample.pdf',
        fileSize: 1024,
        direction: 'sent',
        deviceName: 'Pixel 8',
        timestamp: DateTime.now(),
      );

      final result = await deleteUseCase.call(record);
      expect(result.isSuccess, isTrue);
    });
  });
}
