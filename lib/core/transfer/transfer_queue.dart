import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wifi_ftp/core/utilities/fast_logger.dart';

/// Fully immutable. copyWith is the only way to change fields.
class TransferItem {
  final String id;
  final String fileName;
  final int fileSize;
  final TransferDirection direction;
  final double progress;        // 0.0 – 1.0
  final double speedBytesPerSec;
  final int bytesTransferred;   // Absolute bytes done — survives disconnect for resume
  final TransferItemStatus status;
  final File? localFile;
  final bool isPaused;
  final bool isCancelled;
  final bool isTempFile;
  final int batchIndex;         // 1-indexed (e.g. 1)
  final int batchTotal;         // Total in session (e.g. 5)

  const TransferItem({
    required this.id,
    required this.fileName,
    required this.fileSize,
    required this.direction,
    this.progress = 0.0,
    this.speedBytesPerSec = 0.0,
    this.bytesTransferred = 0,
    this.status = TransferItemStatus.waiting,
    this.localFile,
    this.isPaused = false,
    this.isCancelled = false,
    this.isTempFile = false,
    this.batchIndex = 1,
    this.batchTotal = 1,
  });

  TransferItem copyWith({
    String? id,
    String? fileName,
    int? fileSize,
    TransferDirection? direction,
    double? progress,
    double? speedBytesPerSec,
    int? bytesTransferred,
    TransferItemStatus? status,
    File? localFile,
    bool? isPaused,
    bool? isCancelled,
    bool? isTempFile,
    int? batchIndex,
    int? batchTotal,
  }) {
    return TransferItem(
      id: id ?? this.id,
      fileName: fileName ?? this.fileName,
      fileSize: fileSize ?? this.fileSize,
      direction: direction ?? this.direction,
      progress: progress ?? this.progress,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      status: status ?? this.status,
      localFile: localFile ?? this.localFile,
      isPaused: isPaused ?? this.isPaused,
      isCancelled: isCancelled ?? this.isCancelled,
      isTempFile: isTempFile ?? this.isTempFile,
      batchIndex: batchIndex ?? this.batchIndex,
      batchTotal: batchTotal ?? this.batchTotal,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'fileName': fileName,
    'fileSize': fileSize,
    'direction': direction.name,
    'progress': progress,
    'bytesTransferred': bytesTransferred,
    'status': status.name,
    'localFilePath': localFile?.path,
    'isPaused': isPaused,
    'isCancelled': isCancelled,
    'batchIndex': batchIndex,
    'batchTotal': batchTotal,
  };

  factory TransferItem.fromJson(Map<String, dynamic> json) {
    final path = json['localFilePath'] as String?;
    return TransferItem(
      id: json['id'] as String? ?? '',
      fileName: json['fileName'] as String? ?? 'Unknown',
      fileSize: json['fileSize'] as int? ?? 0,
      direction: (json['direction'] as String?) == 'sending'
          ? TransferDirection.sending
          : TransferDirection.receiving,
      progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
      bytesTransferred: json['bytesTransferred'] as int? ?? 0,
      status: TransferItemStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => TransferItemStatus.failed,
      ),
      localFile: path != null && path.isNotEmpty ? File(path) : null,
      isPaused: json['isPaused'] as bool? ?? false,
      isCancelled: json['isCancelled'] as bool? ?? false,
      batchIndex: json['batchIndex'] as int? ?? 1,
      batchTotal: json['batchTotal'] as int? ?? 1,
    );
  }

  bool get canResume => bytesTransferred > 0 && bytesTransferred < fileSize;

  String get fileSizeFormatted {
    if (fileSize < 1024) return '$fileSize B';
    if (fileSize < 1024 * 1024) return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    if (fileSize < 1024 * 1024 * 1024) return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(fileSize / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String get bytesTransferredFormatted {
    if (bytesTransferred < 1024) return '$bytesTransferred B';
    if (bytesTransferred < 1024 * 1024) return '${(bytesTransferred / 1024).toStringAsFixed(1)} KB';
    if (bytesTransferred < 1024 * 1024 * 1024) return '${(bytesTransferred / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytesTransferred / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String get speedFormatted {
    if (speedBytesPerSec < 1024) return '${speedBytesPerSec.toStringAsFixed(0)} B/s';
    if (speedBytesPerSec < 1024 * 1024) return '${(speedBytesPerSec / 1024).toStringAsFixed(1)} KB/s';
    return '${(speedBytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }
}

enum TransferDirection { sending, receiving }
enum TransferItemStatus { waiting, transferring, paused, completed, failed }

class TransferQueueNotifier extends Notifier<List<TransferItem>> {
  @override
  List<TransferItem> build() {
    _loadQueue();
    return [];
  }

  bool _loaded = false;

  List<TransferItem> get allSortedItems => [
    ...state.where((i) => i.status == TransferItemStatus.transferring),
    ...state.where((i) => i.status == TransferItemStatus.waiting || i.status == TransferItemStatus.paused),
    ...state.where((i) => i.status == TransferItemStatus.failed),
    ...state.where((i) => i.status == TransferItemStatus.completed),
  ];

  bool get hasActiveTransfers => state.any((i) => i.status == TransferItemStatus.transferring);

  int get sendingCount => state.where((i) =>
    i.direction == TransferDirection.sending &&
    (i.status == TransferItemStatus.transferring || i.status == TransferItemStatus.waiting)
  ).length;

  int get receivingCount => state.where((i) =>
    i.direction == TransferDirection.receiving &&
    (i.status == TransferItemStatus.transferring || i.status == TransferItemStatus.waiting)
  ).length;

  int get activeSendingCount => state.where((i) =>
    i.direction == TransferDirection.sending &&
    i.status == TransferItemStatus.transferring
  ).length;

  int get activeReceivingCount => state.where((i) =>
    i.direction == TransferDirection.receiving &&
    i.status == TransferItemStatus.transferring
  ).length;

  double get totalSpeed => state
    .where((i) => i.status == TransferItemStatus.transferring)
    .fold(0.0, (sum, i) => sum + i.speedBytesPerSec);

  void addItem(TransferItem item) {
    if (state.any((i) => i.id == item.id || (i.fileName == item.fileName && i.fileSize == item.fileSize && (i.status == TransferItemStatus.waiting || i.status == TransferItemStatus.transferring)))) {
      FastLogger.info('Prevented duplicate active queue item: ${item.fileName}', category: 'QUEUE');
      return;
    }
    state = [...state, item];
    _saveQueue();
  }

  void addItems(List<TransferItem> items) {
    final activeExisting = state
        .where((i) => i.status == TransferItemStatus.waiting || i.status == TransferItemStatus.transferring)
        .map((i) => '${i.fileName}_${i.fileSize}')
        .toSet();
    final newItems = items.where((i) => !activeExisting.contains('${i.fileName}_${i.fileSize}')).toList();
    if (newItems.isEmpty) return;
    state = [...state, ...newItems];
    _saveQueue();
  }

  void updateProgress(String id, double progress, double speed, int bytesTransferred) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(
            progress: progress,
            speedBytesPerSec: speed,
            bytesTransferred: bytesTransferred,
            status: item.status == TransferItemStatus.waiting
                ? TransferItemStatus.transferring
                : item.status,
          )
        else
          item,
    ];
  }

  void updateItemStatus(String id, TransferItemStatus status, {File? localFile}) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(status: status, localFile: localFile ?? item.localFile)
        else
          item,
    ];
    _saveQueue();
  }

  void completeItem(String id) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(progress: 1.0, bytesTransferred: item.fileSize, status: TransferItemStatus.completed)
        else
          item,
    ];
    _saveQueue();
  }

  void failItem(String id) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(status: TransferItemStatus.failed)
        else
          item,
    ];
    _saveQueue();
  }

  void pauseItem(String id) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(isPaused: true, status: TransferItemStatus.paused)
        else
          item,
    ];
    _saveQueue();
  }

  void resumeItem(String id) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(isPaused: false, status: TransferItemStatus.waiting)
        else
          item,
    ];
    _saveQueue();
  }

  void cancelItem(String id) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(isCancelled: true, status: TransferItemStatus.failed)
        else
          item,
    ];
    _saveQueue();
  }

  void queueForResume(String id) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(
            isCancelled: false,
            isPaused: false,
            status: TransferItemStatus.waiting,
          )
        else
          item,
    ];
    _saveQueue();
  }

  void retryItem(String id) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(
            isCancelled: false,
            isPaused: false,
            progress: 0.0,
            speedBytesPerSec: 0.0,
            bytesTransferred: 0,
            status: TransferItemStatus.waiting,
          )
        else
          item,
    ];
    _saveQueue();
  }

  void clear() {
    state = [];
    _saveQueue();
  }

  void removeItem(String id) {
    state = state.where((i) => i.id != id).toList();
    _saveQueue();
  }

  Future<void> _loadQueue() async {
    if (_loaded) return;
    try {
      final file = await _getQueueFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final list = jsonDecode(content) as List;
        final List<TransferItem> loaded = [];
        for (final e in list) {
          if (e is Map<String, dynamic>) {
            try {
              final item = TransferItem.fromJson(e);
              // Convert active transfers from dead process to waiting/failed for resume
              if (item.status == TransferItemStatus.transferring) {
                loaded.add(item.copyWith(status: TransferItemStatus.waiting));
              } else {
                loaded.add(item);
              }
            } catch (_) {}
          }
        }
        state = loaded;
        FastLogger.info('Loaded ${state.length} persistent queue items', category: 'QUEUE');
      }
      _loaded = true;
    } catch (e) {
      FastLogger.error('Failed to load queue: $e', category: 'QUEUE');
      _loaded = true;
    }
  }

  void clearCompleted() {
    state = state.where((i) => i.status != TransferItemStatus.completed).toList();
    _saveQueue();
  }

  Future<void> _saveQueue() async {
    try {
      final file = await _getQueueFile();
      final jsonStr = jsonEncode(state.map((i) => i.toJson()).toList());
      await file.writeAsString(jsonStr);
    } catch (e) {
      FastLogger.error('Failed to save queue: $e', category: 'QUEUE');
    }
  }

  Future<File> _getQueueFile() async {
    String basePath;
    if (Platform.isWindows) {
      final userDir = Platform.environment['USERPROFILE'] ?? 'C:\\Users\\Public';
      basePath = '$userDir\\.fastshare';
    } else {
      final dir = await getApplicationDocumentsDirectory();
      basePath = '${dir.path}/.fastshare';
    }
    final directory = Directory(basePath);
    if (!await directory.exists()) await directory.create(recursive: true);
    return File('$basePath${Platform.pathSeparator}transfer_queue.json');
  }
}
