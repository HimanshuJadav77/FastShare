import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:fastshare/core/data/models/device_model.dart';
import 'package:fastshare/core/connectivity/wifi_service.dart';
import 'package:fastshare/core/networking/tcp_server.dart';
import 'package:fastshare/core/transfer/protocol_constants.dart';

class DiscoveryOrchestrator {
  final WifiService wifiService = WifiService();
  final TcpServer tcpServer = TcpServer();

  final StreamController<List<DeviceModel>> _devicesController = StreamController.broadcast();
  StreamSubscription? _wifiSubscription;
  Stream<List<DeviceModel>> get discoveredDevices => _devicesController.stream;
  List<DeviceModel> get currentDevices => wifiService.currentDevices;
  bool get isDiscovering => wifiService.isDiscovering;

  Future<void> startDiscovery(DeviceModel localDevice) async {
    if (wifiService.isDiscovering) {
      debugPrint('[ORCHESTRATOR] Discovery already active.');
      return;
    }
    debugPrint('[ORCHESTRATOR] Starting hybrid discovery...');

    // Start TCP server FIRST so peers can connect to us
    await tcpServer.start(ProtocolConstants.controlPort);

    _wifiSubscription?.cancel();
    // 1. Wi-Fi LAN Discovery (Primary)
    _wifiSubscription = wifiService.discoveredDevices.listen(
      (devices) {
        if (!_devicesController.isClosed) {
          _devicesController.add(devices);
        }
      },
      onError: (err) {
        debugPrint('[ORCHESTRATOR] Stream error: $err');
      },
    );
    await wifiService.startDiscovery(localDevice);

    debugPrint('[ORCHESTRATOR] Discovery active.');
  }

  void stopDiscovery({bool stopServer = false}) {
    _wifiSubscription?.cancel();
    _wifiSubscription = null;
    wifiService.stopDiscovery();
    if (stopServer) {
      tcpServer.stop(forceCloseClients: false);
    }
    if (!_devicesController.isClosed) {
      _devicesController.add(<DeviceModel>[]);
    }
    debugPrint('[ORCHESTRATOR] Discovery stopped.');
  }
}
