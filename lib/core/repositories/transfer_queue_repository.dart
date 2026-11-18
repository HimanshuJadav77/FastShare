import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:fastshare/core/transfer/transfer_queue.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';

/// Abstract contract for queue persistence across app sessions
abstract class ITransferQueueRepository {
  Future<List<TransferItem>> loadQueue();
  Future<void> saveQueue(List<TransferItem> items);
  Future<void> clearQueue();
}

/// JSON filesystem-backed implementation
class TransferQueueRepositoryImpl implements ITransferQueueRepository {
  final File? _fileOverride;

  TransferQueueRepositoryImpl([this._fileOverride]);

  Future<File> _getFile() async {
    if (_fileOverride != null) return _fileOverride;

    String basePath;
    if (Platform.isWindows) {
      final userDir = Platform.environment['USERPROFILE'] ?? 'C:\\Users\\Public';
      basePath = '$userDir\\.fastshare';
    } else {
      final dir = await getApplicationDocumentsDirectory();
      basePath = '${dir.path}/.fastshare';
    }
    final directory = Directory(basePath);
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return File('$basePath${Platform.pathSeparator}transfer_queue.json');
  }

  @override
  Future<List<TransferItem>> loadQueue() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return [];

      final content = await file.readAsString();
      if (content.trim().isEmpty) return [];

      final list = jsonDecode(content) as List<dynamic>;
      final loaded = <TransferItem>[];
      for (final e in list) {
        if (e is Map<String, dynamic>) {
          try {
            final item = TransferItem.fromJson(e);
            // Reset active transferring states to waiting on restore
            if (item.status == TransferItemStatus.transferring) {
              loaded.add(item.copyWith(status: TransferItemStatus.waiting));
            } else {
              loaded.add(item);
            }
          } catch (_) {}
        }
      }
      return loaded;
    } catch (e) {
      FastLogger.error('Failed to load queue from disk: $e', category: 'QUEUE');
      return [];
    }
  }

  @override
  Future<void> saveQueue(List<TransferItem> items) async {
    try {
      final file = await _getFile();
      final jsonStr = jsonEncode(items.map((i) => i.toJson()).toList());
      await file.writeAsString(jsonStr);
    } catch (e) {
      FastLogger.error('Failed to save queue to disk: $e', category: 'QUEUE');
    }
  }

  @override
  Future<void> clearQueue() async {
    try {
      final file = await _getFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      FastLogger.error('Failed to clear queue file: $e', category: 'QUEUE');
    }
  }
}

final transferQueueRepositoryProvider = Provider<ITransferQueueRepository>((ref) {
  return TransferQueueRepositoryImpl();
});
