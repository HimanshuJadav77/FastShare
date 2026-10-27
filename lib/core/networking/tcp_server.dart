import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:wifi_ftp/core/utilities/fast_logger.dart';
import 'package:wifi_ftp/core/security/input_validator.dart';

class TcpServer {
  ServerSocket? _serverSocket;
  final List<Socket> _clients = [];
  final Set<Socket> _dataSockets = {};
  final StreamController<Map<String, dynamic>> _messageController = StreamController.broadcast();

  void Function(String remoteIp, int remotePort, String deviceName, String deviceId, Socket socket)? onPeerConnected;
  void Function(Socket socket)? onPeerDisconnected;
  void Function(Map<String, dynamic> message)? onControlMessage;

  Stream<Map<String, dynamic>> get messages => _messageController.stream;
  bool get isRunning => _serverSocket != null;

  static const int _maxControlBufferBytes = 16 * 1024; // 16 KB buffer limit per control line

  Future<void> start(int port) async {
    if (_serverSocket != null) {
      FastLogger.info('TCP Server already running.', category: 'TCP-SERVER');
      return;
    }

    try {
      _serverSocket = await ServerSocket.bind(InternetAddress.anyIPv4, port);
      FastLogger.info('Listening on port $port', category: 'TCP-SERVER');

      _serverSocket!.listen((Socket client) {
        FastLogger.info('New connection from ${client.remoteAddress.address}:${client.remotePort}', category: 'TCP-SERVER');
        _clients.add(client);
        client.done.catchError((_) {});

        final List<int> rawBuffer = [];
        bool isDataSocket = false;

        client.listen(
          (Uint8List data) {
            if (isDataSocket) {
              _handleBinaryData(data, client);
              return;
            }

            rawBuffer.addAll(data);

            // Buffer Overflow Guard
            if (rawBuffer.length > _maxControlBufferBytes) {
              FastLogger.warning('Control buffer size limit exceeded (${rawBuffer.length} B). Closing connection.', category: 'TCP-SERVER');
              rawBuffer.clear();
              client.destroy();
              return;
            }

            try {
              final String decoded = utf8.decode(rawBuffer, allowMalformed: true);
              if (decoded.contains('\n')) {
                final lines = decoded.split('\n');
                final String partialLine = lines.last;
                
                for (int i = 0; i < lines.length - 1; i++) {
                  final line = lines[i].trim();
                  if (line.isEmpty) continue;
                  
                  // Validate and sanitize input
                  final validated = InputValidator.validateControlMessage(line);
                  if (validated == null) {
                    FastLogger.warning('Rejected invalid TCP message', category: 'TCP-SERVER');
                    continue;
                  }
                  
                  try {
                    final json = validated;
                    FastLogger.debug('Signal: ${json['type']}', category: 'TCP-SERVER');
                    
                    if (json['type'] == 'HELLO_PC') {
                      onPeerConnected?.call(client.remoteAddress.address, client.remotePort, json['device_name'] ?? 'Unknown', json['device_id'] ?? '', client);
                    } else if (json['type'] == 'PING') {
                      _safeWrite(client, '${jsonEncode({'type': 'PONG'})}\n');
                    } else if (json['type'] == 'DISCONNECT') {
                      onPeerDisconnected?.call(client);
                    } else if (json['type'] == 'CANCEL_TRANSFER' || 
                               json['type'] == 'PAUSE_TRANSFER' || 
                               json['type'] == 'RESUME_TRANSFER' || 
                               json['type'] == 'SESSION_FILES') {
                      onControlMessage?.call(json);
                    } else if (json['type'] == 'DATA_INIT') {
                      isDataSocket = true;
                      _dataSockets.add(client);
                      rawBuffer.clear();
                      if (partialLine.isNotEmpty) {
                        _handleBinaryData(Uint8List.fromList(utf8.encode(partialLine)), client);
                      }
                      return;
                    }
                    
                    if (!_messageController.isClosed) _messageController.add(json);
                  } catch (e) {
                    FastLogger.warning('JSON Processing Error: $e', category: 'TCP-SERVER');
                  }
                }
                
                rawBuffer.clear();
                rawBuffer.addAll(utf8.encode(partialLine));
              }
            } catch (e) {
              FastLogger.warning('Decode Error: $e', category: 'TCP-SERVER');
            }
          },
          onDone: () {
            try {
              FastLogger.info('Client disconnected: ${client.remoteAddress.address}', category: 'TCP-SERVER');
            } catch (_) {}
            onPeerDisconnected?.call(client);
            _clients.remove(client);
            _dataSockets.remove(client);
          },
          onError: (e) {
            FastLogger.error('Client socket error: $e', category: 'TCP-SERVER');
            onPeerDisconnected?.call(client);
            _clients.remove(client);
            _dataSockets.remove(client);
          },
        );
      });
    } catch (e) {
      FastLogger.error('FAILED to start TCP server: $e', category: 'TCP-SERVER');
    }
  }

  void _handleBinaryData(Uint8List data, Socket client) {
    FastLogger.debug('Binary data received: ${data.length} bytes', category: 'TCP-SERVER');
  }

  void _safeWrite(Socket client, String message) {
    try {
      client.write(message);
    } catch (e) {
      FastLogger.warning('Write failed (sink closed): $e', category: 'TCP-SERVER');
    }
  }

  void stop({bool forceCloseClients = false}) {
    if (forceCloseClients) {
      for (var c in _clients) {
        try { c.close(); } catch (_) {}
      }
      _clients.clear();
      _dataSockets.clear();
    }
    _serverSocket?.close();
    _serverSocket = null;
    FastLogger.info('TCP Server Stopped.', category: 'TCP-SERVER');
  }
}
