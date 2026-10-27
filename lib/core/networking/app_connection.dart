import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:wifi_ftp/core/data/models/device_model.dart';
import 'package:wifi_ftp/core/connectivity/discovery_service.dart';
import 'package:wifi_ftp/core/networking/tcp_server.dart';
import 'package:wifi_ftp/core/networking/dialog_manager.dart';
import 'package:wifi_ftp/core/transfer/file_transfer_service.dart';
import 'package:wifi_ftp/core/transfer/transfer_queue.dart';
import 'package:wifi_ftp/core/transfer/background_service.dart';
import 'package:wifi_ftp/core/transfer/protocol_constants.dart';
import 'package:wifi_ftp/core/utilities/fast_logger.dart';
import 'package:wifi_ftp/core/providers.dart';
import 'package:wifi_ftp/core/security/input_validator.dart';
import 'package:wifi_ftp/main.dart';

enum ConnectionState {
  idle,
  discovering,
  connecting,
  connected,
  transferring,
  disconnected,
}

class PendingConnectionRequest {
  final String deviceName;
  final String deviceId;
  final String remoteIp;
  final int remotePort;
  final Socket socket;

  PendingConnectionRequest({
    required this.deviceName,
    required this.deviceId,
    required this.remoteIp,
    required this.remotePort,
    required this.socket,
  });
}

class AppConnection extends ChangeNotifier {
  static final AppConnection _instance = AppConnection._internal();
  factory AppConnection() => _instance;
  AppConnection._internal() {
    orchestrator.tcpServer.onPeerConnected = _onIncomingPeerConnected;
    orchestrator.tcpServer.onPeerDisconnected = _onIncomingPeerDisconnected;
    orchestrator.tcpServer.onControlMessage = (json) {
      final type = json['type'];
      final id = json['id'] as String? ?? '';
      if (type == 'PAUSE_TRANSFER') {
        try {
          FileTransferService().pauseSender(id);
        } catch (_) {}
        try {
          _queue.pauseItem(id);
        } catch (_) {}
      } else if (type == 'RESUME_TRANSFER') {
        try {
          FileTransferService().resumeSender(id);
        } catch (_) {}
        try {
          _queue.resumeItem(id);
        } catch (_) {}
      } else if (type == 'CANCEL_TRANSFER') {
        try {
          final itemName = appProviderContainer
              .read(transferQueueProvider)
              .firstWhere((i) => i.id == id)
              .fileName;
          _queue.cancelItem(id);
          _showCancelledPopup(itemName);
        } catch (_) {}
      }
    };
  }

  ConnectionState _state = ConnectionState.idle;
  DeviceModel? _connectedDevice;
  DeviceModel? _localDevice;
  Socket? _controlSocket;
  Timer? _heartbeatTimer;
  PendingConnectionRequest? _pendingRequest;
  StreamSubscription? _controlSocketSub;
  int _heartbeatFailures = 0;
  String _sessionToken = '';

  static GlobalKey<NavigatorState>? navigatorKey;

  final DiscoveryOrchestrator orchestrator = DiscoveryOrchestrator();
  final FileTransferService fileTransfer = FileTransferService();

  TransferQueueNotifier get _queue =>
      appProviderContainer.read(transferQueueProvider.notifier);

  ConnectionState get state => _state;
  DeviceModel? get connectedDevice => _connectedDevice;
  DeviceModel? get localDevice => _localDevice;
  PendingConnectionRequest? get pendingRequest => _pendingRequest;
  String get sessionToken => _sessionToken;
  bool get isConnected =>
      _state == ConnectionState.connected ||
      _state == ConnectionState.transferring;
  TcpServer get tcpServer => orchestrator.tcpServer;

  String _generateSessionToken() {
    final rand = Random.secure();
    final values = List<int>.generate(32, (i) => rand.nextInt(256));
    return base64Url.encode(values);
  }

  void _setState(ConnectionState newState) {
    _state = newState;
    FastLogger.info(
      'Connection State ➔ ${newState.name}',
      category: 'CONNECTION',
    );

    // Sync Riverpod State Machine
    final smNotifier = appProviderContainer.read(
      transferStateMachineProvider.notifier,
    );
    switch (newState) {
      case ConnectionState.idle:
        smNotifier.transitionTo(TransferState.idle);
        break;
      case ConnectionState.discovering:
        smNotifier.transitionTo(TransferState.scanning);
        break;
      case ConnectionState.connecting:
        smNotifier.transitionTo(TransferState.connecting);
        break;
      case ConnectionState.connected:
        smNotifier.transitionTo(TransferState.connected);
        break;
      case ConnectionState.transferring:
        smNotifier.transitionTo(TransferState.sending);
        break;
      case ConnectionState.disconnected:
        smNotifier.transitionTo(TransferState.disconnected);
        break;
    }

    Future.microtask(() => notifyListeners());
  }

  void _monitorControlSocket(Socket socket, {StreamSubscription? existingSub}) {
    _controlSocketSub?.cancel();
    if (existingSub != null) {
      _controlSocketSub = existingSub;
      existingSub.onData((data) {
        _handleControlData(data);
      });
      existingSub.onDone(() {
        FastLogger.info(
          'Control socket closed by remote',
          category: 'CONNECTION',
        );
        _onRemoteDisconnect();
      });
      existingSub.onError((e) {
        FastLogger.error('Control socket error: $e', category: 'CONNECTION');
        _onRemoteDisconnect();
      });
    } else {
      _controlSocketSub = socket.listen(
        (data) => _handleControlData(data),
        onDone: () {
          FastLogger.info(
            'Control socket closed by remote',
            category: 'CONNECTION',
          );
          _onRemoteDisconnect();
        },
        onError: (e) {
          FastLogger.error('Control socket error: $e', category: 'CONNECTION');
          _onRemoteDisconnect();
        },
      );
    }
  }

  void _handleControlData(dynamic data) {
    try {
      final msg = utf8.decode(data).trim();
      for (final line in msg.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        
        // Validate and sanitize input
        final validated = InputValidator.validateControlMessage(trimmed);
        if (validated == null) {
          FastLogger.warning('Rejected invalid control message', category: 'CONNECTION');
          continue;
        }

        final type = validated['type'] as String;
        final id = validated['id'] as String? ?? '';
        
        if (type == 'DISCONNECT') {
          FastLogger.info(
            'Remote device sent DISCONNECT',
            category: 'CONNECTION',
          );
          _onRemoteDisconnect();
        } else if (type == 'PAUSE_TRANSFER') {
          try {
            FileTransferService().pauseSender(id);
          } catch (_) {}
          try {
            _queue.pauseItem(id);
          } catch (_) {}
        } else if (type == 'RESUME_TRANSFER') {
          try {
            FileTransferService().resumeSender(id);
          } catch (_) {}
          try {
            _queue.resumeItem(id);
          } catch (_) {}
        } else if (type == 'CANCEL_TRANSFER') {
          try {
            final itemName = appProviderContainer
                .read(transferQueueProvider)
                .firstWhere((i) => i.id == id)
                .fileName;
            _queue.cancelItem(id);
            _showCancelledPopup(itemName);
          } catch (_) {}
        } else if (type == 'SESSION_FILES') {
          final files = validated['files'] as List<dynamic>? ?? [];
          for (final f in files) {
            try {
              final item = TransferItem(
                id: f['id'] as String,
                fileName: InputValidator.sanitizeFileName(f['name'] as String),
                fileSize: f['size'] as int,
                batchIndex: f['batch_index'] as int,
                batchTotal: f['batch_total'] as int,
                direction: TransferDirection.receiving,
                status: TransferItemStatus.waiting,
              );
              _queue.addItem(item);
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  void sendTransferControl(String type, String id) {
    if (_controlSocket == null) return;
    try {
      _controlSocket!.write(
        '${jsonEncode({'type': type, 'id': id, 'token': _sessionToken})}\n',
      );
    } catch (e) {
      FastLogger.error(
        'Failed to send control msg: $e',
        category: 'CONNECTION',
      );
    }
  }

  void sendSessionFiles(List<TransferItem> items) {
    if (_controlSocket == null) return;
    try {
      final filesJson = items
          .map(
            (i) => {
              'id': i.id,
              'name': i.fileName,
              'size': i.fileSize,
              'batch_index': i.batchIndex,
              'batch_total': i.batchTotal,
            },
          )
          .toList();
      _controlSocket!.write(
        '${jsonEncode({'type': 'SESSION_FILES', 'files': filesJson, 'token': _sessionToken})}\n',
      );
    } catch (e) {
      FastLogger.error(
        'Failed to send session files: $e',
        category: 'CONNECTION',
      );
    }
  }

  void _onIncomingPeerDisconnected(Socket socket) {
    if (_controlSocket == socket) {
      FastLogger.info(
        'TcpServer reported incoming peer disconnected',
        category: 'CONNECTION',
      );
      _onRemoteDisconnect();
    }
  }

  void _showCancelledPopup(String fileName) {
    final ctx = navigatorKey?.currentContext;
    if (ctx == null) return;

    DialogManager().showAppDialog(
      context: ctx,
      tag: 'transfer_cancelled',
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Theme.of(dialogCtx).scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Transfer Cancelled'),
        content: Text(
          '"$fileName" was cancelled by ${connectedDevice?.deviceName ?? "the other device"}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _onRemoteDisconnect() {
    if (!isConnected && _state != ConnectionState.connecting) return;

    _heartbeatFailures = 0;

    final wasDevice = _connectedDevice?.deviceName ?? 'Unknown';
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _controlSocketSub?.cancel();
    _controlSocketSub = null;

    try {
      _controlSocket?.destroy();
    } catch (_) {}
    _controlSocket = null;
    _connectedDevice = null;
    _sessionToken = '';

    final queue = appProviderContainer.read(transferQueueProvider);
    for (final item in queue) {
      if (item.status == TransferItemStatus.transferring) {
        _queue.failItem(item.id);
      }
    }

    fileTransfer.stopReceiver();
    fileTransfer.stopAllSenders();
    BackgroundService().showDisconnectionNotification(wasDevice);
    _setState(ConnectionState.disconnected);
    FastLogger.info('Remote disconnected: $wasDevice', category: 'CONNECTION');
  }

  void _onIncomingPeerConnected(
    String remoteIp,
    int remotePort,
    String deviceName,
    String deviceId,
    Socket socket,
  ) {
    if (isConnected) {
      FastLogger.info(
        'Already connected, rejecting incoming from $deviceName',
        category: 'CONNECTION',
      );
      _rejectSocket(socket);
      return;
    }

    FastLogger.info(
      'Incoming connection request from $deviceName @ $remoteIp',
      category: 'CONNECTION',
    );

    _pendingRequest = PendingConnectionRequest(
      deviceName: deviceName,
      deviceId: deviceId,
      remoteIp: remoteIp,
      remotePort: remotePort,
      socket: socket,
    );
    Future.microtask(() => notifyListeners());
    _showConnectionDialog();
  }

  void _showConnectionDialog() {
    final ctx = navigatorKey?.currentContext;
    if (ctx == null) {
      FastLogger.info(
        'No navigator context — auto-accepting connection',
        category: 'CONNECTION',
      );
      acceptPendingConnection();
      return;
    }

    final req = _pendingRequest;
    if (req == null) return;

    DialogManager().showAppDialog(
      context: ctx,
      tag: 'incoming_connection',
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Theme.of(ctx).scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: Theme.of(ctx).dividerColor.withValues(alpha: 0.2),
          ),
        ),
        title: const Row(
          children: [
            Icon(Icons.devices, color: Colors.white, size: 22),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'Connection Request',
                style: TextStyle(color: Colors.white, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${req.deviceName} wants to connect',
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              'Allow this device to send and receive files?',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 14,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              rejectPendingConnection();
            },
            child: const Text('Reject', style: TextStyle(color: Colors.red)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              acceptPendingConnection();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            child: const Text('Accept', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void acceptPendingConnection() {
    final req = _pendingRequest;
    if (req == null) return;
    _pendingRequest = null;

    _sessionToken = _generateSessionToken();

    try {
      req.socket.write(
        '${jsonEncode({
          'type': 'OK',
          'message': 'Connected',
          'token': _sessionToken,
          'protocol_version': ProtocolConstants.version,
          'chunk_size': ProtocolConstants.chunkSize,
          'parallel_streams': Platform.isAndroid ? ProtocolConstants.parallelStreamsAndroid : ProtocolConstants.parallelStreamsDesktop,
          'capabilities': [
            ProtocolConstants.capabilityResume,
            ProtocolConstants.capabilityCrc32,
            ProtocolConstants.capabilityParallel,
          ],
        })}\n',
      );
      FastLogger.info(
        'Sent OK with session token to ${req.deviceName}',
        category: 'CONNECTION',
      );
    } catch (e) {
      FastLogger.error('Failed to send OK: $e', category: 'CONNECTION');
      return;
    }

    orchestrator.wifiService.stopDiscovery();

    _connectedDevice = DeviceModel(
      deviceId: req.deviceId,
      deviceName: req.deviceName,
      deviceType: 'unknown',
      ip: req.remoteIp,
      port: 45556,
    );
    _controlSocket = req.socket;

    _startHeartbeat(req.socket);

    fileTransfer.connectedDeviceName = req.deviceName;
    fileTransfer.sessionToken = _sessionToken;
    fileTransfer.startReceiver();

    BackgroundService().showConnectedNotification(req.deviceName);

    _setState(ConnectionState.connected);
    FastLogger.info(
      'Accepted connection from ${req.deviceName}',
      category: 'CONNECTION',
    );
  }

  void rejectPendingConnection() {
    final req = _pendingRequest;
    if (req == null) return;
    _pendingRequest = null;
    _rejectSocket(req.socket);
    FastLogger.info(
      'Rejected connection from ${req.deviceName}',
      category: 'CONNECTION',
    );
    Future.microtask(() => notifyListeners());
  }

  void _rejectSocket(Socket socket) {
    try {
      socket.write(
        '${jsonEncode({'type': 'REJECTED', 'message': 'Connection rejected'})}\n',
      );
      Future.delayed(const Duration(milliseconds: 200), () {
        try {
          socket.destroy();
        } catch (_) {}
      });
    } catch (_) {}
  }

  Future<void> startDiscovery(DeviceModel local) async {
    _localDevice = local;
    orchestrator.tcpServer.onPeerConnected = _onIncomingPeerConnected;
    _setState(ConnectionState.discovering);
    await orchestrator.startDiscovery(local);
  }

  void stopDiscovery() {
    orchestrator.stopDiscovery();
    if (_state == ConnectionState.discovering) {
      _state = ConnectionState.idle;
      FastLogger.info('State ➔ idle', category: 'CONNECTION');
      Future.microtask(() => notifyListeners());
    }
  }

  Future<bool> connectToDevice(DeviceModel device) async {
    const maxRetries = 3;
    const baseRetryDelay = Duration(seconds: 2);

    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      if (attempt > 0) {
        final delay = baseRetryDelay * (1 << (attempt - 1)); // 2s, 4s, 8s
        FastLogger.info(
          'Connection attempt ${attempt + 1}/${maxRetries + 1} to ${device.deviceName} after ${delay.inSeconds}s delay',
          category: 'CONNECTION',
        );
        await Future.delayed(delay);
      }

      _setState(ConnectionState.connecting);

      orchestrator.stopDiscovery();
      if (!orchestrator.tcpServer.isRunning && _localDevice != null) {
        orchestrator.tcpServer.onPeerConnected = _onIncomingPeerConnected;
        await orchestrator.tcpServer.start(_localDevice!.port);
      }

      try {
        final socket = await Socket.connect(
          device.ip,
          device.port,
          timeout: const Duration(seconds: 5),
        );
        socket.done.catchError((_) {});
        _controlSocket = socket;

        final handshake = jsonEncode({
          'type': 'HELLO_PC',
          'device_id': _localDevice?.deviceId ?? 'unknown',
          'device_name': _localDevice?.deviceName ?? 'Unknown',
          'protocol_version': ProtocolConstants.version,
          'chunk_size': ProtocolConstants.chunkSize,
          'parallel_streams': Platform.isAndroid ? ProtocolConstants.parallelStreamsAndroid : ProtocolConstants.parallelStreamsDesktop,
          'capabilities': [
            ProtocolConstants.capabilityResume,
            ProtocolConstants.capabilityCrc32,
            ProtocolConstants.capabilityParallel,
          ],
        });
        socket.write('$handshake\n');
        FastLogger.info(
          'Sent HELLO_PC to ${device.deviceName} (attempt ${attempt + 1})',
          category: 'CONNECTION',
        );

        final completer = Completer<bool>();
        final sub = socket.listen(
          (data) {
            final msg = utf8.decode(data).trim();
            if (msg.contains('"type":"OK"') || msg.contains('"type": "OK"')) {
              try {
                final json = jsonDecode(msg);
                if (json['token'] != null) {
                  _sessionToken = json['token'];
                }
              } catch (_) {}
              if (!completer.isCompleted) completer.complete(true);
            } else if (msg.contains('"type":"REJECTED"') ||
                msg.contains('"type": "REJECTED"')) {
              if (!completer.isCompleted) completer.complete(false);
            }
          },
          onError: (e) {
            if (!completer.isCompleted) completer.complete(false);
          },
          onDone: () {
            if (!completer.isCompleted) completer.complete(false);
          },
        );

        final ok = await completer.future.timeout(
          const Duration(seconds: 15),
          onTimeout: () => false,
        );

        if (ok) {
          _connectedDevice = device;
          _monitorControlSocket(socket, existingSub: sub);
          _startHeartbeat(socket);

          fileTransfer.connectedDeviceName = device.deviceName;
          fileTransfer.sessionToken = _sessionToken;
          fileTransfer.startReceiver();

          BackgroundService().showConnectedNotification(device.deviceName);

          _setState(ConnectionState.connected);
          FastLogger.info(
            'Connected to ${device.deviceName}',
            category: 'CONNECTION',
          );
          return true;
        } else {
          await sub.cancel();
          socket.destroy();
          // Don't return false here - let the loop continue for retry
        }
      } catch (e) {
        FastLogger.error('Connection attempt ${attempt + 1} failed: $e', category: 'CONNECTION');
        // Continue to next retry attempt
      }
    }

    // All retries exhausted
    _setState(ConnectionState.disconnected);
    return false;
  }

  void _startHeartbeat(Socket socket) {
    _heartbeatTimer?.cancel();
    _heartbeatFailures = 0;
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      try {
        socket.write('${jsonEncode({'type': 'PING'})}\n');
        _heartbeatFailures = 0;
      } catch (e) {
        _heartbeatFailures++;
        FastLogger.warning(
          'Heartbeat failure ($_heartbeatFailures/2): $e',
          category: 'CONNECTION',
        );
        if (_heartbeatFailures >= 2) {
          _onRemoteDisconnect();
        }
      }
    });
  }

  void disconnect() {
    if (!isConnected && _state != ConnectionState.connecting) return;
    final wasDevice = _connectedDevice?.deviceName ?? 'Unknown';
    FastLogger.info(
      'Disconnecting manually from $wasDevice...',
      category: 'CONNECTION',
    );

    final socket = _controlSocket;
    _controlSocket = null;

    if (socket != null) {
      try {
        socket.write('${jsonEncode({'type': 'DISCONNECT'})}\n');
        socket
            .flush()
            .then((_) {
              socket.destroy();
            })
            .catchError((_) {
              socket.destroy();
            });
      } catch (_) {
        socket.destroy();
      }
    }

    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _controlSocketSub?.cancel();
    _controlSocketSub = null;
    _connectedDevice = null;
    _sessionToken = '';

    fileTransfer.stopReceiver();
    fileTransfer.stopAllSenders();
    BackgroundService().showDisconnectionNotification(wasDevice);

    final queue = appProviderContainer.read(transferQueueProvider);
    for (final item in queue) {
      if (item.status == TransferItemStatus.transferring) {
        _queue.failItem(item.id);
      }
    }

    _setState(ConnectionState.disconnected);
  }

  void setTransferring() {
    if (_state == ConnectionState.connected) {
      _setState(ConnectionState.transferring);
    }
  }

  void setConnected() {
    if (_state == ConnectionState.transferring) {
      _setState(ConnectionState.connected);
    }
  }

  @override
  void dispose() {
    disconnect();
    orchestrator.stopDiscovery();
    super.dispose();
  }
}