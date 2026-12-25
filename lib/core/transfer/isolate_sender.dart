import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:fastshare/core/utilities/crc32.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';

class SenderCmd {
  static const String pause = 'PAUSE';
  static const String resume = 'RESUME';
  static const String cancel = 'CANCEL';
}

class SenderIsolateArgs {
  final SendPort replyPort;
  final String peerIp;
  final int dataPort;
  final String fileId;
  final String fileName;
  final String filePath;
  final int fileSize;
  final int chunkSize;
  final int parallelStreams;
  final int flushInterval;
  final int resumeFromChunk;
  final int batchIndex;
  final int batchTotal;
  final String sessionToken;

  const SenderIsolateArgs({
    required this.replyPort,
    required this.peerIp,
    required this.dataPort,
    required this.fileId,
    required this.fileName,
    required this.filePath,
    required this.fileSize,
    required this.chunkSize,
    required this.parallelStreams,
    this.flushInterval = 16 * 1024 * 1024,
    this.resumeFromChunk = 0,
    this.batchIndex = 1,
    this.batchTotal = 1,
    this.sessionToken = '',
  });
}

class SenderTelemetry {
  final String fileId;
  final int bytesDone;
  final double speedBps;
  final bool isDone;
  final bool isError;
  final bool isPaused;
  final String phase;

  const SenderTelemetry({
    required this.fileId,
    required this.bytesDone,
    required this.speedBps,
    this.isDone = false,
    this.isError = false,
    this.isPaused = false,
    this.phase = 'transferring',
  });
}

List<int> _buildChunkHeader(String fileId, int index, int size, int crc32, String token) {
  final json = jsonEncode({
    'type': 'CHUNK',
    'id': fileId,
    'index': index,
    'size': size,
    'crc32': crc32,
    'token': token,
  });
  return utf8.encode('$json\n');
}

class _SocketFlowControl {
  final Socket socket;
  bool isDead = false;

  _SocketFlowControl(this.socket) {
    socket.done.catchError((_) {
      isDead = true;
    });
  }

  void write(List<int> data) {
    if (isDead) throw const SocketException('Socket is dead');
    socket.add(data);
  }

  Future<void> flush() async {
    if (isDead) throw const SocketException('Socket is dead');
    await socket.flush();
  }
}

@pragma('vm:entry-point')
Future<void> isolateSenderEntry(SenderIsolateArgs args) async {
  final cmdPort = ReceivePort();
  args.replyPort.send(cmdPort.sendPort);

  bool isPaused = false;
  bool isCancelled = false;

  final sockets = <Socket>[];
  RandomAccessFile? raf;
  int bytesDone = 0;

  cmdPort.listen((msg) {
    if (msg == SenderCmd.pause) {
      isPaused = true;
      args.replyPort.send(SenderTelemetry(
        fileId: args.fileId,
        bytesDone: bytesDone,
        speedBps: 0,
        isPaused: true,
      ));
    }
    if (msg == SenderCmd.resume) {
      isPaused = false;
      args.replyPort.send(SenderTelemetry(
        fileId: args.fileId,
        bytesDone: bytesDone,
        speedBps: 0,
        isPaused: false,
      ));
    }
    if (msg == SenderCmd.cancel) {
      isCancelled = true;
      for (final s in List<Socket>.from(sockets)) {
        try { s.destroy(); } catch (_) {}
      }
      try { raf?.closeSync(); } catch (_) {}
      cmdPort.close();
      Isolate.current.kill(priority: Isolate.immediate);
    }
  });

  void sendError([String? reason]) {
    if (isCancelled) return;
    isCancelled = true;
    FastLogger.error('Sender error for "${args.fileName}": ${reason ?? "unknown"}', category: 'SENDER');
    for (final s in List<Socket>.from(sockets)) {
      try { s.destroy(); } catch (_) {}
    }
    try { raf?.closeSync(); } catch (_) {}
    raf = null;
    args.replyPort.send(SenderTelemetry(
      fileId: args.fileId, bytesDone: bytesDone, speedBps: 0, isError: true,
    ));
    cmdPort.close();
  }

  // ── 1. Handshake on primary socket ──
  Socket controlSocket;
  try {
    controlSocket = await Socket.connect(
      args.peerIp, args.dataPort,
      timeout: const Duration(seconds: 8),
    );
    controlSocket.setOption(SocketOption.tcpNoDelay, true);
    controlSocket.done.catchError((_) {});
  } catch (e) {
    sendError('Socket.connect to ${args.peerIp}:${args.dataPort} failed: $e');
    return;
  }

  final startFromCompleter = Completer<int>();
  final ackCompleter = Completer<bool>();
  final ctrlLineBuf = StringBuffer();

  final controlSub = controlSocket.listen(
    (data) {
      ctrlLineBuf.write(utf8.decode(data, allowMalformed: true));
      var s = ctrlLineBuf.toString();
      var nl = s.indexOf('\n');
      while (nl != -1) {
        final line = s.substring(0, nl).trim();
        if (line.isNotEmpty) {
          try {
            final json = jsonDecode(line) as Map<String, dynamic>;
            final type = json['type'] as String?;
            if (type == 'START_FROM' && !startFromCompleter.isCompleted) {
              startFromCompleter.complete((json['index'] as num).toInt());
            } else if (type == 'FILE_ACK' && json['id'] == args.fileId && !ackCompleter.isCompleted) {
              ackCompleter.complete(json['ok'] == true);
            } else if (type == 'FILE_ERR' && json['id'] == args.fileId) {
              if (!startFromCompleter.isCompleted) startFromCompleter.completeError('Receiver file error: ${json['reason']}');
              if (!ackCompleter.isCompleted) ackCompleter.complete(false);
            }
          } catch (_) {}
        }
        s = s.substring(nl + 1);
        nl = s.indexOf('\n');
      }
      ctrlLineBuf.clear();
      ctrlLineBuf.write(s);
    },
    onError: (e) {
      if (!startFromCompleter.isCompleted) startFromCompleter.completeError(e);
      if (!ackCompleter.isCompleted) ackCompleter.complete(false);
    },
    onDone: () {
      if (!startFromCompleter.isCompleted) startFromCompleter.completeError('Socket closed');
      if (!ackCompleter.isCompleted) ackCompleter.complete(false);
    },
    cancelOnError: false,
  );

  final totalChunks = (args.fileSize / args.chunkSize).ceil();

  try {
    controlSocket.write(
      '${jsonEncode({
        'type': 'OFFER_FILE',
        'id': args.fileId,
        'name': args.fileName,
        'size': args.fileSize,
        'chunks': totalChunks,
        'chunk_size': args.chunkSize,
        'batch_index': args.batchIndex,
        'batch_total': args.batchTotal,
        'token': args.sessionToken,
      })}\n',
    );
    await controlSocket.flush();
  } catch (e) {
    await controlSub.cancel();
    sendError('Writing OFFER_FILE to controlSocket failed: $e');
    return;
  }

  // ── 2. Wait for START_FROM ──
  int startIndex = args.resumeFromChunk;
  try {
    startIndex = await startFromCompleter.future.timeout(const Duration(seconds: 30));
    FastLogger.info('Received START_FROM at index $startIndex for ${args.fileName}', category: 'SENDER');
  } catch (e) {
    await controlSub.cancel();
    sendError('Waiting for START_FROM timed out or failed: $e');
    try { controlSocket.destroy(); } catch (_) {}
    return;
  }

  // ── 3. Open parallel data sockets ONLY for multi-chunk files ──
  // For single-chunk files (e.g. thousands of photos), reusing the primary socket
  // avoids thousands of wasted TCP connections and ephemeral port/TIME_WAIT exhaustion.
  final socketControllers = <_SocketFlowControl>[];
  sockets.add(controlSocket);
  socketControllers.add(_SocketFlowControl(controlSocket));

  final streamsToOpen = totalChunks > 1
      ? (args.parallelStreams < totalChunks ? args.parallelStreams : totalChunks)
      : 1;
  for (int i = 1; i < streamsToOpen; i++) {
    try {
      final s = await Socket.connect(
        args.peerIp, args.dataPort,
        timeout: const Duration(seconds: 4),
      );
      s.setOption(SocketOption.tcpNoDelay, true);
      s.done.catchError((_) {});
      sockets.add(s);
      socketControllers.add(_SocketFlowControl(s));
    } catch (_) {}
  }

  // ── 4. Open file ──
  RandomAccessFile? fileRaf;
  if (args.fileSize > 0) {
    try {
      fileRaf = await File(args.filePath).open(mode: FileMode.read);
      raf = fileRaf;
      if (startIndex > 0) await fileRaf.setPosition(startIndex * args.chunkSize);
    } catch (e) {
      sendError('Opening source file failed for "${args.filePath}": $e');
      return;
    }
  }

  int chunkIndex = startIndex;
  bytesDone = startIndex * args.chunkSize;
  int socketIdx = 0;

  // Dynamic flush window: adapts to live router/hotspot throughput so weak links
  // flush smoothly every chunk (no bufferbloat/overload) while fast links batch
  // writes up to args.flushInterval for maximum throughput.
  int flushEveryBytes = args.flushInterval;
  int bytesSinceFlush = 0;
  final window = <(int, int)>[];
  int lastTelemetryMs = 0;

  while (chunkIndex < totalChunks && !isCancelled && fileRaf != null) {
    if (isPaused) {
      await Future.delayed(const Duration(milliseconds: 50));
      continue;
    }

    final remaining = args.fileSize - bytesDone;
    final currentSize = remaining < args.chunkSize ? remaining : args.chunkSize;

    final chunkData = await fileRaf.read(currentSize);
    if (chunkData.length != currentSize) {
      sendError('Short read: read ${chunkData.length} B, expected $currentSize B');
      return;
    }

    final crc32Value = Crc32.compute(chunkData);

    bool chunkSent = false;
    while (!chunkSent && sockets.isNotEmpty) {
      final idx = socketIdx % sockets.length;
      final controller = socketControllers[idx];

      if (controller.isDead) {
        sockets.removeAt(idx);
        socketControllers.removeAt(idx);
        if (sockets.isNotEmpty) socketIdx = socketIdx % sockets.length;
        continue;
      }

      try {
        final header = _buildChunkHeader(args.fileId, chunkIndex, chunkData.length, crc32Value, args.sessionToken);
        controller.write(header);
        controller.write(chunkData);
        chunkSent = true;
        socketIdx = (idx + 1) % sockets.length;
      } catch (_) {
        controller.isDead = true;
        try { controller.socket.destroy(); } catch (_) {}
        sockets.removeAt(idx);
        socketControllers.removeAt(idx);
        if (sockets.isNotEmpty) socketIdx = socketIdx % sockets.length;
      }
    }

    if (!chunkSent || sockets.isEmpty) {
      sendError('All data sockets failed sending chunk $chunkIndex');
      return;
    }

    bytesDone += chunkData.length;
    bytesSinceFlush += chunkData.length;
    chunkIndex++;

    // Bounded adaptive flush: pushes bytes onto the wire and tunes flush size
    // to actual router/hotspot capacity to prevent queue overload/stalls.
    if (bytesSinceFlush >= flushEveryBytes) {
      final flushStartMs = DateTime.now().millisecondsSinceEpoch;
      final flushFutures = <Future<void>>[];
      for (final c in List<_SocketFlowControl>.from(socketControllers)) {
        if (!c.isDead) {
          flushFutures.add(
            c.flush().timeout(const Duration(seconds: 30)).catchError((e) {
              c.isDead = true;
              try { c.socket.destroy(); } catch (_) {}
            }),
          );
        }
      }
      await Future.wait(flushFutures);

      final flushElapsedMs = DateTime.now().millisecondsSinceEpoch - flushStartMs;
      if (flushElapsedMs > 0) {
        final flushBps = bytesSinceFlush * 1000.0 / flushElapsedMs;
        final flushMbps = flushBps / (1024 * 1024);
        if (flushMbps < 10.0) {
          // Router/hotspot queue congested: flush every chunk smoothly
          flushEveryBytes = args.chunkSize;
        } else if (flushMbps >= 25.0) {
          // Healthy fast router: ramp up toward configured ceiling
          final stepped = flushEveryBytes + args.chunkSize;
          flushEveryBytes = stepped < args.flushInterval ? stepped : args.flushInterval;
        }
      }

      for (int cIdx = socketControllers.length - 1; cIdx >= 0; cIdx--) {
        if (socketControllers[cIdx].isDead) {
          socketControllers.removeAt(cIdx);
          sockets.removeAt(cIdx);
        }
      }
      if (sockets.isNotEmpty) socketIdx = socketIdx % sockets.length;

      if (sockets.isEmpty) {
        sendError('All data sockets died during flush at chunk $chunkIndex');
        return;
      }
      bytesSinceFlush = 0;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - lastTelemetryMs >= 250) {
      window.add((nowMs, bytesDone));
      final cutoff = nowMs - 2000;
      while (window.isNotEmpty && window.first.$1 < cutoff) {
        window.removeAt(0);
      }
      double speedBps = 0;
      if (window.length >= 2) {
        final dBytes = window.last.$2 - window.first.$2;
        final dMs = window.last.$1 - window.first.$1;
        if (dMs > 0) speedBps = dBytes * 1000 / dMs;
      }
      args.replyPort.send(SenderTelemetry(
        fileId: args.fileId,
        bytesDone: bytesDone,
        speedBps: speedBps,
        phase: 'transferring',
      ));
      lastTelemetryMs = nowMs;
    }
  }

  // Final flush of active data sockets
  final finalFlushes = socketControllers.map(
    (c) => c.flush().timeout(const Duration(seconds: 30)).catchError((_) {}),
  );
  await Future.wait(finalFlushes);
  if (fileRaf != null) {
    try { await fileRaf.close(); } catch (_) {}
    raf = null;
  }

  // Acknowledging phase: wait for receiver to verify file integrity on disk
  args.replyPort.send(SenderTelemetry(
    fileId: args.fileId,
    bytesDone: args.fileSize > 0 ? (args.fileSize - 1) : 0,
    speedBps: 0,
    phase: 'acknowledging',
  ));

  bool ackOk = false;
  if (!isCancelled) {
    // Wait for the receiver's FILE_ACK on the persistent control listener
    final ackTimeoutSec = (60 + (args.fileSize ~/ (20 * 1024 * 1024))).clamp(60, 300);
    try {
      ackOk = await ackCompleter.future.timeout(
        Duration(seconds: ackTimeoutSec),
        onTimeout: () => false,
      );
    } catch (_) {
      ackOk = false;
    }
    await controlSub.cancel();
  }

  for (final s in List<Socket>.from(sockets)) {
    try { s.destroy(); } catch (_) {}
  }

  if (!isCancelled) {
    if (ackOk) {
      args.replyPort.send(SenderTelemetry(
        fileId: args.fileId,
        bytesDone: args.fileSize,
        speedBps: 0,
        isDone: true,
      ));
    } else {
      sendError('FILE_ACK timed out or rejected by receiver');
      return;
    }
  }
  cmdPort.close();
}
