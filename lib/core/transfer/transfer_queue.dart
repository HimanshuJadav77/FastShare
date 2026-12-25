import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';
import 'package:fastshare/core/repositories/transfer_queue_repository.dart';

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
  final int retransmitCount;
  final int reconnectCount;
  final String? lastStallReason;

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
    this.retransmitCount = 0,
    this.reconnectCount = 0,
    this.lastStallReason,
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
    int? retransmitCount,
    int? reconnectCount,
    String? lastStallReason,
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
      retransmitCount: retransmitCount ?? this.retransmitCount,
      reconnectCount: reconnectCount ?? this.reconnectCount,
      lastStallReason: lastStallReason ?? this.lastStallReason,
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
    'retransmitCount': retransmitCount,
    'reconnectCount': reconnectCount,
    'lastStallReason': lastStallReason,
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
      retransmitCount: json['retransmitCount'] as int? ?? 0,
      reconnectCount: json['reconnectCount'] as int? ?? 0,
      lastStallReason: json['lastStallReason'] as String?,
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
enum TransferItemStatus { waiting, transferring, stalled, recovering, paused, completed, failed }

class TransferQueueNotifier extends Notifier<List<TransferItem>> {
  ITransferQueueRepository get _repo => ref.read(transferQueueRepositoryProvider);

  @override
  List<TransferItem> build() {
    _loadQueue();
    return [];
  }

  bool _loaded = false;

  List<TransferItem> get allSortedItems => [
    ...state.where((i) =>
        i.status == TransferItemStatus.transferring ||
        i.status == TransferItemStatus.stalled ||
        i.status == TransferItemStatus.recovering),
    ...state.where((i) =>
        i.status == TransferItemStatus.waiting ||
        i.status == TransferItemStatus.paused),
    ...state.where((i) => i.status == TransferItemStatus.failed),
    ...state.where((i) => i.status == TransferItemStatus.completed),
  ];

  bool get hasActiveTransfers => state.any((i) =>
      i.status == TransferItemStatus.transferring ||
      i.status == TransferItemStatus.stalled ||
      i.status == TransferItemStatus.recovering);

  int get sendingCount => state.where((i) =>
    i.direction == TransferDirection.sending &&
    (i.status == TransferItemStatus.transferring ||
     i.status == TransferItemStatus.waiting ||
     i.status == TransferItemStatus.stalled ||
     i.status == TransferItemStatus.recovering)
  ).length;

  int get receivingCount => state.where((i) =>
    i.direction == TransferDirection.receiving &&
    (i.status == TransferItemStatus.transferring ||
     i.status == TransferItemStatus.waiting ||
     i.status == TransferItemStatus.stalled ||
     i.status == TransferItemStatus.recovering)
  ).length;

  int get activeSendingCount => state.where((i) =>
    i.direction == TransferDirection.sending &&
    (i.status == TransferItemStatus.transferring ||
     i.status == TransferItemStatus.stalled ||
     i.status == TransferItemStatus.recovering)
  ).length;

  int get activeReceivingCount => state.where((i) =>
    i.direction == TransferDirection.receiving &&
    (i.status == TransferItemStatus.transferring ||
     i.status == TransferItemStatus.stalled ||
     i.status == TransferItemStatus.recovering)
  ).length;

  double get totalSpeed => state
    .where((i) => i.status == TransferItemStatus.transferring)
    .fold(0.0, (sum, i) => sum + i.speedBytesPerSec);

  TransferItem? getItem(String id) {
    for (final item in state) {
      if (item.id == id) return item;
    }
    return null;
  }

  void addItem(TransferItem item) {
    if (state.any((i) => i.id == item.id || (i.fileName == item.fileName && i.fileSize == item.fileSize && (i.status == TransferItemStatus.waiting || i.status == TransferItemStatus.transferring || i.status == TransferItemStatus.stalled || i.status == TransferItemStatus.recovering)))) {
      FastLogger.info('Prevented duplicate active queue item: ${item.fileName}', category: 'QUEUE');
      return;
    }
    state = [...state, item];
    _saveQueue();
  }

  void addItems(List<TransferItem> items) {
    final existingIds = state.map((i) => i.id).toSet();
    final newItems = items.where((i) => existingIds.add(i.id)).toList();
    if (newItems.isEmpty) return;
    state = [...state, ...newItems];
    _saveQueue();
  }

  int _lastProgressSaveMs = 0;

  void updateProgress(String id, double progress, double speed, int bytesTransferred) {
    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(
            progress: progress,
            speedBytesPerSec: speed,
            bytesTransferred: bytesTransferred,
            status: (item.status == TransferItemStatus.waiting ||
                    item.status == TransferItemStatus.stalled ||
                    item.status == TransferItemStatus.recovering)
                ? TransferItemStatus.transferring
                : item.status,
          )
        else
          item,
    ];
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastProgressSaveMs >= 3000) {
      _lastProgressSaveMs = now;
      _saveQueue();
    }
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
            speedBytesPerSec: 0.0,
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
      final loaded = await _repo.loadQueue();
      _loaded = true;
      // Preserve any items added synchronously while loadQueue() was awaiting disk I/O.
      // Previously `state = loaded` wiped newly enqueued items sent from HomeScreen!
      if (loaded.isNotEmpty) {
        final currentIds = state.map((i) => i.id).toSet();
        final restored = loaded.where((i) => !currentIds.contains(i.id)).toList();
        if (restored.isNotEmpty) {
          state = [...restored, ...state];
        }
      }
      FastLogger.info('Loaded ${loaded.length} persistent queue items (active total: ${state.length})', category: 'QUEUE');
    } catch (e) {
      FastLogger.error('Failed to load queue: $e', category: 'QUEUE');
      _loaded = true;
    }
  }

  void clearCompleted() {
    state = state.where((i) => i.status != TransferItemStatus.completed).toList();
    _saveQueue();
  }

  Timer? _saveTimer;

  void _saveQueue() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 750), () async {
      try {
        await _repo.saveQueue(state);
      } catch (e) {
        FastLogger.error('Failed to save queue: $e', category: 'QUEUE');
      }
    });
  }
}
