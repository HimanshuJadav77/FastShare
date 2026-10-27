import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:wifi_ftp/core/utilities/crc32.dart';
import 'package:wifi_ftp/core/security/input_validator.dart';

class ReceiverCmd {
  static const String stop = 'STOP';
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

  const ReceiverIsolateArgs({
    required this.replyPort,
    required this.dataPort,
    required this.saveDirectory,
    required this.autoResumeEnabled,
    required this.chunkSize,
    this.sessionToken = '',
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
/// The pause threshold MUST be larger than the biggest possible chunk
/// (16 MB from AdaptiveTransferConfig) plus one full chunk of head-room,
/// otherwise a single chunk can never complete while paused -> deadlock.
const int _kPauseThreshold = 48 * 1024 * 1024;  // 48 MB
const int _kResumeThreshold = 8 * 1024 * 1024;   //  8 MB

/// Sentinel activeFileId meaning "consume the payload but throw it away"
/// (chunk received for a file that was already failed or is unknown).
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
    server = await ServerSocket.bind(InternetAddress.anyIPv4, args.dataPort);
  } catch (e) {
    args.replyPort.send('ERROR: $e');
    return;
  }

  final openFiles = <String, RandomAccessFile>{};
  final fileSizes = <String, int>{};
  final filePaths = <String, String>{};
  final fileChunkSizes = <String, int>{};

  // Per-file SERIALIZED write chain. Guarantees the setPosition()+writeFrom()
  // pair for one chunk can never interleave with another chunk of the SAME
  // file arriving on a different parallel socket (the main corruption bug).
  final writeChains = <String, Future<void>>{};

  // Socket that carried the OFFER_FILE for each fileId — this is the control
  // channel the sender listens on for the final FILE_ACK.
  final controlSockets = <String, Socket>{};

  // Indexes of chunks already written, per file — makes retransmitted chunks
  // idempotent instead of double-counting bytes.
  final receivedChunks = <String, Set<int>>{};

  final telemetryBytes = <String, int>{};
  final telemetryWindow = <String, List<(int, int)>>{};
  final telemetryLastMs = <String, int>{};

  Future<void> failFile(String id, {String reason = 'error'}) async {
    final raf = openFiles.remove(id);
    if (raf != null) {
      await (writeChains[id] ?? Future.value());
      try { await raf.close(); } catch (_) {}
    }
    writeChains.remove(id);
    fileSizes.remove(id);
    filePaths.remove(id);
    fileChunkSizes.remove(id);
    receivedChunks.remove(id);
    // Snapshot before cleanup so the error telemetry still carries progress.
    final bytesSoFar = telemetryBytes.remove(id) ?? 0;
    telemetryWindow.remove(id);
    telemetryLastMs.remove(id);

    args.replyPort.send(ReceiverTelemetryMsg(
      id: id, bytesDone: bytesSoFar, isError: true,
    ));

    // Tell the sender immediately so it can abort+retry instead of timing out.
    final ctrl = controlSockets.remove(id);
    if (ctrl != null) {
      try {
        ctrl.write('{"type":"FILE_ACK","id":"$id","ok":false,"reason":"$reason"}\n');
        await ctrl.flush();
      } catch (_) {}
    }
  }

  Future<void> completeFile(String id) async {
    final raf = openFiles.remove(id);
    if (raf == null) return;

    // Drain ALL pending writes for this file before flushing/closing.
    await (writeChains[id] ?? Future.value());
    writeChains.remove(id);

    try { await raf.flush(); } catch (_) {}
    try { await raf.close(); } catch (_) {}

    int totalBytes = telemetryBytes.remove(id) ?? 0;
    final declaredSize = fileSizes.remove(id) ?? 0;
    filePaths.remove(id);
    fileChunkSizes.remove(id);
    receivedChunks.remove(id);
    telemetryWindow.remove(id);
    telemetryLastMs.remove(id);

    // Final integrity decision: bytes on disk MUST equal the declared size.
    final ok = totalBytes == declaredSize;
    if (!ok) {
      await failFile(id, reason: 'size_mismatch:$totalBytes/$declaredSize');
      return;
    }

    // Acknowledge to the sender on the control socket.
    final ctrl = controlSockets.remove(id);
    if (ctrl != null) {
      try {
        ctrl.write('{"type":"FILE_ACK","id":"$id","ok":true}\n');
        await ctrl.flush();
      } catch (_) {}
    }

    args.replyPort.send(ReceiverTelemetryMsg(
      id: id, bytesDone: totalBytes, isDone: true,
    ));
  }

  cmdPort.listen((msg) async {
    if (msg == ReceiverCmd.stop) {
      server?.close();
      for (final f in openFiles.values) {
        try { f.closeSync(); } catch (_) {}
      }
      cmdPort.close();
    } else if (msg is ReceiverUpdateConfigMsg) {
      saveDir = msg.saveDirectory;
      autoResume = msg.autoResumeEnabled;
      expectedSessionToken = msg.sessionToken;
    }
  });

  server.listen((Socket socket) {
    socket.setOption(SocketOption.tcpNoDelay, true);
    socket.done.catchError((_) {});

    final buffer = <Uint8List>[];
    int bufLen = 0;

    // Per-SOCKET parse state. Each CHUNK header + its payload always travel
    // together on one socket (the sender writes them atomically), so keeping
    // this per-socket is both correct and race-free. Writes are position-based
    // and serialized per FILE, so parallel sockets cannot corrupt each other.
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
      // Chain this write AFTER every prior write of the same file so the
      // setPosition/writeFrom pair is atomic with respect to other sockets.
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
          if (activeFileId != null && chunkExpected > 0) {
            // ── Consuming chunk PAYLOAD bytes ──
            final data = buffer.first;
            final remaining = chunkExpected - payloadReceived;
            final take = data.length <= remaining ? data.length : remaining;

            payloadBuf.add(data.sublist(0, take));
            payloadReceived += take;

            if (data.length <= remaining) {
              buffer.removeAt(0);
              bufLen -= data.length;
            } else {
              buffer[0] = data.sublist(take);
              bufLen -= take;
            }

              if (payloadReceived >= chunkExpected) {
              final payload = payloadBuf.takeBytes();
              payloadBuf.clear();

              final thisId = activeFileId!;
              final thisIndex = activeChunkIndex;
              final writeOffset = chunkWriteOffset;
              final expectedCrc = expectedCrc32;
              final declaredSize = chunkExpected;

              // ── Integrity gate (MANDATORY) ──
              // 1) payload length must equal the declared size
              // 2) a CRC must be present (non-zero sentinel from sender)
              // 3) CRC must match
              if (thisId == _kDiscard) {
                // Payload of a chunk for an unknown/already-closed file —
                // consumed from the byte stream and dropped. No CRC wasted on it.
                resetChunkState();
                continue;
              }

              final computedCrc = Crc32.compute(payload);

              final raf = openFiles[thisId];
              if (raf == null) {
                // File already failed/closed — drop the chunk silently.
                resetChunkState();
                continue;
              }

              // ── Integrity gate (MANDATORY) ──
              // 1) declared size must match the expected size for this index
              // 2) a CRC must be present (zero = missing -> fail closed)
              // 3) CRC must match the received payload
              final crcOk = expectedCrc != 0 && computedCrc == expectedCrc;
              final lengthOk = payload.length == declaredSize &&
                  payload.length == chunkExpectedFor(thisId, thisIndex, fileSizes, fileChunkSizes);

              if (!lengthOk || !crcOk) {
                resetChunkState();
                await failFile(thisId, reason: crcOk ? 'bad_length' : 'crc_mismatch');
                continue;
              }

              // CRC verified — enqueue the positioned write (serialized).
              try {
                await enqueueVerifiedWrite(thisId, raf, writeOffset, payload);
              } catch (_) {
                resetChunkState();
                await failFile(thisId, reason: 'disk_write');
                continue;
              }

              // Idempotent accounting: a retransmitted chunk does not count twice.
              final indexes = receivedChunks.putIfAbsent(thisId, () => <int>{});
              if (indexes.add(thisIndex)) {
                telemetryBytes[thisId] = (telemetryBytes[thisId] ?? 0) + payload.length;
              }
              final bytesDone = telemetryBytes[thisId]!;
              final totalSize = fileSizes[thisId] ?? 0;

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

                if (nowMs - lastMs >= 300) {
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

              // Resume reading if buffer drained below the low-water mark.
              if (sub != null && sub.isPaused && bufLen <= _kResumeThreshold) {
                sub.resume();
              }
            }
          } else {
            // ── Parsing a HEADER line (terminated by '\n') ──
            int nl = -1;
            int acc = 0;
            for (final chunk in buffer) {
              final idx = chunk.indexOf(10);
              if (idx != -1) { nl = acc + idx; break; }
              acc += chunk.length;
            }
            if (nl == -1) break; // incomplete header — wait for more bytes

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
              if (buffer.first.length <= toConsume) {
                toConsume -= buffer.first.length;
                bufLen -= buffer.first.length;
                buffer.removeAt(0);
              } else {
                buffer[0] = buffer.first.sublist(toConsume);
                bufLen -= toConsume;
                toConsume = 0;
              }
            }

            try {
              final rawJson = String.fromCharCodes(hBytes);

              final validated = InputValidator.validateControlMessage(rawJson);
              if (validated == null) continue;

              final h = validated;
              final type = h['type'] as String?;
              final incomingToken = h['token'] as String? ?? '';

              if (expectedSessionToken.isNotEmpty &&
                  (incomingToken.isEmpty || incomingToken != expectedSessionToken)) {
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

                // The socket carrying OFFER_FILE is the sender's control
                // socket — remember it so we can send FILE_ACK back on it.
                controlSockets[id] = socket;

                final dir = Directory(saveDir);
                if (!dir.existsSync()) dir.createSync(recursive: true);

                String name = InputValidator.sanitizeFileName(originalName);
                File file = File('${dir.path}/$name');
                bool isResuming = false;
                int startChunk = 0;

                if (file.existsSync() && autoResume && size > 0) {
                  final existingLen = file.lengthSync();
                  // SAFETY: only resume from points that align exactly with the
                  // negotiated chunk grid. A partial file written under a
                  // different chunk size (e.g. adaptive config changed between
                  // attempts) would otherwise be misaligned -> corruption.
                  final aligned = existingLen % senderChunkSize == 0;
                  startChunk = existingLen ~/ senderChunkSize;
                  if (aligned && startChunk * senderChunkSize < size && existingLen > 0) {
                    isResuming = true;
                  } else {
                    startChunk = 0;
                  }
                }

                if (!isResuming && file.existsSync()) {
                  int counter = 1;
                  final ext = p.extension(originalName);
                  final nameWithoutExt = p.basenameWithoutExtension(originalName);
                  while (file.existsSync()) {
                    name = '$nameWithoutExt ($counter)$ext';
                    file = File('${dir.path}/$name');
                    counter++;
                  }
                }

                if (!openFiles.containsKey(id)) {
                  final raf = await file.open(
                    mode: isResuming ? FileMode.writeOnly : FileMode.write,
                  );
                  if (isResuming) {
                    try { await raf.truncate(startChunk * senderChunkSize); } catch (_) {}
                  }
                  openFiles[id] = raf;
                  fileSizes[id] = size;
                  filePaths[id] = file.path;
                  fileChunkSizes[id] = senderChunkSize;
                  receivedChunks[id] = <int>{
                    for (int i = 0; i < startChunk; i++) i,
                  };
                  telemetryBytes[id] = startChunk * senderChunkSize;
                  args.replyPort.send(ReceiverOfferMsg(id, name, size, bIndex, bTotal));
                }

                socket.write(
                  '{"type":"START_FROM","index":$startChunk,"chunk_size":$senderChunkSize}\n',
                );
                await socket.flush();

                // Zero-byte files have no chunks at all — finish them now,
                // otherwise the sender would wait forever for its FILE_ACK.
                if (size == 0) {
                  await completeFile(id);
                }
              } else if (type == 'CHUNK') {
                final id = h['id'] as String?;
                chunkExpected = (h['size'] as num?)?.toInt() ?? 0;
                if (chunkExpected <= 0) {
                  // Malformed header — do not enter payload-consumption mode.
                  resetChunkState();
                  continue;
                }
                payloadReceived = 0;
                payloadBuf.clear();
                if (id == null || !openFiles.containsKey(id)) {
                  // Unknown / already-closed file: its payload must STILL be
                  // consumed from the byte stream (to keep framing aligned),
                  // but it is simply discarded.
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
      }
    }

    sub = socket.listen(
      (data) {
        buffer.add(data);
        bufLen += data.length;

        // Pause reading above the high-water mark (must exceed max chunk size
        // so a single chunk can always complete and drain the buffer).
        if (bufLen > _kPauseThreshold && !(sub?.isPaused ?? true)) {
          sub?.pause();
        }
        process();
      },
      onDone: () {
        sub?.cancel();
        try { socket.destroy(); } catch (_) {}
        // Critical: drop any unconsumed bytes. A socket dying mid-chunk leaves
        // partial payload in the buffer — parsing it as a header would desync.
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
