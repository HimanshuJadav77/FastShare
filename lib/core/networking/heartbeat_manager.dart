import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';

/// Monitors active data-plane throughput to distinguish active data transfer
/// from genuine control-plane disconnection.
class DataPlaneMonitor {
  final Map<String, int> _lastActivity = {};

  void recordActivity(String fileId) {
    _lastActivity[fileId] = DateTime.now().millisecondsSinceEpoch;
  }

  bool hasRecentActivity([Duration threshold = const Duration(seconds: 30)]) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _lastActivity.values.any((ms) => now - ms < threshold.inMilliseconds);
  }

  void remove(String fileId) {
    _lastActivity.remove(fileId);
  }

  void clear() {
    _lastActivity.clear();
  }
}

/// Handles keep-alive ping intervals and disconnection detection over control sockets.
class HeartbeatManager {
  final Duration interval;
  final int maxFailures;
  final VoidCallback onTimeout;
  final DataPlaneMonitor? dataPlane;
  final bool Function()? isTransferAdvancing;
  final bool Function()? isTransferActive;

  Timer? _timer;
  int _failures = 0;
  bool _awaitingPong = false;

  HeartbeatManager({
    this.interval = const Duration(seconds: 5),
    this.maxFailures = 4,
    required this.onTimeout,
    this.dataPlane,
    this.isTransferAdvancing,
    this.isTransferActive,
  });

  /// Whether the heartbeat timer is actively pulsing.
  bool get isRunning => _timer != null;

  /// Number of consecutive heartbeat failures.
  int get failureCount => _failures;

  bool get _isHealthy {
    final dataHealthy = dataPlane?.hasRecentActivity() ?? false;
    final advancing = isTransferAdvancing?.call() ?? false;
    final active = isTransferActive?.call() ?? false;
    return dataHealthy || advancing || active;
  }

  /// Starts pulsing PING messages across the given control [socket].
  void start(Socket socket) {
    stop();
    _failures = 0;
    _awaitingPong = false;
    _timer = Timer.periodic(interval, (_) {
      // If previous PING went unacknowledged, check if data plane is busy
      if (_awaitingPong) {
        if (_isHealthy) {
          // Data is actively moving on data plane; link is operational
          _failures = 0;
          _awaitingPong = false;
        } else {
          _failures++;
          FastLogger.warning(
            'Heartbeat unacknowledged ($_failures/$maxFailures)',
            category: 'HEARTBEAT',
          );
          if (_failures >= maxFailures) {
            stop();
            onTimeout();
            return;
          }
        }
      }

      try {
        socket.write('${jsonEncode({'type': 'PING'})}\n');
        _awaitingPong = true;
      } catch (e) {
        if (_isHealthy) {
          _failures = 0;
          return;
        }

        _failures++;
        FastLogger.warning(
          'Heartbeat failure ($_failures/$maxFailures): $e',
          category: 'HEARTBEAT',
        );
        if (_failures >= maxFailures) {
          stop();
          onTimeout();
        }
      }
    });
  }

  /// Manually registers a failure (e.g. if an expected PONG or response timed out).
  void recordFailure() {
    if (_isHealthy) {
      _failures = 0;
      return;
    }
    _failures++;
    if (_failures >= maxFailures) {
      stop();
      onTimeout();
    }
  }

  /// Resets failure counter upon receiving valid communication from peer.
  void resetFailures() {
    _failures = 0;
    _awaitingPong = false;
  }

  /// Alias for receiving a pong response
  void onPongReceived() => resetFailures();

  /// Stops the heartbeat timer and resets failures.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _failures = 0;
    _awaitingPong = false;
  }
}
