import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/core/connectivity/discovery_service.dart';
import 'package:fastshare/core/networking/tcp_server.dart';
import 'package:fastshare/core/networking/dialog_manager.dart';
import 'package:fastshare/core/networking/session_manager.dart';
import 'package:fastshare/core/networking/heartbeat_manager.dart';
import 'package:fastshare/core/transfer/file_transfer_service.dart';
import 'package:fastshare/core/transfer/transfer_queue.dart';
import 'package:fastshare/core/transfer/background_service.dart';
import 'package:fastshare/core/transfer/adaptive_config.dart';
import 'package:fastshare/core/transfer/protocol_constants.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/security/input_validator.dart';
import 'package:fastshare/core/services/service_registry.dart';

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
  final Map<String, dynamic>? metadata;

  PendingConnectionRequest({
    required this.deviceName,
    required this.deviceId,
    required this.remoteIp,
    required this.remotePort,
    required this.socket,
    this.metadata,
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
      if (type == 'PING') {
        _heartbeatManager.resetFailures();
        try {
          _controlSocket?.write('${jsonEncode({'type': 'PONG'})}\n');
        } catch (_) {}
      } else if (type == 'PONG') {
        _heartbeatManager.resetFailures();
      } else if (type == 'REQUEST_RETRY') {
        FastLogger.info(
          'Received REQUEST_RETRY via tcpServer for item $id',
          category: 'CONNECTION',
        );
        if (_connectedDevice != null) {
          fileTransfer.setPeerIp(_connectedDevice!.ip);
        }
        fileTransfer.forceRetrySender(id);
      } else if (type == 'RETRY_TRANSFER' || type == 'RESET_FILE') {
        FastLogger.info(
          'Received $type via tcpServer for item $id',
          category: 'CONNECTION',
        );
        fileTransfer.resetReceiverForRetry(id);
      } else if (type == 'PAUSE_TRANSFER') {
        try {
          FileTransferService().pauseTransfer(id);
        } catch (e) {
          FastLogger.warning(
            'Error pausing transfer $id: $e',
            category: 'CONNECTION',
          );
        }
      } else if (type == 'RESUME_TRANSFER') {
        try {
          FileTransferService().resumeTransfer(id);
        } catch (e) {
          FastLogger.warning(
            'Error resuming transfer $id: $e',
            category: 'CONNECTION',
          );
        }
      } else if (type == 'CANCEL_TRANSFER') {
        try {
          FileTransferService().cancelTransfer(id);
          final itemName = ServiceRegistry.read(transferQueueProvider)
              .firstWhere(
                (i) => i.id == id,
                orElse: () => TransferItem(
                  id: id,
                  fileName: 'File',
                  fileSize: 0,
                  direction: TransferDirection.receiving,
                  status: TransferItemStatus.failed,
                  localFile: null,
                ),
              )
              .fileName;
          _showCancelledPopup(itemName);
        } catch (e) {
          FastLogger.warning(
            'Error cancelling queue item $id: $e',
            category: 'CONNECTION',
          );
        }
      } else if (type == 'SESSION_FILES') {
        final files = json['files'] as List<dynamic>? ?? [];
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
    };
  }

  ConnectionState _state = ConnectionState.idle;
  DeviceModel? _connectedDevice;
  final List<DeviceModel> _connectedDevices = [];
  DeviceModel? _localDevice;
  Socket? _controlSocket;
  PendingConnectionRequest? _pendingRequest;
  StreamSubscription? _controlSocketSub;
  String _connectionStep = '';
  String? _lastConnectionError;

  final StringBuffer _controlLineBuffer = StringBuffer();
  final SessionManager _sessionManager = SessionManager();
  late final HeartbeatManager _heartbeatManager = HeartbeatManager(
    maxFailures: 12,
    onTimeout: _onRemoteDisconnect,
    dataPlane: fileTransfer.dataPlane,
    isTransferAdvancing: () => fileTransfer.isTransferAdvancing,
    isTransferActive: () => fileTransfer.hasActiveWork,
  );

  static GlobalKey<NavigatorState>? get navigatorKey =>
      ServiceRegistry.navigatorKey;

  final DiscoveryOrchestrator orchestrator = DiscoveryOrchestrator();
  final FileTransferService fileTransfer = FileTransferService();

  TransferQueueNotifier get _queue =>
      ServiceRegistry.read(transferQueueProvider.notifier);

  ConnectionState get state => _state;
  DeviceModel? get connectedDevice => _connectedDevice;
  List<DeviceModel> get connectedDevices => _connectedDevices.isNotEmpty
      ? List.unmodifiable(_connectedDevices)
      : (_connectedDevice != null ? [_connectedDevice!] : []);

  void selectActiveDevice(DeviceModel device) {
    if (_connectedDevices.any((d) => d.ip == device.ip)) {
      _connectedDevice = device;
      fileTransfer.setPeerIp(device.ip);
      notifyListeners();
    }
  }

  void disconnectDevice(DeviceModel device) {
    _connectedDevices.removeWhere((d) => d.ip == device.ip);
    if (_connectedDevice?.ip == device.ip) {
      if (_connectedDevices.isNotEmpty) {
        _connectedDevice = _connectedDevices.first;
        fileTransfer.setPeerIp(_connectedDevice!.ip);
      } else {
        disconnect();
      }
    }
    notifyListeners();
  }

  DeviceModel? get localDevice => _localDevice;
  PendingConnectionRequest? get pendingRequest => _pendingRequest;
  String get sessionToken => _sessionManager.currentToken;
  SessionManager get sessionManager => _sessionManager;
  HeartbeatManager get heartbeatManager => _heartbeatManager;
  String get connectionStep => _connectionStep;
  String? get lastConnectionError => _lastConnectionError;
  bool get isConnected =>
      _connectedDevice != null &&
      _state != ConnectionState.disconnected &&
      _state != ConnectionState.connecting;
  bool get isDiscovering => orchestrator.isDiscovering;
  TcpServer get tcpServer => orchestrator.tcpServer;

  void _setConnectionStep(String step) {
    _connectionStep = step;
    Future.microtask(() => notifyListeners());
  }

  void _setState(ConnectionState newState) {
    _state = newState;
    FastLogger.info(
      'Connection State ➔ ${newState.name}',
      category: 'CONNECTION',
    );

    // Sync Riverpod State Machine
    final smNotifier = ServiceRegistry.read(
      transferStateMachineProvider.notifier,
    );
    switch (newState) {
      case ConnectionState.idle:
        orchestrator.tcpServer.unlockSession();
        smNotifier.transitionTo(TransferState.idle);
        break;
      case ConnectionState.discovering:
        smNotifier.transitionTo(TransferState.scanning);
        break;
      case ConnectionState.connecting:
        smNotifier.transitionTo(TransferState.connecting);
        break;
      case ConnectionState.connected:
        if (_connectedDevice?.ip.isNotEmpty == true) {
          orchestrator.tcpServer.lockSession(_connectedDevice!.ip);
        }
        smNotifier.transitionTo(TransferState.connected);
        break;
      case ConnectionState.transferring:
        smNotifier.transitionTo(TransferState.sending);
        break;
      case ConnectionState.disconnected:
        orchestrator.tcpServer.unlockSession();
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
      _controlLineBuffer.write(
        utf8.decode(data as List<int>, allowMalformed: true),
      );
      var accumulated = _controlLineBuffer.toString();
      var nlIndex = accumulated.indexOf('\n');
      if (nlIndex == -1) return;

      final completeLines = <String>[];
      while (nlIndex != -1) {
        final line = accumulated.substring(0, nlIndex).trim();
        if (line.isNotEmpty) completeLines.add(line);
        accumulated = accumulated.substring(nlIndex + 1);
        nlIndex = accumulated.indexOf('\n');
      }
      _controlLineBuffer
        ..clear()
        ..write(accumulated);

      for (final trimmed in completeLines) {

        // Validate and sanitize input
        final validated = InputValidator.validateControlMessage(trimmed);
        if (validated == null) {
          FastLogger.warning(
            'Rejected invalid control message',
            category: 'CONNECTION',
          );
          continue;
        }

        final type = validated['type'] as String;
        final id = validated['id'] as String? ?? '';

        if (type == 'PING') {
          if (_controlSocket != null) {
            try {
              _controlSocket!.write('${jsonEncode({'type': 'PONG'})}\n');
            } catch (_) {}
          }
        } else if (type == 'PONG') {
          _heartbeatManager.resetFailures();
        } else if (type == 'REQUEST_RETRY') {
          FastLogger.info(
            'Received REQUEST_RETRY from peer for item $id',
            category: 'CONNECTION',
          );
          if (_connectedDevice != null) {
            fileTransfer.setPeerIp(_connectedDevice!.ip);
          }
          fileTransfer.forceRetrySender(id);
        } else if (type == 'RETRY_TRANSFER' || type == 'RESET_FILE') {
          FastLogger.info(
            'Received $type from peer for item $id',
            category: 'CONNECTION',
          );
          fileTransfer.resetReceiverForRetry(id);
        } else if (type == 'DISCONNECT') {
          FastLogger.info(
            'Remote device sent DISCONNECT',
            category: 'CONNECTION',
          );
          _onRemoteDisconnect();
        } else if (type == 'PAUSE_TRANSFER') {
          try {
            FileTransferService().pauseTransfer(id);
          } catch (e) {
            FastLogger.warning(
              'Error pausing transfer $id: $e',
              category: 'CONNECTION',
            );
          }
        } else if (type == 'RESUME_TRANSFER') {
          try {
            FileTransferService().resumeTransfer(id);
          } catch (e) {
            FastLogger.warning(
              'Error resuming transfer $id: $e',
              category: 'CONNECTION',
            );
          }
        } else if (type == 'CANCEL_TRANSFER') {
          try {
            FileTransferService().cancelTransfer(id);
            final itemName = ServiceRegistry.read(transferQueueProvider)
                .firstWhere(
                  (i) => i.id == id,
                  orElse: () => TransferItem(
                    id: id,
                    fileName: 'File',
                    fileSize: 0,
                    direction: TransferDirection.receiving,
                    status: TransferItemStatus.failed,
                    localFile: null,
                  ),
                )
                .fileName;
            _showCancelledPopup(itemName);
          } catch (e) {
            FastLogger.warning(
              'Error cancelling queue item $id: $e',
              category: 'CONNECTION',
            );
          }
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
        '${jsonEncode({'type': type, 'id': id, 'token': sessionToken})}\n',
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
      const batchSize = 50;
      for (var start = 0; start < items.length; start += batchSize) {
        final end = (start + batchSize < items.length)
            ? start + batchSize
            : items.length;
        final batch = items.sublist(start, end);
        final filesJson = batch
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
          '${jsonEncode({'type': 'SESSION_FILES', 'files': filesJson, 'token': sessionToken})}\n',
        );
      }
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

    final wasDevice = _connectedDevice?.deviceName ?? 'Unknown';
    _heartbeatManager.stop();
    _controlLineBuffer.clear();
    _controlSocketSub?.cancel();
    _controlSocketSub = null;

    try {
      _controlSocket?.destroy();
    } catch (_) {}
    _controlSocket = null;
    _connectedDevice = null;
    _connectedDevices.clear();
    _sessionManager.clear();

    final queue = ServiceRegistry.read(transferQueueProvider);
    for (final item in queue) {
      if (item.status == TransferItemStatus.transferring ||
          item.status == TransferItemStatus.stalled ||
          item.status == TransferItemStatus.recovering) {
        _queue.failItem(item.id);
      }
    }

    fileTransfer.stopReceiver();
    fileTransfer.stopAllSenders();
    fileTransfer.resetNegotiatedChunkSize();
    BackgroundService().showDisconnectionNotification(wasDevice);
    _setState(ConnectionState.disconnected);
    FastLogger.info('Remote disconnected: $wasDevice', category: 'CONNECTION');
  }

  void _onIncomingPeerConnected(
    String remoteIp,
    int remotePort,
    String deviceName,
    String deviceId,
    Socket socket, [
    Map<String, dynamic>? metadata,
  ]) {
    final cleanIp = remoteIp.startsWith('::ffff:')
        ? remoteIp.substring(7)
        : remoteIp;
    if (isConnected) {
      FastLogger.info(
        'Already connected, rejecting incoming from $deviceName',
        category: 'CONNECTION',
      );
      _rejectSocket(socket);
      return;
    }

    FastLogger.info(
      'Incoming connection request from $deviceName @ $cleanIp',
      category: 'CONNECTION',
    );

    _pendingRequest = PendingConnectionRequest(
      deviceName: deviceName,
      deviceId: deviceId,
      remoteIp: cleanIp,
      remotePort: remotePort,
      socket: socket,
      metadata: metadata,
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
              '${req.deviceName} Wants To Connect',
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              'Allow This Device To Send And Receive Files?',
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

    final token = _sessionManager.generateToken();

    final localCap = ChunkNegotiator.getLocalCapability(
      linkSpeedMbps: fileTransfer.cachedLinkSpeedMbps,
      speedMode: fileTransfer.transferSpeedMode,
    );
    final peerCap = ChunkCapability.fromJson(req.metadata ?? {});
    final negotiatedChunk = ChunkNegotiator.negotiate(
      local: localCap,
      peerMin: peerCap.minChunk,
      peerMax: peerCap.maxChunk,
      peerPreferred: peerCap.preferredChunk,
    );
    fileTransfer.setNegotiatedChunkSize(
      negotiatedChunk,
      linkSpeedMbps: fileTransfer.cachedLinkSpeedMbps,
    );

    try {
      req.socket.write(
        '${jsonEncode({
          'type': 'OK',
          'message': 'Connected',
          'token': token,
          'protocol_version': ProtocolConstants.version,
          'chunk_size': negotiatedChunk,
          'parallel_streams': fileTransfer.parallelStreams,
          'capabilities': [ProtocolConstants.capabilityResume, ProtocolConstants.capabilityCrc32, ProtocolConstants.capabilityParallel],
        })}\n',
      );
      FastLogger.info(
        'Sent OK (chunk=${negotiatedChunk ~/ (1024 * 1024)}MB) with session token to ${req.deviceName}',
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
    if (!_connectedDevices.any((d) => d.ip == _connectedDevice!.ip)) {
      _connectedDevices.add(_connectedDevice!);
    }
    _controlSocket = req.socket;

    _heartbeatManager.start(req.socket);

    fileTransfer.connectedDeviceName = req.deviceName;
    fileTransfer.sessionToken = token;
    fileTransfer.setPeerIp(req.remoteIp);
    fileTransfer.updateReceiverConfig();
    fileTransfer.startReceiver();

    BackgroundService().showConnectedNotification(req.deviceName);

    _setState(ConnectionState.connected);
    _setConnectionStep('Connected');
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

  Future<void> ensureServerListening() async {
    await _ensureLocalDevice();
  }

  Future<void> _ensureLocalDevice() async {
    if (_localDevice == null) {
      final settings = ServiceRegistry.read(settingsProvider);
      String deviceType = 'pc';
      if (Platform.isAndroid) {
        deviceType = 'android';
      } else if (Platform.isWindows) {
        deviceType = 'windows';
      } else if (Platform.isMacOS) {
        deviceType = 'macos';
      } else if (Platform.isLinux) {
        deviceType = 'linux';
      }

      _localDevice = DeviceModel(
        deviceId: const Uuid().v4(),
        deviceName: settings.deviceName,
        deviceType: deviceType,
        ip: '',
        port: 45556,
      );
    }
    if (!orchestrator.tcpServer.isRunning && _localDevice != null) {
      orchestrator.tcpServer.onPeerConnected = _onIncomingPeerConnected;
      await orchestrator.tcpServer.start(_localDevice!.port);
    }
  }

  Future<void> startDiscovery(DeviceModel local) async {
    if (orchestrator.isDiscovering) {
      FastLogger.info(
        'Discovery already active in AppConnection',
        category: 'CONNECTION',
      );
      return;
    }
    _localDevice = local;
    orchestrator.tcpServer.onPeerConnected = _onIncomingPeerConnected;
    if (_connectedDevice == null) {
      _setState(ConnectionState.discovering);
    }
    await orchestrator.startDiscovery(local);
  }

  void stopDiscovery() {
    orchestrator.stopDiscovery();
    if (_state == ConnectionState.discovering) {
      _state = _connectedDevice != null
          ? ConnectionState.connected
          : ConnectionState.idle;
      FastLogger.info('State ➔ ${_state.name}', category: 'CONNECTION');
      Future.microtask(() => notifyListeners());
    }
  }

  Future<bool> connectToDevice(DeviceModel device, [List<String>? candidateIps]) async {
    if (_state == ConnectionState.connecting) {
      FastLogger.warning(
        'Connection already in progress, ignoring duplicate attempt',
        category: 'CONNECTION',
      );
      return false;
    }

    _lastConnectionError = null;
    await _ensureLocalDevice();

    const maxRetries = 2;
    const baseRetryDelay = Duration(seconds: 1);

    final ipsToTry = <String>{
      device.ip,
      if (candidateIps != null) ...candidateIps,
    }.where((ip) => ip.trim().isNotEmpty).toList();

    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      if (attempt > 0) {
        final delay = baseRetryDelay * attempt;
        _setConnectionStep(
          'Retrying connection (attempt ${attempt + 1}/${maxRetries + 1})…',
        );
        await Future.delayed(delay);
      }

      _setState(ConnectionState.connecting);
      _setConnectionStep('Connecting to ${device.deviceName}…');

      orchestrator.stopDiscovery();
      if (!orchestrator.tcpServer.isRunning && _localDevice != null) {
        orchestrator.tcpServer.onPeerConnected = _onIncomingPeerConnected;
        await orchestrator.tcpServer.start(_localDevice!.port);
      }

      try {
        Socket? socket;
        String activeIp = device.ip;

        for (final ip in ipsToTry) {
          try {
            socket = await Socket.connect(
              ip,
              device.port,
              timeout: const Duration(seconds: 4),
            );
            activeIp = ip;
            break;
          } catch (_) {
            continue;
          }
        }

        if (socket == null) {
          throw SocketException('Could not connect to ${device.deviceName} at $ipsToTry');
        }

        final targetDevice = device.copyWith(ip: activeIp);
        socket.done.catchError((_) {});
        _controlSocket = socket;

        _setConnectionStep(
          'Exchanging session credentials with ${device.deviceName}…',
        );

        final linkSpeed = await WifiLinkSpeed.getLinkSpeedMbps()
            .timeout(const Duration(milliseconds: 1200), onTimeout: () => null);
        final localCap = ChunkNegotiator.getLocalCapability(
          linkSpeedMbps: linkSpeed,
          speedMode: fileTransfer.transferSpeedMode,
        );
        final handshake = jsonEncode({
          'type': 'HELLO_PC',
          'device_id': _localDevice?.deviceId ?? 'unknown',
          'device_name': _localDevice?.deviceName ?? 'Unknown',
          'protocol_version': ProtocolConstants.version,
          'chunk_size': localCap.preferredChunk,
          'min_chunk_size': localCap.minChunk,
          'max_chunk_size': localCap.maxChunk,
          'preferred_chunk_size': localCap.preferredChunk,
          'parallel_streams': (linkSpeed != null && linkSpeed > 0)
              ? AdaptiveTransferConfig.forLinkSpeed(
                  linkSpeed,
                  isAndroid: Platform.isAndroid,
                ).parallelStreams
              : (Platform.isAndroid
                    ? ProtocolConstants.parallelStreamsAndroid
                    : ProtocolConstants.parallelStreamsDesktop),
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
            final raw = utf8.decode(data);
            for (final line in raw.split('\n')) {
              final trimmed = line.trim();
              if (trimmed.isEmpty) continue;
              try {
                final json = jsonDecode(trimmed) as Map<String, dynamic>;
                if (json['type'] == 'OK') {
                  if (json['token'] != null && json['token'] is String) {
                    _sessionManager.setToken(json['token'] as String);
                  }
                  final negotiatedChunk =
                      (json['chunk_size'] as num?)?.toInt() ??
                      ProtocolConstants.chunkSize;
                  fileTransfer.setNegotiatedChunkSize(
                    negotiatedChunk,
                    linkSpeedMbps: linkSpeed,
                  );
                  if (!completer.isCompleted) completer.complete(true);
                } else if (json['type'] == 'REJECTED') {
                  _lastConnectionError =
                      'Connection was rejected by ${device.deviceName}.';
                  if (!completer.isCompleted) completer.complete(false);
                }
              } catch (_) {}
            }
          },
          onError: (e) {
            _lastConnectionError =
                'Socket error communicating with ${device.deviceName}: $e';
            if (!completer.isCompleted) completer.complete(false);
          },
          onDone: () {
            _lastConnectionError = 'Connection closed by ${device.deviceName}.';
            if (!completer.isCompleted) completer.complete(false);
          },
        );

        final ok = await completer.future.timeout(
          const Duration(seconds: 12),
          onTimeout: () {
            _lastConnectionError =
                'Timed out waiting for response from ${device.deviceName}.';
            return false;
          },
        );

        if (ok) {
          _setConnectionStep('Configuring high-speed data channel…');
          _connectedDevice = targetDevice;
          if (!_connectedDevices.any((d) => d.ip == targetDevice.ip)) {
            _connectedDevices.add(targetDevice);
          }
          _monitorControlSocket(socket, existingSub: sub);
          _heartbeatManager.start(socket);

          fileTransfer.connectedDeviceName = targetDevice.deviceName;
          fileTransfer.sessionToken = _sessionManager.currentToken;
          fileTransfer.setPeerIp(targetDevice.ip);
          fileTransfer.updateReceiverConfig();
          fileTransfer.startReceiver();

          BackgroundService().showConnectedNotification(targetDevice.deviceName);

          _setState(ConnectionState.connected);
          _setConnectionStep('Connected');
          FastLogger.info(
            'Connected to ${targetDevice.deviceName}',
            category: 'CONNECTION',
          );
          return true;
        } else {
          await sub.cancel();
          socket.destroy();
        }
      } catch (e) {
        _lastConnectionError =
            'Could not reach ${device.deviceName}. Verify both devices are on the same Wi-Fi.';
        FastLogger.error(
          'Connection attempt ${attempt + 1} failed: $e',
          category: 'CONNECTION',
        );
      }
    }

    // All retries exhausted
    _setState(ConnectionState.disconnected);
    return false;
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

    _heartbeatManager.stop();
    _controlLineBuffer.clear();
    _controlSocketSub?.cancel();
    _controlSocketSub = null;
    _connectedDevice = null;
    _connectedDevices.clear();
    _sessionManager.clear();

    fileTransfer.stopReceiver();
    fileTransfer.stopAllSenders();
    fileTransfer.resetNegotiatedChunkSize();
    BackgroundService().showDisconnectionNotification(wasDevice);

    final queue = ServiceRegistry.read(transferQueueProvider);
    for (final item in queue) {
      if (item.status == TransferItemStatus.transferring ||
          item.status == TransferItemStatus.stalled ||
          item.status == TransferItemStatus.recovering) {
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

  void cleanup() {
    disconnect();
    orchestrator.stopDiscovery(stopServer: true);
  }

  @override
  void dispose() {
    cleanup();
    super.dispose();
  }
}
