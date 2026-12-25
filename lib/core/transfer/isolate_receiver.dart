import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:fastshare/core/transfer/protocol_constants.dart';
import 'package:fastshare/core/utilities/crc32.dart';
import 'package:fastshare/core/security/input_validator.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';

class ReceiverCmd {
  static const String stop = 'STOP';
}

class ReceiverCancelMsg {
  final String fileId;
  const ReceiverCancelMsg(this.fileId);
}

class ReceiverResetMsg {
  final String fileId;
  const ReceiverResetMsg(this.fileId);
}

class ReceiverUpdateConfigMsg {
  final String saveDirectory;
  final bool autoResumeEnabled;
  final String sessionToken;
  const ReceiverUpdateConfigMsg({
    required this.saveDirectory,
    required this.autoResumeEnabled,
    this.sessionToken = '',
  });
}

class ReceiverIsolateArgs {
  final SendPort replyPort;
  final int dataPort;
  final String saveDirectory;
  final bool autoResumeEnabled;
  final int chunkSize;
  final String sessionToken;
  final int inactivityTimeoutMs;

  const ReceiverIsolateArgs({
    required this.replyPort,
    required this.dataPort,
    required this.saveDirectory,
    required this.autoResumeEnabled,
    required this.chunkSize,
    this.sessionToken = '',
    this.inactivityTimeoutMs = 60000,
  });
}

class ReceiverOfferMsg {
  final String id;
  final String name;
  final int size;
  final int batchIndex;
  final int batchTotal;
  const ReceiverOfferMsg(this.id, this.name, this.size, this.batchIndex, this.batchTotal);
}

class ReceiverTelemetryMsg {
  final String id;
  final int bytesDone;
  final double speedBps;
  final bool isDone;
  final bool isError;
  const ReceiverTelemetryMsg({
    required this.id,
    required this.bytesDone,
    this.speedBps = 0,
    this.isDone = false,
    this.isError = false,
  });
}

/// Back-pressure thresholds for the socket read buffer.
/// Bounded to 32 MB max in-flight memory to keep memory bounded on mobile devices.
const int _kPauseThreshold = 32 * 1024 * 1024;  // 32 MB
const int _kResumeThreshold = 8 * 1024 * 1024;   //  8 MB

/// Sentinel activeFileId meaning "consume the payload but throw it away"
const String _kDiscard = '__discard__';

@pragma('vm:entry-point')
Future<void> isolateReceiverEntry(ReceiverIsolateArgs args) async {
  final cmdPort = ReceivePort();
  args.replyPort.send(cmdPort.sendPort);

  String saveDir = args.saveDirectory;
  bool autoResume = args.autoResumeEnabled;
  String expectedSessionToken = args.sessionToken;

  ServerSocket? server;
  try {
    server = await ServerSocket.bind(InternetAddress.anyIPv4, args.dataPort, shared: true);
  } catch (e) {
    FastLogger.error('Failed to bind receiver socket on port ${args.dataPort}: $e', category: 'RECEIVER');
    args.replyPort.send('ERROR: $e');
    return;
  }

  final openFiles = <String, RandomAccessFile>{};
  final fileSizes = <String, int>{};
  final filePaths = <String, String>{};
  final fileChunkSizes = <String, int>{};

  // Tracks the last timestamp (ms) any socket received data for a given file
  final fileLastActive = <String, int>{};
  final discardedFiles = <String>{};
  final crcFailureCounts = <String, int>{};

  // Per-file SERIALIZED write chain. Guarantees the setPosition()+writeFrom()
  // pair for one chunk can never interleave with another chunk of the SAME
  // file arriving on a different parallel socket.
  final writeChains = <String, Future<void>>{};

  // Socket that carried the OFFER_FILE for each fileId
  final controlSockets = <String, Socket>{};

  // Indexes of chunks already written, per file (idempotent write accounting)
  final receivedChunks = <String, Set<int>>{};
  final contiguousChunks = <String, int>{};

  final telemetryBytes = <String, int>{};
  final telemetryWindow = <String, List<(int, int)>>{};
  final telemetryLastMs = <String, int>{};

  Future<void> failFile(String id, {String reason = 'error'}) async {
    fileLastActive.remove(id);
    discardedFiles.add(id);
    crcFailureCounts.remove(id);
    final raf = openFiles.remove(id);
    if (raf != null) {
      try {
        await (writeChains[id] ?? Future.value());
      } catch (_) {}
      try { await raf.close(); } catch (_) {}
    }
    writeChains.remove(id);
    fileSizes.remove(id);
    filePaths.remove(id);
    fileChunkSizes.remove(id);
    receivedChunks.remove(id);
    contiguousChunks.remove(id);
    final bytesSoFar = telemetryBytes.remove(id) ?? 0;
    telemetryWindow.remove(id);
    telemetryLastMs.remove(id);

    args.replyPort.send(ReceiverTelemetryMsg(
      id: id, bytesDone: bytesSoFar, isError: true,
    ));

    final ctrl = controlSockets.remove(id);
    if (ctrl != null) {
      try {
        ctrl.write('{"type":"FILE_ACK","id":"$id","ok":false,"reason":"$reason"}\n');
        await ctrl.flush();
      } catch (_) {}
      try { ctrl.destroy(); } catch (_) {}
    }
  }

  Future<void> completeFile(String id) async {
    fileLastActive.remove(id);
    discardedFiles.add(id);
    crcFailureCounts.remove(id);
    final raf = openFiles.remove(id);
    if (raf == null) return;

    // Drain all pending writes for this file before closing
    try {
      await (writeChains[id] ?? Future.value());
    } catch (e) {
      FastLogger.error('Pending write failure before completion for $id: $e', category: 'RECEIVER');
      try { await raf.close(); } catch (_) {}
      await failFile(id, reason: 'disk_write_drain');
      return;
    }
    writeChains.remove(id);

    try { await raf.flush(); } catch (_) {}
    try { await raf.close(); } catch (_) {}

    int totalBytes = telemetryBytes.remove(id) ?? 0;
    final declaredSize = fileSizes.remove(id) ?? 0;
    final destPath = filePaths.remove(id);
    final chunkSize = fileChunkSizes.remove(id) ?? ProtocolConstants.chunkSize;
    final chunks = receivedChunks.remove(id);
    contiguousChunks.remove(id);
    telemetryWindow.remove(id);
    telemetryLastMs.remove(id);

    // Final integrity decision: bytes on disk MUST equal the declared size
    final ok = totalBytes == declaredSize;
    if (!ok) {
      await failFile(id, reason: 'size_mismatch:$totalBytes/$declaredSize');
      return;
    }

    // Verify all chunks from 0 to expectedChunks - 1 are present
    final expectedChunks = declaredSize == 0 ? 0 : ((declaredSize + chunkSize - 1) ~/ chunkSize);
    bool allChunksPresent = true;
    if (chunks != null && expectedChunks > 0) {
      if (chunks.length != expectedChunks) {
        allChunksPresent = false;
      } else {
        for (int c = 0; c < expectedChunks; c++) {
          if (!chunks.contains(c)) {
            allChunksPresent = false;
            break;
          }
        }
      }
    }
    if (!allChunksPresent) {
      await failFile(id, reason: 'missing_chunks:${chunks?.length ?? 0}/$expectedChunks');
      return;
    }

    // Acknowledge to the sender immediately once confirmed
    final ctrl = controlSockets.remove(id);
    if (ctrl != null) {
      try {
        ctrl.write('{"type":"FILE_ACK","id":"$id","ok":true}\n');
        await ctrl.flush();
      } catch (_) {}
    }

    // Clean up companion .fsmeta tracking file upon verified completion
    if (destPath != null) {
      try {
        final metaFile = File('$destPath.fsmeta');
        if (metaFile.existsSync()) metaFile.deleteSync();
      } catch (_) {}
    }

    args.replyPort.send(ReceiverTelemetryMsg(
      id: id, bytesDone: totalBytes, isDone: true,
    ));
  }

  // Watchdog: fails stalled transfers only after generous inactivity (>60s)
  final inactivityWatchdog = Timer.periodic(const Duration(seconds: 5), (_) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final timeout = args.inactivityTimeoutMs;
    for (final entry in fileLastActive.entries.toList()) {
      final fileId = entry.key;
      final lastActive = entry.value;
      if (openFiles.containsKey(fileId) && (now - lastActive > timeout)) {
        FastLogger.warning(
          'Receiver socket inactivity watchdog triggered for "$fileId" (>${timeout ~/ 1000}s silent)',
          category: 'RECEIVER',
        );
        fileLastActive.remove(fileId);
        await failFile(fileId, reason: 'inactivity_timeout');
      }
    }
  });

  cmdPort.listen((msg) async {
    if (msg == ReceiverCmd.stop) {
      inactivityWatchdog.cancel();
      server?.close();
      for (final f in openFiles.values) {
        try { f.closeSync(); } catch (_) {}
      }
      cmdPort.close();
    } else if (msg is ReceiverUpdateConfigMsg) {
      saveDir = msg.saveDirectory;
      autoResume = msg.autoResumeEnabled;
      expectedSessionToken = msg.sessionToken;
    } else if (msg is ReceiverCancelMsg) {
      final filePath = filePaths[msg.fileId];
      await failFile(msg.fileId, reason: 'cancelled');
      if (filePath != null) {
        try { File(filePath).deleteSync(); } catch (_) {}
        try { File('$filePath.fsmeta').deleteSync(); } catch (_) {}
      }
    } else if (msg is ReceiverResetMsg) {
      await failFile(msg.fileId, reason: 'retry_reset');
    }
  });

  server.listen((Socket socket) {
    socket.setOption(SocketOption.tcpNoDelay, true);
    socket.done.catchError((_) {});

    final buffer = Queue<Uint8List>();
    int bufLen = 0;

    String? activeFileId;
    int activeChunkIndex = 0;
    int chunkExpected = 0;
    int chunkWriteOffset = 0;
    int expectedCrc32 = 0;
    final payloadBuf = BytesBuilder(copy: false);
    int payloadReceived = 0;

    StreamSubscription<Uint8List>? sub;
    bool inProcess = false;
    bool socketDead = false;

    void resetChunkState() {
      activeFileId = null;
      activeChunkIndex = 0;
      chunkExpected = 0;
      chunkWriteOffset = 0;
      expectedCrc32 = 0;
      payloadReceived = 0;
      payloadBuf.clear();
    }

    Future<void> enqueueVerifiedWrite(
      String id,
      RandomAccessFile raf,
      int offset,
      Uint8List payload,
    ) {
      final prev = writeChains[id] ?? Future.value();
      final completer = Completer<void>();
      writeChains[id] = completer.future;
      prev.catchError((_) {}).then((_) async {
        try {
          await raf.setPosition(offset);
          await raf.writeFrom(payload);
          completer.complete();
        } catch (e) {
          completer.completeError(e);
        }
      });
      return completer.future;
    }

    Future<void> process() async {
      if (inProcess || socketDead) return;
      inProcess = true;
      try {
        while (buffer.isNotEmpty && !socketDead) {
          if (activeFileId != null && discardedFiles.contains(activeFileId)) {
            activeFileId = _kDiscard;
          }
          if (activeFileId != null && chunkExpected > 0) {
            // Consuming chunk PAYLOAD bytes
            final data = buffer.first;
            final remaining = chunkExpected - payloadReceived;
            final take = data.length <= remaining ? data.length : remaining;

            payloadBuf.add(
              take == data.length ? data : Uint8List.sublistView(data, 0, take),
            );
            payloadReceived += take;

            if (data.length <= remaining) {
              buffer.removeFirst();
              bufLen -= data.length;
            } else {
              buffer.removeFirst();
              buffer.addFirst(Uint8List.sublistView(data, take));
              bufLen -= take;
            }

            // Unpause socket whenever buffer drains below low-water mark
            if (sub != null && !socketDead && sub.isPaused && bufLen <= _kResumeThreshold) {
              sub.resume();
            }

            if (payloadReceived >= chunkExpected) {
              final payload = payloadBuf.takeBytes();
              payloadBuf.clear();

              final thisId = activeFileId!;
              final thisIndex = activeChunkIndex;
              final writeOffset = chunkWriteOffset;
              final expectedCrc = expectedCrc32;
              final declaredSize = chunkExpected;

              if (thisId == _kDiscard || discardedFiles.contains(thisId)) {
                resetChunkState();
                continue;
              }

              final computedCrc = Crc32.compute(payload);
              final raf = openFiles[thisId];
              if (raf == null) {
                resetChunkState();
                continue;
              }

              // Integrity validation
              final crcOk = expectedCrc != 0 && computedCrc == expectedCrc;
              final lengthOk = payload.length == declaredSize &&
                  payload.length == chunkExpectedFor(thisId, thisIndex, fileSizes, fileChunkSizes);

              if (!lengthOk || !crcOk) {
                resetChunkState();
                final fails = (crcFailureCounts[thisId] ?? 0) + 1;
                crcFailureCounts[thisId] = fails;
                if (fails <= 3) {
                  FastLogger.warning(
                    'Integrity mismatch on chunk $thisIndex of $thisId (attempt $fails/3), requesting retransmission',
                    category: 'RECEIVER',
                  );
                  final ctrl = controlSockets[thisId];
                  if (ctrl != null) {
                    try {
                      ctrl.write('{"type":"REQUEST_RETRY_CHUNK","id":"$thisId","chunk":$thisIndex}\n');
                      await ctrl.flush();
                    } catch (_) {}
                  }
                  continue;
                }
                await failFile(thisId, reason: crcOk ? 'bad_length' : 'crc_mismatch');
                continue;
              }

              // Sequential positioned write directly to destination file
              try {
                await enqueueVerifiedWrite(thisId, raf, writeOffset, payload);
                fileLastActive[thisId] = DateTime.now().millisecondsSinceEpoch;
              } catch (e) {
                FastLogger.error('Disk write error on $thisId: $e', category: 'RECEIVER');
                await failFile(thisId, reason: 'disk_write');
                resetChunkState();
                continue;
              }

              final indexes = receivedChunks.putIfAbsent(thisId, () => <int>{});
              if (indexes.add(thisIndex)) {
                telemetryBytes[thisId] = (telemetryBytes[thisId] ?? 0) + payload.length;
              }
              var contiguous = contiguousChunks[thisId] ?? 0;
              final prevContiguous = contiguous;
              while (indexes.contains(contiguous)) {
                contiguous++;
              }
              contiguousChunks[thisId] = contiguous;
              final bytesDone = telemetryBytes[thisId]!;
              final totalSize = fileSizes[thisId] ?? 0;
              final thisChunkSize = fileChunkSizes[thisId] ?? args.chunkSize;

              resetChunkState();

              if (bytesDone >= totalSize) {
                await completeFile(thisId);
              } else {
                final nowMs = DateTime.now().millisecondsSinceEpoch;
                final lastMs = telemetryLastMs[thisId] ?? 0;

                final window = telemetryWindow.putIfAbsent(thisId, () => []);
                window.add((nowMs, bytesDone));
                final cutoff = nowMs - 2000;
                while (window.isNotEmpty && window.first.$1 < cutoff) {
                  window.removeAt(0);
                }

                if (nowMs - lastMs >= 250) {
                  // Only persist .fsmeta resume state for multi-chunk files when contiguous advances
                  if (totalSize > thisChunkSize && contiguous > prevContiguous) {
                    final destPath = filePaths[thisId];
                    if (destPath != null) {
                      try {
                        final meta = File('$destPath.fsmeta');
                        unawaited(meta.writeAsString(jsonEncode({
                          'id': thisId,
                          'size': totalSize,
                          'chunk_size': thisChunkSize,
                          'contiguous_chunks': contiguous,
                        })));
                      } catch (_) {}
                    }
                  }

                  double speedBps = 0;
                  if (window.length >= 2) {
                    final dBytes = window.last.$2 - window.first.$2;
                    final dMs = window.last.$1 - window.first.$1;
                    if (dMs > 0) speedBps = dBytes * 1000 / dMs;
                  }
                  args.replyPort.send(ReceiverTelemetryMsg(
                    id: thisId, bytesDone: bytesDone, speedBps: speedBps,
                  ));
                  telemetryLastMs[thisId] = nowMs;
                }
              }

              // Resume reading if buffer drained below resume threshold
              if (sub != null && sub.isPaused && bufLen <= _kResumeThreshold) {
                sub.resume();
              }
            }
          } else {
            // Parsing HEADER line (terminated by '\n')
            int nl = -1;
            int acc = 0;
            for (final chunk in buffer) {
              final idx = chunk.indexOf(10);
              if (idx != -1) { nl = acc + idx; break; }
              acc += chunk.length;
            }
            if (nl == -1) break;

            final hBytes = Uint8List(nl);
            int off = 0;
            for (final chunk in buffer) {
              final take = (nl - off).clamp(0, chunk.length);
              hBytes.setRange(off, off + take, chunk);
              off += take;
              if (off >= nl) break;
            }

            int toConsume = nl + 1;
            while (toConsume > 0 && buffer.isNotEmpty) {
              final first = buffer.first;
              if (first.length <= toConsume) {
                toConsume -= first.length;
                bufLen -= first.length;
                buffer.removeFirst();
              } else {
                buffer.removeFirst();
                buffer.addFirst(Uint8List.sublistView(first, toConsume));
                bufLen -= toConsume;
                toConsume = 0;
              }
            }

            try {
              final rawJson = utf8.decode(hBytes, allowMalformed: true);
              final validated = InputValidator.validateControlMessage(rawJson);
              if (validated == null) continue;

              final h = validated;
              final type = h['type'] as String?;
              final incomingToken = h['token'] as String? ?? '';

              if (expectedSessionToken.isNotEmpty &&
                  incomingToken.isNotEmpty &&
                  incomingToken != expectedSessionToken) {
                socketDead = true;
                socket.destroy();
                return;
              }

              if (type == 'OFFER_FILE') {
                final id = h['id'] as String;
                final rawName = h['name'] as String;
                final originalName = p.basename(rawName);
                final size = (h['size'] as num).toInt();
                final bIndex = (h['batch_index'] as num?)?.toInt() ?? 1;
                final bTotal = (h['batch_total'] as num?)?.toInt() ?? 1;
                final senderChunkSize = (h['chunk_size'] as num?)?.toInt() ?? args.chunkSize;

                controlSockets[id] = socket;

                Directory dir = Directory(saveDir);
                try {
                  if (!dir.existsSync()) dir.createSync(recursive: true);
                } catch (_) {
                  if (Platform.isAndroid) {
                    dir = Directory('/storage/emulated/0/Download/FastShare');
                    try {
                      if (!dir.existsSync()) dir.createSync(recursive: true);
                    } catch (_) {}
                  }
                }

                String name = InputValidator.sanitizeFileName(originalName);
                File targetFile = File('${dir.path}/$name');
                File metaFile = File('${dir.path}/$name.fsmeta');

                // Prevent overwriting previously finished files
                if (targetFile.existsSync() && !metaFile.existsSync()) {
                  int counter = 1;
                  final ext = p.extension(originalName);
                  final nameWithoutExt = p.basenameWithoutExtension(originalName);
                  while (targetFile.existsSync() && !metaFile.existsSync()) {
                    name = '$nameWithoutExt ($counter)$ext';
                    targetFile = File('${dir.path}/$name');
                    metaFile = File('${dir.path}/$name.fsmeta');
                    counter++;
                  }
                }

                bool isResuming = false;
                int startChunk = 0;

                if (targetFile.existsSync() && metaFile.existsSync() && autoResume && size > 0) {
                  try {
                    final metaJson = jsonDecode(metaFile.readAsStringSync()) as Map<String, dynamic>;
                    if (metaJson['id'] == id &&
                        metaJson['size'] == size &&
                        metaJson['chunk_size'] == senderChunkSize) {
                      final savedChunk = (metaJson['contiguous_chunks'] as num?)?.toInt() ?? 0;
                      final existingLen = targetFile.lengthSync();
                      final maxSafeChunk = existingLen ~/ senderChunkSize;
                      startChunk = savedChunk <= maxSafeChunk ? savedChunk : maxSafeChunk;
                      if (startChunk > 0 && startChunk * senderChunkSize < size) {
                        isResuming = true;
                      } else {
                        startChunk = 0;
                      }
                    }
                  } catch (_) {
                    startChunk = 0;
                    isResuming = false;
                  }
                }

                if (!isResuming) {
                  startChunk = 0;
                  try { if (targetFile.existsSync()) targetFile.deleteSync(); } catch (_) {}
                  try { if (metaFile.existsSync()) metaFile.deleteSync(); } catch (_) {}
                }

                // If already opened, close stale handle
                if (openFiles.containsKey(id)) {
                  final oldRaf = openFiles.remove(id);
                  if (oldRaf != null) {
                    try { await (writeChains[id] ?? Future.value()); } catch (_) {}
                    try { await oldRaf.close(); } catch (_) {}
                  }
                  writeChains.remove(id);
                  receivedChunks.remove(id);
                  telemetryBytes.remove(id);
                }

                if (!openFiles.containsKey(id)) {
                  RandomAccessFile? raf;
                  File activeTargetFile = targetFile;

                  try {
                    raf = await activeTargetFile.open(
                      mode: isResuming ? FileMode.append : FileMode.write,
                    );
                  } catch (e) {
                    FastLogger.warning('Opening targetFile at ${targetFile.path} failed: $e, attempting fallback', category: 'RECEIVER');
                    final candidateDirs = <Directory>[
                      if (Platform.isAndroid) ...[
                        Directory('/storage/emulated/0/Download/FastShare'),
                        Directory('/storage/emulated/0/Download'),
                        Directory('/storage/emulated/0/Android/media/com.fastshare.app'),
                      ],
                      // Never use internal Directory.systemTemp on Android to prevent storage bloat and unopenable files
                      if (!Platform.isAndroid) Directory.systemTemp,
                    ];
                    for (final cand in candidateDirs) {
                      try {
                        if (!cand.existsSync()) cand.createSync(recursive: true);
                        final candTarget = File('${cand.path}/$name');
                        raf = await candTarget.open(mode: isResuming ? FileMode.append : FileMode.write);
                        activeTargetFile = candTarget;
                        metaFile = File('${cand.path}/$name.fsmeta');
                        break;
                      } catch (_) {}
                    }
                  }

                  if (raf == null) {
                    FastLogger.error('Failed to open destination file for "$name" — storage permission required', category: 'RECEIVER');
                    socket.write('{"type":"FILE_ERR","id":"$id","reason":"storage_permission_required"}\n');
                    await socket.flush();
                    args.replyPort.send(ReceiverTelemetryMsg(
                      id: id,
                      bytesDone: 0,
                      isDone: false,
                      isError: true,
                    ));
                    continue;
                  }

                  if (isResuming && startChunk > 0) {
                    try {
                      final currentLen = await raf.length();
                      final resumeOffset = startChunk * senderChunkSize;
                      if (currentLen > resumeOffset) {
                        await raf.truncate(resumeOffset);
                      }
                      await raf.setPosition(resumeOffset);
                    } catch (_) {}
                  } else {
                    try {
                      await raf.truncate(0);
                      await raf.setPosition(0);
                    } catch (_) {}
                  }

                  openFiles[id] = raf;
                  fileLastActive[id] = DateTime.now().millisecondsSinceEpoch;
                  discardedFiles.remove(id);
                  fileSizes[id] = size;
                  filePaths[id] = activeTargetFile.path;
                  fileChunkSizes[id] = senderChunkSize;
                  receivedChunks[id] = <int>{
                    for (int i = 0; i < startChunk; i++) i,
                  };
                  contiguousChunks[id] = startChunk;
                  telemetryBytes[id] = startChunk * senderChunkSize;
                  args.replyPort.send(ReceiverOfferMsg(id, name, size, bIndex, bTotal));

                  if (size > senderChunkSize) {
                    try {
                      unawaited(metaFile.writeAsString(jsonEncode({
                        'id': id,
                        'size': size,
                        'chunk_size': senderChunkSize,
                        'contiguous_chunks': startChunk,
                      })));
                    } catch (_) {}
                  }
                }

                socket.write(
                  '{"type":"START_FROM","index":$startChunk,"chunk_size":$senderChunkSize}\n',
                );
                await socket.flush();

                if (size == 0) {
                  await completeFile(id);
                }
              } else if (type == 'CHUNK') {
                final id = h['id'] as String?;
                chunkExpected = (h['size'] as num?)?.toInt() ?? 0;
                if (chunkExpected <= 0) {
                  resetChunkState();
                  continue;
                }
                payloadReceived = 0;
                payloadBuf.clear();
                if (id == null || !openFiles.containsKey(id)) {
                  activeFileId = _kDiscard;
                } else {
                  activeFileId = id;
                  activeChunkIndex = (h['index'] as num?)?.toInt() ?? 0;
                  expectedCrc32 = (h['crc32'] as num?)?.toInt() ?? 0;
                  chunkWriteOffset =
                      activeChunkIndex * (fileChunkSizes[id] ?? args.chunkSize);
                }
              }
            } catch (_) {}
          }
        }
      } finally {
        inProcess = false;
        if (sub != null && !socketDead && sub.isPaused && bufLen <= _kResumeThreshold) {
          sub.resume();
        }
      }
    }

    sub = socket.listen(
      (data) {
        buffer.add(data);
        bufLen += data.length;
        if (activeFileId != null && activeFileId != _kDiscard && !discardedFiles.contains(activeFileId)) {
          fileLastActive[activeFileId!] = DateTime.now().millisecondsSinceEpoch;
        }

        if (bufLen > _kPauseThreshold && !(sub?.isPaused ?? true)) {
          sub?.pause();
        }
        process();
      },
      onDone: () async {
        sub?.cancel();
        if (buffer.isNotEmpty) {
          try { await process(); } catch (_) {}
        }
        try { socket.destroy(); } catch (_) {}
        buffer.clear();
        bufLen = 0;
        socketDead = true;
        resetChunkState();
      },
      onError: (e) {
        sub?.cancel();
        try { socket.destroy(); } catch (_) {}
        buffer.clear();
        bufLen = 0;
        socketDead = true;
        resetChunkState();
      },
    );
  });
}

/// Helper: expected size of chunk [index] of file [id] (last chunk may be short).
int chunkExpectedFor(
  String id,
  int index,
  Map<String, int> fileSizes,
  Map<String, int> fileChunkSizes,
) {
  final total = fileSizes[id] ?? 0;
  final cs = fileChunkSizes[id] ?? (4 * 1024 * 1024);
  final start = index * cs;
  final rem = total - start;
  if (rem <= 0) return 0;
  return rem < cs ? rem : cs;
}
