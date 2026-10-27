import 'dart:io';
import 'package:wifi_ftp/core/transfer/protocol_constants.dart';

class AdaptiveTransferConfig {
  final int chunkSize;
  final int parallelStreams;
  final int flushInterval;
  final int receiverHighWaterMark;
  final int receiverLowWaterMark;

  const AdaptiveTransferConfig({
    required this.chunkSize,
    required this.parallelStreams,
    required this.flushInterval,
    required this.receiverHighWaterMark,
    required this.receiverLowWaterMark,
  });

  /// Determine optimal config based on WiFi link speed
  static AdaptiveTransferConfig forLinkSpeed(int linkSpeedMbps, {bool isAndroid = false}) {
    if (linkSpeedMbps < 50) {
      // Weak 2.4GHz or poor signal
      return const AdaptiveTransferConfig(
        chunkSize: 1 * 1024 * 1024, // 1MB
        parallelStreams: 1,
        flushInterval: 512 * 1024, // 512KB
        receiverHighWaterMark: 4 * 1024 * 1024,
        receiverLowWaterMark: 1 * 1024 * 1024,
      );
    } else if (linkSpeedMbps < 200) {
      // Typical 2.4GHz or weak 5GHz
      return AdaptiveTransferConfig(
        chunkSize: 2 * 1024 * 1024, // 2MB
        parallelStreams: isAndroid ? 2 : 3,
        flushInterval: 1 * 1024 * 1024, // 1MB
        receiverHighWaterMark: 8 * 1024 * 1024,
        receiverLowWaterMark: 2 * 1024 * 1024,
      );
    } else if (linkSpeedMbps < 600) {
      // Good 5GHz — target ~25 MB/s
      return AdaptiveTransferConfig(
        chunkSize: 4 * 1024 * 1024, // 4MB
        parallelStreams: isAndroid ? 2 : 4, // >1 is now SAFE (writes are serialized)
        flushInterval: 8 * 1024 * 1024, // 8MB — amortize flush() cost
        receiverHighWaterMark: 48 * 1024 * 1024, // must exceed 2x max chunk
        receiverLowWaterMark: 8 * 1024 * 1024,
      );
    } else if (linkSpeedMbps < 1200) {
      // Strong 5GHz / WiFi 6 — target 25-30 MB/s
      return AdaptiveTransferConfig(
        chunkSize: 8 * 1024 * 1024, // 8MB
        parallelStreams: isAndroid ? 2 : 6,
        flushInterval: 16 * 1024 * 1024, // 16MB
        receiverHighWaterMark: 48 * 1024 * 1024,
        receiverLowWaterMark: 8 * 1024 * 1024,
      );
    } else {
      // WiFi 6E/7 / 6GHz
      return AdaptiveTransferConfig(
        chunkSize: 16 * 1024 * 1024, // 16MB
        parallelStreams: isAndroid ? 3 : 8,
        flushInterval: 32 * 1024 * 1024, // 32MB
        receiverHighWaterMark: 64 * 1024 * 1024, // > 2x 16MB chunk + slack
        receiverLowWaterMark: 16 * 1024 * 1024,
      );
    }
  }

  /// Fallback to protocol defaults when link speed unknown
  static AdaptiveTransferConfig defaults({bool isAndroid = false}) {
    return AdaptiveTransferConfig(
      chunkSize: ProtocolConstants.chunkSize,
      parallelStreams: isAndroid 
          ? ProtocolConstants.parallelStreamsAndroid 
          : ProtocolConstants.parallelStreamsDesktop,
      flushInterval: ProtocolConstants.flushEveryBytes,
      receiverHighWaterMark: 8 * 1024 * 1024,
      receiverLowWaterMark: 2 * 1024 * 1024,
    );
  }
}

/// WiFi link speed detection utility
class WifiLinkSpeed {
  static Future<int?> getLinkSpeedMbps() async {
    if (Platform.isAndroid) {
      return await _getAndroidLinkSpeed();
    } else if (Platform.isWindows) {
      return await _getWindowsLinkSpeed();
    } else if (Platform.isMacOS) {
      return await _getMacOSLinkSpeed();
    } else if (Platform.isLinux) {
      return await _getLinuxLinkSpeed();
    }
    return null;
  }

  static Future<int?> _getAndroidLinkSpeed() async {
    try {
      // Use network_info_plus or platform channel to get link speed
      // For now, return null to use defaults
      // TODO: Implement via platform channel to WifiManager.getConnectionInfo().linkSpeed
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<int?> _getWindowsLinkSpeed() async {
    try {
      // Use netsh wlan show interfaces or GetAdaptersInfo
      final result = await Process.run('netsh', ['wlan', 'show', 'interfaces']);
      if (result.exitCode == 0) {
        final output = result.stdout as String;
        // Parse "Receive rate" or "Transmit rate" 
        final rxMatch = RegExp(r'(?:Receive|Transmit)\s+rate\s*:\s*(\d+)\s*Mbps').firstMatch(output);
        if (rxMatch != null) {
          return int.tryParse(rxMatch.group(1)!);
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<int?> _getMacOSLinkSpeed() async {
    try {
      // Use airport -I or networksetup
      final result = await Process.run('/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport', ['-I']);
      if (result.exitCode == 0) {
        final output = result.stdout as String;
        final match = RegExp(r'lastTxRate:\s*(\d+)').firstMatch(output);
        if (match != null) {
          return int.tryParse(match.group(1)!);
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<int?> _getLinuxLinkSpeed() async {
    try {
      // Use iw dev <interface> link or iwconfig
      final result = await Process.run('iwconfig', []);
      if (result.exitCode == 0) {
        final output = result.stdout as String;
        final match = RegExp(r'Bit Rate[=:]\s*(\d+(?:\.\d+)?)\s*Mb/s').firstMatch(output);
        if (match != null) {
          return double.tryParse(match.group(1)!)?.round();
        }
      }
    } catch (_) {}
    return null;
  }
}