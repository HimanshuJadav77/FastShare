import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:wifi_ftp/core/utilities/crc32.dart';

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
  final writePromises = <String, Future<void>>{};
  final fileSizes = <String, int>{};
  final filePaths = <String, String>{};
  
  final telemetryBytes = <String, int>{};
  final telemetryWindow = <String, List<(int, int)>>{};
  final telemetryLastMs = <String, int>{};

  void completeFile(String id) async {
    final raf = openFiles.remove(id);
    if (raf != null) {
      await (writePromises[id] ?? Future.value());
      try { await raf.flush(); } catch (_) {}
      try { await raf.close(); } catch (_) {}
      writePromises.remove(id);
      
      filePaths.remove(id);
      fileSizes.remove(id);
      telemetryWindow.remove(id);
      telemetryLastMs.remove(id);
      
      final totalBytes = telemetryBytes.remove(id) ?? 0;

      // Real-time CRC32 validated every chunk during stream write — 0ms instant completion!
      args.replyPort.send(ReceiverTelemetryMsg(
        id: id, bytesDone: totalBytes, isDone: true,
      ));
    }
  }

  cmdPort.listen((msg) {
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
    
    String? activeFileId;
    int chunkExpected = 0;
    int chunkWriteOffset = 0;
    int expectedCrc32 = 0;
    final payloadBuf = BytesBuilder(copy: false);
    int payloadReceived = 0;

    StreamSubscription<Uint8List>? sub;
    bool inProcess = false;

    Future<void> process() async {
      if (inProcess) return;
      inProcess = true;
      try {
        while (buffer.isNotEmpty) {
          if (activeFileId != null && chunkExpected > 0) {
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

              // Verify hardware CRC32 checksum of incoming chunk in real time
              final computedCrc = Crc32.compute(payload);
              final thisId = activeFileId!;
              final raf = openFiles[thisId];

              if (raf != null && (expectedCrc32 == 0 || computedCrc == expectedCrc32)) {
                final writeOffset = chunkWriteOffset;
                
                writePromises[thisId] = (writePromises[thisId] ?? Future.value())
                    .then((_) async {
                  await raf.setPosition(writeOffset);
                  await raf.writeFrom(payload);
                }).catchError((_) {});

                telemetryBytes[thisId] = (telemetryBytes[thisId] ?? 0) + payload.length;
                final bytesDone = telemetryBytes[thisId]!;
                final totalSize = fileSizes[thisId] ?? 0;
                
                if (bytesDone >= totalSize) {
                  completeFile(thisId);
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
              }

              activeFileId = null;
              chunkExpected = 0;
              chunkWriteOffset = 0;
              expectedCrc32 = 0;
              payloadReceived = 0;
              
              if (sub != null && sub.isPaused && bufLen < 16 * 1024 * 1024) {
                sub.resume();
              }
            }
          } else {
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
              final h = jsonDecode(String.fromCharCodes(hBytes)) as Map<String, dynamic>;
              final type = h['type'] as String?;
              final incomingToken = h['token'] as String? ?? '';
              
              if (expectedSessionToken.isNotEmpty && incomingToken.isNotEmpty && incomingToken != expectedSessionToken) {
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

                final dir = Directory(saveDir);
                if (!dir.existsSync()) dir.createSync(recursive: true);

                String name = originalName;
                File file = File('${dir.path}/$name');
                bool isResuming = false;
                int startChunk = 0;

                if (file.existsSync() && autoResume) {
                  final existingLen = file.lengthSync();
                  startChunk = existingLen ~/ args.chunkSize;
                  if (startChunk * args.chunkSize <= size && existingLen > 0) {
                    isResuming = true;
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
                  final raf = file.openSync(mode: isResuming ? FileMode.writeOnly : FileMode.write);
                  if (isResuming) {
                    try {
                      raf.truncateSync(startChunk * args.chunkSize);
                    } catch (_) {}
                  }
                  openFiles[id] = raf;
                  fileSizes[id] = size;
                  filePaths[id] = file.path;
                  telemetryBytes[id] = startChunk * args.chunkSize;
                  args.replyPort.send(ReceiverOfferMsg(id, name, size, bIndex, bTotal));
                }

                socket.write('{"type":"START_FROM","index":$startChunk}\n');
                await socket.flush();

              } else if (type == 'CHUNK') {
                activeFileId = h['id'] as String?;
                chunkExpected = (h['size'] as num).toInt();
                expectedCrc32 = (h['crc32'] as num?)?.toInt() ?? 0;
                final index = (h['index'] as num?)?.toInt() ?? 0;
                chunkWriteOffset = index * args.chunkSize;
                payloadReceived = 0;
                payloadBuf.clear();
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
        if (bufLen > 64 * 1024 * 1024) sub?.pause();
        process();
      },
      onDone: () {
        sub?.cancel();
        try { socket.destroy(); } catch (_) {}
        if (activeFileId != null) {
          final raf = openFiles.remove(activeFileId);
          if (raf != null) {
            try { raf.closeSync(); } catch (_) {}
            writePromises.remove(activeFileId);
            fileSizes.remove(activeFileId);
            filePaths.remove(activeFileId);
            telemetryBytes.remove(activeFileId);
            telemetryWindow.remove(activeFileId);
            telemetryLastMs.remove(activeFileId);
          }
          args.replyPort.send(ReceiverTelemetryMsg(id: activeFileId!, bytesDone: 0, isError: true));
          activeFileId = null;
        }
      },
      onError: (e) {
        sub?.cancel();
        try { socket.destroy(); } catch (_) {}
        if (activeFileId != null) {
          final raf = openFiles.remove(activeFileId);
          if (raf != null) {
            try { raf.closeSync(); } catch (_) {}
            writePromises.remove(activeFileId);
            fileSizes.remove(activeFileId);
            filePaths.remove(activeFileId);
            telemetryBytes.remove(activeFileId);
            telemetryWindow.remove(activeFileId);
            telemetryLastMs.remove(activeFileId);
          }
          args.replyPort.send(ReceiverTelemetryMsg(id: activeFileId!, bytesDone: 0, isError: true));
          activeFileId = null;
        }
      }
    );
  });
}
