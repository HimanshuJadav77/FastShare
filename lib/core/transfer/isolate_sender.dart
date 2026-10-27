import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:wifi_ftp/core/utilities/crc32.dart';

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
    this.flushInterval = 1 * 1024 * 1024,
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

  const SenderTelemetry({
    required this.fileId,
    required this.bytesDone,
    required this.speedBps,
    this.isDone = false,
    this.isError = false,
    this.isPaused = false,
  });
}

List<int> _buildChunkHeader(String fileId, int index, int size, int crc32, String token) {
  final json = '{"type":"CHUNK","id":"$fileId","index":$index,"size":$size,"crc32":$crc32,"token":"$token"}\n';
  return json.codeUnits;
}

void _log(String msg) {
  // Debug logging for sender flow
  // print('[SENDER] $msg');
}

class _SocketFlowControl {
  final Socket socket;

  _SocketFlowControl(this.socket);

  Future<void> write(List<int> data) async {
    socket.add(data);
    // NOTE: no per-write flush here. The sender loop performs a REAL
    // socket.flush() every `flushInterval` bytes, which both applies
    // TCP backpressure and keeps memory bounded on multi-GB files.
  }

  Future<void> flush() async {
    try { await socket.flush(); } catch (_) {}
  }
}

@pragma('vm:entry-point')
Future<void> isolateSenderEntry(SenderIsolateArgs args) async {
  final cmdPort = ReceivePort();
  args.replyPort.send(cmdPort.sendPort);

  bool isPaused = false;
  bool isCancelled = false;

  cmdPort.listen((msg) {
    if (msg == SenderCmd.pause) isPaused = true;
    if (msg == SenderCmd.resume) isPaused = false;
    if (msg == SenderCmd.cancel) {
      isCancelled = true;
      cmdPort.close();
      Isolate.current.kill(priority: Isolate.immediate);
    }
  });

  int bytesDone = 0;

  void sendError() {
    args.replyPort.send(SenderTelemetry(
      fileId: args.fileId, bytesDone: bytesDone, speedBps: 0, isError: true,
    ));
    cmdPort.close();
    Isolate.current.kill(priority: Isolate.immediate);
  }

  // ── 1. Handshake on primary socket ──
  Socket controlSocket;
  try {
    controlSocket = await Socket.connect(
      args.peerIp, args.dataPort,
      timeout: const Duration(seconds: 5),
    );
    controlSocket.setOption(SocketOption.tcpNoDelay, true);
    controlSocket.done.catchError((_) {});
  } catch (_) { sendError(); return; }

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
  } catch (_) {
    sendError();
    return;
  }

  // ── 2. Wait for START_FROM ──
  int startIndex = args.resumeFromChunk;
  try {
    final completer = Completer<int>();
    final lineBuf = StringBuffer();
    final sub = controlSocket.listen((data) {
      lineBuf.write(String.fromCharCodes(data));
      final s = lineBuf.toString();
      final nl = s.indexOf('\n');
      if (nl != -1 && !completer.isCompleted) {
        try {
          final json = jsonDecode(s.substring(0, nl)) as Map<String, dynamic>;
          if (json['type'] == 'START_FROM') {
            completer.complete((json['index'] as num).toInt());
          }
        } catch (_) {}
      }
    });
    // Increase timeout to 30 seconds for slow storage/file creation
    startIndex = await completer.future.timeout(const Duration(seconds: 30));
    await sub.cancel();
    _log('Received START_FROM at index $startIndex');
  } catch (e) {
    _log('START_FROM timeout/error: $e');
    sendError();
    try { controlSocket.destroy(); } catch (_) {}
    return;
  }

  // ── 3. Open parallel data sockets with flow control ──
  final socketControllers = <_SocketFlowControl>[];
  final sockets = <Socket>[controlSocket];
  socketControllers.add(_SocketFlowControl(controlSocket));

  for (int i = 1; i < args.parallelStreams; i++) {
    try {
      final s = await Socket.connect(
        args.peerIp, args.dataPort,
        timeout: const Duration(seconds: 3),
      );
      s.setOption(SocketOption.tcpNoDelay, true);
      s.done.catchError((_) {});
      sockets.add(s);
      socketControllers.add(_SocketFlowControl(s));
    } catch (_) {}
  }

  // ── 4. Open file ──
  RandomAccessFile raf;
  try {
    raf = await File(args.filePath).open(mode: FileMode.read);
    if (startIndex > 0) await raf.setPosition(startIndex * args.chunkSize);
  } catch (_) {
    sendError();
    for (final s in sockets) { try { s.destroy(); } catch (_) {} }
    return;
  }

  int chunkIndex = startIndex;
  bytesDone = startIndex * args.chunkSize;
  int socketIdx = 0;

  // Use adaptive flush interval
  final flushEveryBytes = args.flushInterval;
  int bytesSinceFlush = 0;
  final window = <(int, int)>[];
  int lastTelemetryMs = 0;

  while (chunkIndex < totalChunks && !isCancelled) {
    if (isPaused) {
      await Future.delayed(const Duration(milliseconds: 50));
      continue;
    }

    final remaining = args.fileSize - bytesDone;
    final currentSize = remaining < args.chunkSize ? remaining : args.chunkSize;

    // ── Seek explicitly before every read ──
    // raf.read() advances the cursor, so if a previous write attempt failed
    // we must NOT assume the cursor is still aligned with chunkIndex.
    try {
      await raf.setPosition(chunkIndex * args.chunkSize);
    } catch (_) {
      sendError(); for (final s in sockets) { try { s.destroy(); } catch (_) {} } await raf.close(); return;
    }
    final chunkData = await raf.read(currentSize);
    if (chunkData.length != currentSize) {
      // Short read (e.g., file changed on disk) — abort rather than corrupt.
      sendError(); for (final s in sockets) { try { s.destroy(); } catch (_) {} } await raf.close(); return;
    }

    // Compute CRC32 synchronously in this background isolate
    final crc32Value = Crc32.compute(chunkData);

    // Try sockets in turn until the chunk is accepted. Never skip a chunk,
    // and never advance past it until it was actually written somewhere.
    bool chunkSent = false;
    while (!chunkSent && sockets.isNotEmpty) {
      final idx = socketIdx % sockets.length;
      final controller = socketControllers[idx];

      try {
        // Build a single buffer: header + payload, then write once so the
        // header can never be split from its payload by a TCP boundary.
        final header = _buildChunkHeader(args.fileId, chunkIndex, chunkData.length, crc32Value, args.sessionToken);
        final combined = Uint8List(header.length + chunkData.length)
          ..setRange(0, header.length, header)
          ..setRange(header.length, header.length + chunkData.length, chunkData);
        await controller.write(combined);
        chunkSent = true;
        socketIdx = idx + 1;
      } catch (_) {
        // Socket is dead — retire it and retry the SAME chunk on the next one.
        sockets.removeAt(idx);
        socketControllers.removeAt(idx);
        // clamp socketIdx into the (shrunken) range for the next attempt
        if (sockets.isNotEmpty) socketIdx = socketIdx % sockets.length;
      }
    }

    if (!chunkSent) {
      // Every socket failed — the chunk was never transmitted. Abort cleanly
      // instead of silently declaring the file "done" with a hole in it.
      sendError(); for (final s in sockets) { try { s.destroy(); } catch (_) {} } await raf.close(); return;
    }

    bytesDone += chunkData.length;
    bytesSinceFlush += chunkData.length;
    chunkIndex++;

    // ── REAL periodic flush ──
    // Applies TCP backpressure, keeps memory bounded, and (unlike the old
    // no-op drain()) actually pushes buffered bytes onto the wire.
    if (bytesSinceFlush >= flushEveryBytes) {
      for (final c in socketControllers) {
        await c.flush();
      }
      bytesSinceFlush = 0;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - lastTelemetryMs >= 300) {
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
        fileId: args.fileId, bytesDone: bytesDone, speedBps: speedBps,
      ));
      lastTelemetryMs = nowMs;
    }
  }

  // Final real flush of every socket, then close all data sockets but KEEP
  // the control socket open so the receiver can send its completion ACK.
  // (Compare by identity — the control socket may no longer be sockets[0]
  // if dead sockets were removed from the list during the retry loop.)
  for (final s in List<Socket>.from(sockets)) {
    if (identical(s, controlSocket)) continue;
    try { await s.flush(); } catch (_) {}
    try { await s.close(); } catch (_) {}
  }
  try { await controlSocket.flush(); } catch (_) {}
  await raf.close();

  bool ackOk = false;
  if (!isCancelled) {
    // ── Wait for the receiver's FILE_ACK ──
    // The receiver verifies total bytes written == declared size and only
    // then replies {"type":"FILE_ACK","id":...,"ok":true/false}. The sender
    // must never declare success without this confirmation.
    try {
      final ackCompleter = Completer<bool>();
      final lineBuf = StringBuffer();
      final ackSub = controlSocket.listen((data) {
        lineBuf.write(String.fromCharCodes(data));
        final s = lineBuf.toString();
        var nl = s.indexOf('\n');
        while (nl != -1 && !ackCompleter.isCompleted) {
          final line = s.substring(0, nl);
          try {
            final json = jsonDecode(line) as Map<String, dynamic>;
            if (json['type'] == 'FILE_ACK' && json['id'] == args.fileId) {
              ackCompleter.complete(json['ok'] == true);
            }
          } catch (_) {}
          lineBuf.clear();
          nl = -1;
        }
      });
      // Generous timeout: receiver still has to flush/close a huge file.
      ackOk = await ackCompleter.future.timeout(
        const Duration(seconds: 60),
        onTimeout: () => false,
      );
      await ackSub.cancel();
    } catch (_) {
      ackOk = false;
    }
  }
  try { controlSocket.destroy(); } catch (_) {}

  if (!isCancelled) {
    if (ackOk) {
      args.replyPort.send(SenderTelemetry(
        fileId: args.fileId,
        bytesDone: args.fileSize,
        speedBps: 0,
        isDone: true,
      ));
    } else {
      sendError();
      return;
    }
  }
  cmdPort.close();
}

/// CRC32 worker isolate - computes CRC32 off the main isolate thread
@pragma('vm:entry-point')
void _crcWorker(SendPort replyPort) {
  final port = ReceivePort();
  replyPort.send(port.sendPort);

  port.listen((msg) {
    if (msg is Map && msg['exit'] == true) {
      port.close();
      Isolate.current.kill(priority: Isolate.immediate);
      return;
    }
    if (msg is Map && msg['data'] is List<int>) {
      final data = msg['data'] as List<int>;
      final reply = msg['reply'] as SendPort;
      final crc32Value = Crc32.compute(data);
      reply.send({'crc32': crc32Value});
    }
  });
}