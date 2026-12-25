import 'dart:io';
import 'package:flutter/services.dart';
import 'package:fastshare/core/transfer/protocol_constants.dart';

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
  static AdaptiveTransferConfig forLinkSpeed(
    int linkSpeedMbps, {
    bool isAndroid = false,
  }) {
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
        flushInterval: 8 * 1024 * 1024, // 8MB
        receiverHighWaterMark: 32 * 1024 * 1024,
        receiverLowWaterMark: 8 * 1024 * 1024,
      );
    } else if (linkSpeedMbps < 600) {
      // Good 5GHz — target 30-40 MB/s
      return AdaptiveTransferConfig(
        chunkSize: 4 * 1024 * 1024, // 4MB
        parallelStreams: isAndroid ? 2 : 4,
        flushInterval: 16 * 1024 * 1024, // 16MB
        receiverHighWaterMark: 48 * 1024 * 1024,
        receiverLowWaterMark: 8 * 1024 * 1024,
      );
    } else if (linkSpeedMbps < 1200) {
      // Strong 5GHz / WiFi 6 — target 35-45 MB/s
      return AdaptiveTransferConfig(
        chunkSize: 8 * 1024 * 1024, // 8MB
        parallelStreams: isAndroid ? 3 : 6,
        flushInterval: 24 * 1024 * 1024, // 24MB
        receiverHighWaterMark: 64 * 1024 * 1024,
        receiverLowWaterMark: 16 * 1024 * 1024,
      );
    } else {
      // WiFi 6E/7 / 6GHz
      return AdaptiveTransferConfig(
        chunkSize: 16 * 1024 * 1024, // 16MB
        parallelStreams: isAndroid ? 4 : 8,
        flushInterval: 32 * 1024 * 1024, // 32MB
        receiverHighWaterMark: 64 * 1024 * 1024,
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
      receiverHighWaterMark: 48 * 1024 * 1024,
      receiverLowWaterMark: 8 * 1024 * 1024,
    );
  }

  /// Create synchronized configuration from a negotiated global chunk size
  static AdaptiveTransferConfig forNegotiatedChunk(
    int negotiatedChunk, {
    bool isAndroid = false,
    String speedMode = 'high',
  }) {
    final int parallel;
    if (speedMode == 'low') {
      parallel = 1;
    } else {
      parallel = isAndroid ? 2 : (negotiatedChunk >= 8 * 1024 * 1024 ? 4 : 3);
    }
    final highWater = (negotiatedChunk * 8).clamp(32 * 1024 * 1024, 64 * 1024 * 1024);
    final lowWater = (negotiatedChunk * 2).clamp(2 * 1024 * 1024, 16 * 1024 * 1024);
    final flush = (negotiatedChunk * 4).clamp(4 * 1024 * 1024, 32 * 1024 * 1024);

    return AdaptiveTransferConfig(
      chunkSize: negotiatedChunk,
      parallelStreams: parallel,
      flushInterval: flush,
      receiverHighWaterMark: highWater,
      receiverLowWaterMark: lowWater,
    );
  }

  /// Dynamically tune streaming concurrency and flush interval to the actual
  /// measured router/hotspot throughput while keeping [lockedChunkSize] stable
  /// for resume compatibility. Prevents overloading weak 2.4GHz routers/hotspots
  /// and saturates high-speed 5GHz/Wi-Fi 6 links smoothly.
  static AdaptiveTransferConfig forMeasuredThroughput(
    double bytesPerSec, {
    required int lockedChunkSize,
    bool isAndroid = false,
  }) {
    final mbps = bytesPerSec / (1024 * 1024);
    final int parallel;
    final int flush;

    if (mbps < 8.0) {
      // Weak 2.4GHz / congested hotspot: single stream, flush every chunk
      parallel = 1;
      flush = lockedChunkSize;
    } else if (mbps < 20.0) {
      // Standard 2.4GHz / phone hotspot: gentle dual stream
      parallel = 2;
      flush = (lockedChunkSize * 2).clamp(4 * 1024 * 1024, 12 * 1024 * 1024);
    } else if (mbps < 35.0) {
      // Good 5GHz router: balanced multi-stream
      parallel = isAndroid ? 2 : 3;
      flush = (lockedChunkSize * 2).clamp(8 * 1024 * 1024, 16 * 1024 * 1024);
    } else {
      // Strong 5GHz / Wi-Fi 6 / Ethernet: saturate link smoothly
      parallel = isAndroid ? 3 : 4;
      flush = (lockedChunkSize * 3).clamp(16 * 1024 * 1024, 32 * 1024 * 1024);
    }

    final highWater = (lockedChunkSize * 8).clamp(32 * 1024 * 1024, 64 * 1024 * 1024);
    final lowWater = (lockedChunkSize * 2).clamp(2 * 1024 * 1024, 16 * 1024 * 1024);

    return AdaptiveTransferConfig(
      chunkSize: lockedChunkSize,
      parallelStreams: parallel,
      flushInterval: flush,
      receiverHighWaterMark: highWater,
      receiverLowWaterMark: lowWater,
    );
  }
}

/// Device chunk size capabilities
class ChunkCapability {
  final int minChunk;
  final int maxChunk;
  final int preferredChunk;

  const ChunkCapability({
    required this.minChunk,
    required this.maxChunk,
    required this.preferredChunk,
  });

  Map<String, dynamic> toJson() => {
    'min_chunk_size': minChunk,
    'max_chunk_size': maxChunk,
    'preferred_chunk_size': preferredChunk,
  };

  factory ChunkCapability.fromJson(Map<String, dynamic> json) {
    return ChunkCapability(
      minChunk: (json['min_chunk_size'] as num?)?.toInt() ?? (1 * 1024 * 1024),
      maxChunk: (json['max_chunk_size'] as num?)?.toInt() ?? (4 * 1024 * 1024),
      preferredChunk: (json['preferred_chunk_size'] as num?)?.toInt() ??
          (json['chunk_size'] as num?)?.toInt() ??
          (4 * 1024 * 1024),
    );
  }
}

/// Smart Global Chunk Negotiator for cross-device compatibility
class ChunkNegotiator {
  static const int minChunkSize = 1 * 1024 * 1024; // 1 MB
  static const int defaultChunkSize = 8 * 1024 * 1024; // 8 MB (40-50 MB/s target)
  static const int maxChunkSizeMobile = 8 * 1024 * 1024; // 8 MB
  static const int maxChunkSizeDesktop = 16 * 1024 * 1024; // 16 MB

  /// Determine local device chunk capabilities based on platform and speed mode
  static ChunkCapability getLocalCapability({int? linkSpeedMbps, String speedMode = 'high'}) {
    final isMobile = Platform.isAndroid || Platform.isIOS;
    if (speedMode == 'low') {
      return const ChunkCapability(
        minChunk: minChunkSize,
        maxChunk: 2 * 1024 * 1024,
        preferredChunk: 1 * 1024 * 1024,
      );
    } else if (speedMode == 'standard') {
      return ChunkCapability(
        minChunk: minChunkSize,
        maxChunk: 4 * 1024 * 1024,
        preferredChunk: isMobile ? 2 * 1024 * 1024 : 4 * 1024 * 1024,
      );
    }

    final maxChunk = isMobile ? maxChunkSizeMobile : maxChunkSizeDesktop;
    int preferred = isMobile ? 4 * 1024 * 1024 : 8 * 1024 * 1024;

    if (linkSpeedMbps != null && linkSpeedMbps > 0) {
      if (linkSpeedMbps < 50) {
        preferred = 1 * 1024 * 1024;
      } else if (linkSpeedMbps < 150) {
        preferred = 2 * 1024 * 1024;
      }
    }

    return ChunkCapability(
      minChunk: minChunkSize,
      maxChunk: maxChunk,
      preferredChunk: preferred.clamp(minChunkSize, maxChunk),
    );
  }

  /// Deterministically negotiate a unified global chunk size supported by BOTH peers
  static int negotiate({
    required ChunkCapability local,
    required int peerMin,
    required int peerMax,
    required int peerPreferred,
  }) {
    // 1. Mutual maximum ceiling: neither peer can exceed what it can buffer
    final effectiveMax = local.maxChunk < peerMax ? local.maxChunk : peerMax;
    final effectiveMin = local.minChunk > peerMin ? local.minChunk : peerMin;

    // 2. Select the optimal match between preferred sizes
    int candidate = local.preferredChunk < peerPreferred ? local.preferredChunk : peerPreferred;

    // 3. Clamp candidate to the mutually supported window
    if (candidate > effectiveMax) candidate = effectiveMax;
    if (candidate < effectiveMin) candidate = effectiveMin;

    // 4. Quantize to clean power-of-2 standard chunk sizes (1MB, 2MB, 4MB, 8MB)
    if (candidate >= 8 * 1024 * 1024) return 8 * 1024 * 1024;
    if (candidate >= 4 * 1024 * 1024) return 4 * 1024 * 1024;
    if (candidate >= 2 * 1024 * 1024) return 2 * 1024 * 1024;
    return 1 * 1024 * 1024;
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

  static const MethodChannel _channel = MethodChannel('com.fastshare/file_path');

  static Future<int?> _getAndroidLinkSpeed() async {
    try {
      final speed = await _channel
          .invokeMethod<int>('getWifiLinkSpeed')
          .timeout(const Duration(milliseconds: 800), onTimeout: () => null);
      if (speed != null && speed > 0) return speed;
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
        final rxMatch = RegExp(
          r'(?:Receive|Transmit)\s+rate\s*:\s*(\d+)\s*Mbps',
        ).firstMatch(output);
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
      final result = await Process.run(
        '/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport',
        ['-I'],
      );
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
        final match = RegExp(
          r'Bit Rate[=:]\s*(\d+(?:\.\d+)?)\s*Mb/s',
        ).firstMatch(output);
        if (match != null) {
          return double.tryParse(match.group(1)!)?.round();
        }
      }
    } catch (_) {}
    return null;
  }
}
