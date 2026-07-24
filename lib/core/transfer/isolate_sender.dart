import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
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

  // ── 1. Handshake on primary socket (instant start, no pre-transfer file scan) ──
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
    startIndex = await completer.future.timeout(const Duration(seconds: 10));
    await sub.cancel();
  } catch (_) {
    sendError();
    try { controlSocket.destroy(); } catch (_) {}
    return;
  }

  // ── 3. Open parallel data sockets ──
  final sockets = <Socket>[controlSocket];
  for (int i = 1; i < args.parallelStreams; i++) {
    try {
      final s = await Socket.connect(
        args.peerIp, args.dataPort,
        timeout: const Duration(seconds: 3),
      );
      s.setOption(SocketOption.tcpNoDelay, true);
      s.done.catchError((_) {});
      sockets.add(s);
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

  const flushEveryBytes = 16 * 1024 * 1024; // Flush socket every 16 MB
  int bytesSinceFlush = 0;

  final window = <(int, int)>[];
  int lastTelemetryMs = 0;

  while (chunkIndex < totalChunks && !isCancelled) {
    if (isPaused) {
      await Future.delayed(const Duration(milliseconds: 100));
      continue;
    }

    final remaining = args.fileSize - bytesDone;
    final currentSize = remaining < args.chunkSize ? remaining : args.chunkSize;
    final chunkData = await raf.read(currentSize);

    // Compute hardware CRC32 checksum for chunk payload in real time
    final crc32Value = Crc32.compute(chunkData);

    final socket = sockets[socketIdx % sockets.length];
    try {
      socket.add(_buildChunkHeader(args.fileId, chunkIndex, chunkData.length, crc32Value, args.sessionToken));
      socket.add(chunkData);
    } catch (_) {
      sockets.remove(socket);
      if (sockets.isEmpty) { sendError(); break; }
      continue;
    }

    bytesDone += chunkData.length;
    bytesSinceFlush += chunkData.length;
    chunkIndex++;
    socketIdx++;

    if (bytesSinceFlush >= flushEveryBytes) {
      try { await socket.flush(); } catch (_) {}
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

  for (final s in sockets) {
    try { await s.flush(); } catch (_) {}
    try { await s.close(); } catch (_) {}
  }
  await raf.close();

  if (!isCancelled) {
    args.replyPort.send(SenderTelemetry(
      fileId: args.fileId,
      bytesDone: args.fileSize,
      speedBps: 0,
      isDone: true,
    ));
  }
  cmdPort.close();
}
