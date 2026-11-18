import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:fastshare/core/transfer/transfer_history.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';

/// Abstract contract for completed transfer records audit persistence
abstract class ITransferHistoryRepository {
  Future<List<TransferRecord>> loadHistory();
  Future<void> saveHistory(List<TransferRecord> records);
  Future<void> clearHistory();
}

/// JSON file-based repository implementation
class TransferHistoryRepositoryImpl implements ITransferHistoryRepository {
  final File? _fileOverride;

  TransferHistoryRepositoryImpl([this._fileOverride]);

  Future<File> _getFile() async {
    if (_fileOverride != null) return _fileOverride;
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/transfer_history.json');
  }

  @override
  Future<List<TransferRecord>> loadHistory() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return [];

      final content = await file.readAsString();
      if (content.trim().isEmpty) return [];

      final list = jsonDecode(content) as List<dynamic>;
      final records = <TransferRecord>[];
      for (final e in list) {
        if (e is Map<String, dynamic>) {
          try {
            records.add(TransferRecord.fromJson(e));
          } catch (_) {}
        }
      }
      records.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return records;
    } catch (e) {
      FastLogger.warning('Failed to load transfer history: $e', category: 'HISTORY');
      return [];
    }
  }

  @override
  Future<void> saveHistory(List<TransferRecord> records) async {
    try {
      final file = await _getFile();
      final jsonList = records.map((r) => r.toJson()).toList();
      await file.writeAsString(jsonEncode(jsonList));
    } catch (e) {
      FastLogger.error('Failed to save transfer history: $e', category: 'HISTORY');
    }
  }

  @override
  Future<void> clearHistory() async {
    try {
      final file = await _getFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      FastLogger.error('Failed to clear transfer history: $e', category: 'HISTORY');
    }
  }
}

final transferHistoryRepositoryProvider = Provider<ITransferHistoryRepository>((ref) {
  return TransferHistoryRepositoryImpl();
});
