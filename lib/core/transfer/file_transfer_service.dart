import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:fastshare/core/networking/app_connection.dart';
import 'package:fastshare/core/networking/heartbeat_manager.dart';
import 'package:fastshare/core/transfer/transfer_queue.dart';
import 'package:fastshare/core/transfer/transfer_telemetry.dart';
import 'package:fastshare/core/transfer/isolate_sender.dart';
import 'package:fastshare/core/transfer/isolate_receiver.dart';
import 'package:fastshare/core/transfer/background_service.dart';
import 'package:fastshare/core/transfer/protocol_constants.dart';
import 'package:fastshare/core/transfer/adaptive_config.dart';
import 'package:fastshare/core/networking/dialog_manager.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/services/service_registry.dart';
import 'package:storage_space/storage_space.dart';

class FileTransferService {
  static final FileTransferService _instance = FileTransferService._internal();
  factory FileTransferService() => _instance;
  FileTransferService._internal();

  String sessionToken = '';

  int get dataPort => ProtocolConstants.dataPort;

  AdaptiveTransferConfig? _adaptiveConfig;
  int? _negotiatedChunkSize;

  int get parallelStreams {
    final config = _getAdaptiveConfig();
    return config.parallelStreams;
  }

  int get chunkSize {
    if (_negotiatedChunkSize != null) return _negotiatedChunkSize!;
    final config = _getAdaptiveConfig();
    return config.chunkSize;
  }

  int get flushInterval {
    final config = _getAdaptiveConfig();
    return config.flushInterval;
  }

  int get receiverHighWaterMark {
    final config = _getAdaptiveConfig();
    return config.receiverHighWaterMark;
  }

  int get receiverLowWaterMark {
    final config = _getAdaptiveConfig();
    return config.receiverLowWaterMark;
  }

  void setNegotiatedChunkSize(int size) {
    _negotiatedChunkSize = size;
    _adaptiveConfig = AdaptiveTransferConfig.forNegotiatedChunk(
      size,
      isAndroid: Platform.isAndroid,
      speedMode: transferSpeedMode,
    );
    FastLogger.info(
      'Locked global session chunk size: ${size ~/ (1024 * 1024)}MB (parallel: ${_adaptiveConfig!.parallelStreams})',
      category: 'TRANSFER',
    );
  }

  void resetNegotiatedChunkSize() {
    _negotiatedChunkSize = null;
    _adaptiveConfig = null;
  }

  AdaptiveTransferConfig _getAdaptiveConfig() {
    if (_adaptiveConfig != null) return _adaptiveConfig!;
    _adaptiveConfig = AdaptiveTransferConfig.defaults(
      isAndroid: Platform.isAndroid,
    );
    return _adaptiveConfig!;
  }

  Future<void> initializeAdaptiveConfig() async {
    final linkSpeed = await WifiLinkSpeed.getLinkSpeedMbps();
    if (linkSpeed != null && linkSpeed > 0) {
      _adaptiveConfig = AdaptiveTransferConfig.forLinkSpeed(
        linkSpeed,
        isAndroid: Platform.isAndroid,
      );
      FastLogger.info(
        'Adaptive config initialized: linkSpeed=${linkSpeed}Mbps, chunkSize=${_adaptiveConfig!.chunkSize ~/ (1024 * 1024)}MB, streams=${_adaptiveConfig!.parallelStreams}',
        category: 'ADAPTIVE',
      );
    }
  }

  bool get autoResume => true;

  TransferQueueNotifier get _queue =>
      ServiceRegistry.read(transferQueueProvider.notifier);
  TransferHistoryNotifier get _history =>
      ServiceRegistry.read(transferHistoryProvider.notifier);
  bool _receiving = false;

  String? customDownloadPath;
  String transferSpeedMode = 'high';
  static GlobalKey<NavigatorState>? get navigatorKey =>
      ServiceRegistry.navigatorKey;
  String connectedDeviceName = 'Unknown';

  final DataPlaneMonitor dataPlane = DataPlaneMonitor();

  final Map<String, TelemetryNotifier> telemetry = {};
  final Map<String, (Isolate, SendPort?)> _activeSenders = {};
  final Map<String, int> _retryCounts = {};
  int _lastProgressMs = 0;

  bool get isTransferAdvancing {
    final hasActive = hasActiveSenders || isReceiving;
    if (!hasActive) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    return dataPlane.hasRecentActivity() || (now - _lastProgressMs) < 30000;
  }

  Isolate? _receiverIsolate;
  SendPort? _receiverCmdPort;
  StreamSubscription? _receiverReplySub;

  // ─── RECEIVER ─────────────────────────────────────────────────────────────

  Future<void> startReceiver() async {
    if (_receiving) {
      updateReceiverConfig();
      return;
    }
    _receiving = true;

    Directory? dir;
    final isStaleAndroidDefault =
        Platform.isAndroid &&
            (customDownloadPath == '/Downloads/Fastshare' ||
                customDownloadPath == '/Downloads/FastShare');
    if (customDownloadPath != null &&
        customDownloadPath!.isNotEmpty &&
        !isStaleAndroidDefault) {
      dir = Directory(customDownloadPath!);
    } else {
      if (Platform.isAndroid) {
        final d = Directory('/storage/emulated/0/Download');
        try {
          if (!d.existsSync()) d.createSync(recursive: true);
        } catch (_) {}
        dir = d;
      } else {
        try {
          dir = await getDownloadsDirectory();
        } catch (_) {}
        dir ??= await getApplicationDocumentsDirectory();
      }
    }

    final String saveDirStr;
    if (customDownloadPath != null &&
        customDownloadPath!.isNotEmpty &&
        !isStaleAndroidDefault) {
      saveDirStr = customDownloadPath!;
    } else {
      saveDirStr = p.join(dir.path, 'FastShare');
    }

    final replyPort = ReceivePort();
    final args = ReceiverIsolateArgs(
      replyPort: replyPort.sendPort,
      dataPort: dataPort,
      saveDirectory: saveDirStr,
      autoResumeEnabled: autoResume,
      chunkSize: chunkSize,
      sessionToken: sessionToken,
    );

    _receiverIsolate = await Isolate.spawn(isolateReceiverEntry, args);

    _receiverReplySub = replyPort.listen((msg) {
      if (msg is SendPort) {
        _receiverCmdPort = msg;
      } else if (msg is String && msg.startsWith('ERROR:')) {
        FastLogger.error('Receiver isolate error: $msg', category: 'FILE-RX');
        _receiving = false;
      } else if (msg is ReceiverOfferMsg) {
        dataPlane.recordActivity(msg.id);
        _lastProgressMs = DateTime.now().millisecondsSinceEpoch;
        _hasEnoughSpace(msg.size).then((hasSpace) {
          if (!hasSpace) {
            _showError(
              'Storage Full',
              'Not enough storage space to receive "${msg.name}".',
            );
            _queue.failItem(msg.id);
            return;
          }

          telemetry[msg.id] = TelemetryNotifier(
            fileSize: msg.size,
            initialBytes: 0,
          );
          BackgroundService().startBackgroundTransfer(
            msg.name,
            fileIndex: msg.batchIndex,
            totalFiles: msg.batchTotal,
          );

          final localFile = File('$saveDirStr/${msg.name}');
          final existingIdx = ServiceRegistry.read(
            transferQueueProvider,
          ).indexWhere((i) => i.id == msg.id);

          if (existingIdx >= 0) {
            _queue.updateItemStatus(
              msg.id,
              TransferItemStatus.transferring,
              localFile: localFile,
            );
          } else {
            _queue.addItem(
              TransferItem(
                id: msg.id,
                fileName: msg.name,
                fileSize: msg.size,
                direction: TransferDirection.receiving,
                status: TransferItemStatus.transferring,
                localFile: localFile,
                batchIndex: msg.batchIndex,
                batchTotal: msg.batchTotal,
              ),
            );
          }
        });
      } else if (msg is ReceiverTelemetryMsg) {
        dataPlane.recordActivity(msg.id);
        _lastProgressMs = DateTime.now().millisecondsSinceEpoch;
        final t = telemetry[msg.id];
        if (t != null) {
          t.updateFromIsolate(msg.bytesDone, msg.speedBps);

          if (t.fileSize > 0) {
            final item = ServiceRegistry.read(transferQueueProvider)
                .cast<TransferItem?>()
                .firstWhere((i) => i?.id == msg.id, orElse: () => null);
            final fileName = item?.fileName ?? 'file';
            BackgroundService().updateProgress(
              fileName: fileName,
              bytesDone: msg.bytesDone,
              totalBytes: t.fileSize,
              fileIndex: item?.batchIndex ?? 1,
              totalFiles: item?.batchTotal ?? 1,
              speedBps: msg.speedBps,
            );
            _queue.updateProgress(
              msg.id,
              msg.bytesDone / t.fileSize,
              msg.speedBps,
              msg.bytesDone,
            );
          }

          if (msg.isDone) {
            t.markDone();
            _queue.completeItem(msg.id);
            final item = ServiceRegistry.read(
              transferQueueProvider,
            ).firstWhere((i) => i.id == msg.id, orElse: () => _dummyItem);
            unawaited(
              _history.addRecord(
                TransferRecord(
                  fileName: item.fileName,
                  fileSize: item.fileSize,
                  direction: 'received',
                  deviceName: connectedDeviceName,
                  timestamp: DateTime.now(),
                ),
              ),
            );

            final queueList = ServiceRegistry.read(transferQueueProvider);
            if (queueList.isNotEmpty &&
                queueList.every(
                  (i) =>
                      i.status == TransferItemStatus.completed ||
                      i.status == TransferItemStatus.failed,
                )) {
              BackgroundService().showCompletionNotification();
            }
          } else if (msg.isError) {
            t.markError();
            _queue.failItem(msg.id);
          }
        }
      }
    });

    FastLogger.info(
      'Background Receiver Isolate active on port $dataPort',
      category: 'FILE-RX',
    );
  }

  void updateReceiverConfig() {
    if (_receiverCmdPort != null) {
      Future(() async {
        final Directory dir;
        if (Platform.isAndroid) {
          final d = Directory('/storage/emulated/0/Download');
          try {
            if (!d.existsSync()) d.createSync(recursive: true);
          } catch (_) {}
          dir = d;
        } else {
          Directory? d;
          try {
            d = await getDownloadsDirectory();
          } catch (_) {}
          dir = d ?? await getApplicationDocumentsDirectory();
        }
        final isStaleAndroidDefault =
            Platform.isAndroid &&
                (customDownloadPath == '/Downloads/Fastshare' ||
                    customDownloadPath == '/Downloads/FastShare');
        final String saveDirStr;
        if (customDownloadPath != null &&
            customDownloadPath!.isNotEmpty &&
            !isStaleAndroidDefault) {
          saveDirStr = customDownloadPath!;
        } else {
          saveDirStr = p.join(dir.path, 'FastShare');
        }

        _receiverCmdPort!.send(
          ReceiverUpdateConfigMsg(
            saveDirectory: saveDirStr,
            autoResumeEnabled: autoResume,
            sessionToken: sessionToken,
          ),
        );
      });
    }
  }

  static final _dummyItem = TransferItem(
    id: 'dummy',
    fileName: '',
    fileSize: 1,
    direction: TransferDirection.receiving,
    status: TransferItemStatus.transferring,
    localFile: File(''),
  );

  // ─── SENDER ─────────────────────────────────────────────────────────────

  String? _currentPeerIp;

  void setPeerIp(String ip) {
    _currentPeerIp = ip;
  }

  void processQueue() {
    if (_currentPeerIp == null) return;
    if (_activeSenders.isNotEmpty) return; // Strict Sequential Constraint!

    final nextItem = ServiceRegistry.read(transferQueueProvider)
        .cast<TransferItem?>()
        .firstWhere(
          (i) =>
              i!.status == TransferItemStatus.waiting &&
              i.direction == TransferDirection.sending,
          orElse: () => null,
        );

    if (nextItem == null) {
      final queueList = ServiceRegistry.read(transferQueueProvider);
      if (queueList.isNotEmpty &&
          queueList.every(
            (i) =>
                i.status == TransferItemStatus.completed ||
                i.status == TransferItemStatus.failed,
          )) {
        BackgroundService().showCompletionNotification();
      }
      return;
    }

    BackgroundService().startBackgroundTransfer(
      'Sending ${nextItem.fileName}',
      fileIndex: nextItem.batchIndex,
      totalFiles: nextItem.batchTotal,
      initialProgress: nextItem.bytesTransferred,
      initialMax: nextItem.fileSize,
    );
    _sendSingleFile(_currentPeerIp!, nextItem);
  }

  Future<void> _sendSingleFile(String peerIp, TransferItem item) async {
    if (!item.localFile!.existsSync()) {
      _queue.failItem(item.id);
      processQueue();
      return;
    }
    final fileSize = item.localFile!.lengthSync();
    _queue.updateItemStatus(item.id, TransferItemStatus.transferring);

    final now = DateTime.now().millisecondsSinceEpoch;
    _lastProgressMs = now;
    dataPlane.recordActivity(item.id);

    telemetry[item.id] ??= TelemetryNotifier(fileSize: fileSize);
    telemetry[item.id]!.setState(TelemetryState.active);

    final resumeFromChunk = (item.bytesTransferred / chunkSize).floor();

    final replyPort = ReceivePort();
    final args = SenderIsolateArgs(
      replyPort: replyPort.sendPort,
      peerIp: peerIp,
      dataPort: dataPort,
      fileId: item.id,
      fileName: item.fileName,
      filePath: item.localFile!.path,
      fileSize: fileSize,
      chunkSize: chunkSize,
      parallelStreams: parallelStreams,
      flushInterval: flushInterval,
      resumeFromChunk: resumeFromChunk,
      batchIndex: item.batchIndex,
      batchTotal: item.batchTotal,
      sessionToken: sessionToken,
    );

    final isolate = await Isolate.spawn(isolateSenderEntry, args);
    _activeSenders[item.id] = (isolate, null);

    replyPort.listen((msg) {
      if (msg is SendPort) {
        _activeSenders[item.id] = (isolate, msg);
      } else if (msg is SenderTelemetry) {
        dataPlane.recordActivity(msg.fileId);
        _lastProgressMs = DateTime.now().millisecondsSinceEpoch;
        final notifier = telemetry[msg.fileId];
        if (notifier == null) return;
        if (msg.isDone) {
          notifier.markDone();
          _queue.completeItem(item.id);
          _activeSenders.remove(item.id);
          _retryCounts.remove(item.id);
          dataPlane.remove(item.id);
          replyPort.close();
          unawaited(
            _history.addRecord(
              TransferRecord(
                fileName: item.fileName,
                fileSize: fileSize,
                direction: 'sent',
                deviceName: connectedDeviceName,
                timestamp: DateTime.now(),
              ),
            ),
          );
          processQueue();
        } else if (msg.isError) {
          replyPort.close();
          _retrySender(peerIp, item);
        } else {
          notifier.updateFromIsolate(msg.bytesDone, msg.speedBps);
          if (fileSize > 0) {
            BackgroundService().updateProgress(
              fileName: item.fileName,
              bytesDone: msg.bytesDone,
              totalBytes: fileSize,
              fileIndex: item.batchIndex,
              totalFiles: item.batchTotal,
              speedBps: msg.speedBps,
            );
            _queue.updateProgress(
              item.id,
              msg.bytesDone / fileSize,
              msg.speedBps,
              msg.bytesDone,
            );
          }
        }
      }
    });
  }

  void _retrySender(String peerIp, TransferItem item) {
    final entry = _activeSenders.remove(item.id);
    if (entry != null) {
      try {
        entry.$2?.send(SenderCmd.cancel);
        entry.$1.kill(priority: Isolate.immediate);
      } catch (_) {}
    }

    final currentRetries = _retryCounts[item.id] ?? 0;
    if (currentRetries < 3) {
      _retryCounts[item.id] = currentRetries + 1;
      final backoffSec = (currentRetries == 0)
          ? 1
          : (currentRetries == 1 ? 2 : 4);

      FastLogger.warning(
        'Retrying file transfer "${item.fileName}" (${currentRetries + 1}/3) after ${backoffSec}s backoff',
        category: 'FILE-TX',
      );

      try {
        AppConnection().sendTransferControl('RESET_FILE', item.id);
      } catch (_) {}

      Future.delayed(Duration(seconds: backoffSec), () {
        final currentItem = _queue.getItem(item.id) ?? item;
        if (!currentItem.isCancelled && !currentItem.isPaused) {
          _sendSingleFile(peerIp, currentItem);
        }
      });
    } else {
      FastLogger.error(
        'File transfer "${item.fileName}" failed after 3 retries',
        category: 'FILE-TX',
      );
      telemetry[item.id]?.markError();
      _queue.failItem(item.id);
      _activeSenders.remove(item.id);
      _retryCounts.remove(item.id);
      dataPlane.remove(item.id);
      processQueue();
    }
  }

  void pauseSender(String itemId) {
    _activeSenders[itemId]?.$2?.send(SenderCmd.pause);
    telemetry[itemId]?.setState(TelemetryState.paused);
    _queue.pauseItem(itemId);
  }

  void resumeSender(String itemId) {
    if (_activeSenders.containsKey(itemId)) {
      _activeSenders[itemId]?.$2?.send(SenderCmd.resume);
      telemetry[itemId]?.setState(TelemetryState.active);
      _queue.resumeItem(itemId);
    } else {
      _queue.queueForResume(itemId);
      processQueue();
    }
  }

  void cancelSender(String itemId) {
    final entry = _activeSenders.remove(itemId);
    if (entry != null) {
      try {
        entry.$2?.send(SenderCmd.cancel);
        entry.$1.kill(priority: Isolate.immediate);
      } catch (_) {}
    }
    telemetry[itemId]?.markError();
    _queue.cancelItem(itemId);
    _retryCounts.remove(itemId);
    dataPlane.remove(itemId);
    BackgroundService().stopBackgroundTransfer();
    processQueue();
  }

  void cancelReceiver(String itemId) {
    if (_receiverCmdPort != null) {
      _receiverCmdPort!.send(ReceiverCancelMsg(itemId));
    }
    telemetry[itemId]?.markError();
    _queue.cancelItem(itemId);
    BackgroundService().stopBackgroundTransfer();
  }

  void cancelTransfer(String itemId) {
    cancelSender(itemId);
    cancelReceiver(itemId);
  }

  void pauseTransfer(String itemId) {
    pauseSender(itemId);
    _queue.pauseItem(itemId);
  }

  void resumeTransfer(String itemId) {
    resumeSender(itemId);
    _queue.resumeItem(itemId);
  }

  void forceRetrySender(String itemId) {
    final entry = _activeSenders.remove(itemId);
    if (entry != null) {
      try {
        entry.$2?.send(SenderCmd.cancel);
        entry.$1.kill(priority: Isolate.immediate);
      } catch (_) {}
    }
    telemetry.remove(itemId);
    _retryCounts.remove(itemId);
    dataPlane.remove(itemId);
    _queue.retryItem(itemId);
    if (_currentPeerIp != null) {
      processQueue();
    }
  }

  void resetReceiverForRetry(String itemId) {
    if (_receiverCmdPort != null) {
      _receiverCmdPort!.send(ReceiverResetMsg(itemId));
    }
    telemetry.remove(itemId);
    _queue.retryItem(itemId);
  }

  void pauseAllSenders() {
    for (final id in _activeSenders.keys.toList()) {
      pauseSender(id);
    }
  }

  void stopReceiver() {
    _receiving = false;
    _receiverCmdPort?.send(ReceiverCmd.stop);
    _receiverCmdPort = null;
    _receiverReplySub?.cancel();
    _receiverReplySub = null;

    Future.delayed(const Duration(milliseconds: 200), () {
      _receiverIsolate?.kill(priority: Isolate.immediate);
      _receiverIsolate = null;
    });
  }

  void stopAllSenders() {
    dataPlane.clear();
    for (final entry in _activeSenders.values) {
      try {
        entry.$2?.send(SenderCmd.cancel);
        entry.$1.kill(priority: Isolate.immediate);
      } catch (_) {}
    }
    _activeSenders.clear();
  }

  bool get isReceiving => _receiving;
  bool get hasActiveSenders => _activeSenders.isNotEmpty;

  Future<bool> _hasEnoughSpace(int bytes) async {
    if (!Platform.isAndroid) return true;
    try {
      final space = await getStorageSpace(
        lowOnSpaceThreshold: 200 * 1024 * 1024,
        fractionDigits: 2,
      );
      return space.free >= bytes;
    } catch (e) {
      FastLogger.warning('Storage check failed: $e', category: 'STORAGE');
      return true;
    }
  }

  void _showError(String title, String message) {
    final ctx = navigatorKey?.currentContext;
    if (ctx == null) return;
    DialogManager().showAppDialog(
      context: ctx,
      tag: 'transfer_error',
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Theme.of(dialogCtx).scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.red,
          ),
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}
