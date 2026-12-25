import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/repositories/transfer_history_repository.dart';

/// A single completed transfer record
class TransferRecord {
  final String fileName;
  final int fileSize;
  final String direction; // 'sent' or 'received'
  final String deviceName;
  final DateTime timestamp;
  final String? filePath;

  TransferRecord({
    required this.fileName,
    required this.fileSize,
    required this.direction,
    required this.deviceName,
    required this.timestamp,
    this.filePath,
  });

  Map<String, dynamic> toJson() => {
    'fileName': fileName,
    'fileSize': fileSize,
    'direction': direction,
    'deviceName': deviceName,
    'timestamp': timestamp.toIso8601String(),
    'filePath': filePath,
  };

  factory TransferRecord.fromJson(Map<String, dynamic> json) => TransferRecord(
    fileName: json['fileName'] as String? ?? 'Unknown File',
    fileSize: json['fileSize'] as int? ?? 0,
    direction: json['direction'] as String? ?? 'unknown',
    deviceName: json['deviceName'] as String? ?? 'Unknown Device',
    timestamp: json['timestamp'] != null 
        ? DateTime.tryParse(json['timestamp'].toString()) ?? DateTime.now()
        : DateTime.now(),
    filePath: json['filePath'] as String?,
  );

  String get fileSizeFormatted {
    if (fileSize < 1024) return '$fileSize B';
    if (fileSize < 1024 * 1024) {
      return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    }
    if (fileSize < 1024 * 1024 * 1024) {
      return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(fileSize / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String get timeFormatted {
    final now = DateTime.now();
    final diff = now.difference(timestamp);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${timestamp.day}/${timestamp.month}/${timestamp.year}';
  }
}

/// Persistent transfer history — saved via ITransferHistoryRepository
class TransferHistoryNotifier extends Notifier<List<TransferRecord>> {
  ITransferHistoryRepository get _repo => ref.read(transferHistoryRepositoryProvider);

  @override
  List<TransferRecord> build() {
    return [];
  }
  
  bool _loaded = false;

  List<TransferRecord> get sentRecords =>
      state.where((r) => r.direction == 'sent').toList();
  List<TransferRecord> get receivedRecords =>
      state.where((r) => r.direction == 'received').toList();

  Future<void> load() async {
    if (_loaded) return;
    try {
      final loaded = await _repo.loadHistory();
      state = loaded;
      _loaded = true;
      debugPrint('[HISTORY] Loaded ${state.length} records');
    } catch (e) {
      debugPrint('[HISTORY] Load error: $e');
      _loaded = true;
    }
  }

  Timer? _saveTimer;

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 750), () async {
      try {
        await _repo.saveHistory(state);
      } catch (e) {
        debugPrint('[HISTORY] Save error: $e');
      }
    });
  }

  Future<void> addRecord(TransferRecord record) async {
    await load();
    final newState = [record, ...state];
    debugPrint('[HISTORY] Added: ${record.direction} ${record.fileName}');
    state = newState;
    _scheduleSave();
  }

  Future<void> deleteRecord(TransferRecord recordToRemove) async {
    await load();
    final newState = state.where(
      (r) =>
          !(r.fileName == recordToRemove.fileName &&
            r.timestamp == recordToRemove.timestamp),
    ).toList();
    debugPrint('[HISTORY] Deleted: ${recordToRemove.fileName}');
    state = newState;
    await _repo.saveHistory(state);
  }

  Future<void> clear() async {
    await load();
    _saveTimer?.cancel();
    state = [];
    await _repo.clearHistory();
  }
}
