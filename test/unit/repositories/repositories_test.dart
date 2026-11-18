import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fastshare/core/repositories/settings_repository.dart';
import 'package:fastshare/core/repositories/transfer_history_repository.dart';
import 'package:fastshare/core/transfer/transfer_history.dart';

void main() {
  group('SettingsRepositoryImpl', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'custom_device_name': 'My Phone',
        'download_path': '/storage/downloads',
      });
    });

    test('loads saved settings correctly', () async {
      final repo = SettingsRepositoryImpl();
      final settings = await repo.loadSettings();

      expect(settings.deviceName, equals('My Phone'));
      expect(settings.downloadPath, equals('/storage/downloads'));
    });

    test('persists updated device name and download path', () async {
      final repo = SettingsRepositoryImpl();
      await repo.saveDeviceName('Office Laptop');
      await repo.saveDownloadPath('/home/user/downloads');

      final updated = await repo.loadSettings();
      expect(updated.deviceName, equals('Office Laptop'));
      expect(updated.downloadPath, equals('/home/user/downloads'));
    });
  });

  group('TransferHistoryRepositoryImpl File Persistence', () {
    late Directory tempDir;
    late File historyFile;
    late TransferHistoryRepositoryImpl repo;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('fastshare_test_');
      historyFile = File('${tempDir.path}/test_history.json');
      repo = TransferHistoryRepositoryImpl(historyFile);
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('loads empty list when history file does not exist', () async {
      final records = await repo.loadHistory();
      expect(records, isEmpty);
    });

    test('saves and reloads transfer records with timestamp ordering', () async {
      final record1 = TransferRecord(
        fileName: 'photo.jpg',
        fileSize: 1024,
        direction: 'sent',
        deviceName: 'Pixel 8',
        timestamp: DateTime(2025, 1, 1, 10, 0),
      );
      final record2 = TransferRecord(
        fileName: 'video.mp4',
        fileSize: 2048,
        direction: 'received',
        deviceName: 'MacBook',
        timestamp: DateTime(2025, 1, 1, 11, 0),
      );

      await repo.saveHistory([record1, record2]);

      final loaded = await repo.loadHistory();
      expect(loaded.length, equals(2));
      // Ordered descending by timestamp (newest first)
      expect(loaded.first.fileName, equals('video.mp4'));
      expect(loaded.last.fileName, equals('photo.jpg'));
    });

    test('clearHistory deletes the persistent file', () async {
      final record = TransferRecord(
        fileName: 'data.bin',
        fileSize: 500,
        direction: 'sent',
        deviceName: 'PC',
        timestamp: DateTime.now(),
      );
      await repo.saveHistory([record]);
      expect(historyFile.existsSync(), isTrue);

      await repo.clearHistory();
      expect(historyFile.existsSync(), isFalse);
    });
  });
}

