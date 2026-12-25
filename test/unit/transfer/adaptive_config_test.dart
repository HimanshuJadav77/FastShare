import 'package:flutter_test/flutter_test.dart';
import 'package:fastshare/core/transfer/adaptive_config.dart';

void main() {
  group('AdaptiveTransferConfig Link Speed Heuristics', () {
    test('allocates conservative 1MB chunk on weak <50Mbps connection', () {
      final config = AdaptiveTransferConfig.forLinkSpeed(30);
      expect(config.chunkSize, equals(1024 * 1024));
      expect(config.parallelStreams, equals(1));
    });

    test('scales to 2MB chunks on typical 150Mbps connection', () {
      final configAndroid = AdaptiveTransferConfig.forLinkSpeed(150, isAndroid: true);
      expect(configAndroid.chunkSize, equals(2 * 1024 * 1024));
      expect(configAndroid.parallelStreams, equals(2));

      final configDesktop = AdaptiveTransferConfig.forLinkSpeed(150, isAndroid: false);
      expect(configDesktop.parallelStreams, equals(3));
    });

    test('scales up to 4MB chunks on fast 500Mbps 5GHz Wi-Fi', () {
      final config = AdaptiveTransferConfig.forLinkSpeed(500, isAndroid: false);
      expect(config.chunkSize, equals(4 * 1024 * 1024));
      expect(config.parallelStreams, equals(4));
    });

    test('scales up on Wi-Fi 6 links >=1200Mbps', () {
      final config = AdaptiveTransferConfig.forLinkSpeed(1400, isAndroid: false);
      expect(config.chunkSize, equals(16 * 1024 * 1024));
      expect(config.parallelStreams, equals(8));
    });

    test('ensures receiver high-water mark exceeds chunk size to prevent deadlock', () {
      final config = AdaptiveTransferConfig.defaults();
      expect(config.receiverHighWaterMark, greaterThan(config.chunkSize));
    });
  });

  group('ChunkNegotiator Smart Handshake', () {
    test('negotiates mutual ceiling between mobile and desktop', () {
      const mobileCap = ChunkCapability(
        minChunk: 1024 * 1024,
        maxChunk: 4 * 1024 * 1024,
        preferredChunk: 4 * 1024 * 1024,
      );
      const desktopCap = ChunkCapability(
        minChunk: 1024 * 1024,
        maxChunk: 8 * 1024 * 1024,
        preferredChunk: 8 * 1024 * 1024,
      );

      final negotiated = ChunkNegotiator.negotiate(
        local: desktopCap,
        peerMin: mobileCap.minChunk,
        peerMax: mobileCap.maxChunk,
        peerPreferred: mobileCap.preferredChunk,
      );

      // Desktop prefers 8MB, but Mobile max ceiling is 4MB -> Must safely negotiate to 4MB for both!
      expect(negotiated, equals(4 * 1024 * 1024));
    });

    test('negotiates 8MB between two powerful desktop devices', () {
      const desktop1 = ChunkCapability(
        minChunk: 1024 * 1024,
        maxChunk: 8 * 1024 * 1024,
        preferredChunk: 8 * 1024 * 1024,
      );
      const desktop2 = ChunkCapability(
        minChunk: 1024 * 1024,
        maxChunk: 8 * 1024 * 1024,
        preferredChunk: 8 * 1024 * 1024,
      );

      final negotiated = ChunkNegotiator.negotiate(
        local: desktop1,
        peerMin: desktop2.minChunk,
        peerMax: desktop2.maxChunk,
        peerPreferred: desktop2.preferredChunk,
      );

      expect(negotiated, equals(8 * 1024 * 1024));
    });

    test('forNegotiatedChunk synchronizes parallel streams and watermarks', () {
      final config = AdaptiveTransferConfig.forNegotiatedChunk(4 * 1024 * 1024, isAndroid: true);
      expect(config.chunkSize, equals(4 * 1024 * 1024));
      expect(config.parallelStreams, equals(2));
      expect(config.receiverHighWaterMark, greaterThanOrEqualTo(32 * 1024 * 1024));
      expect(config.receiverLowWaterMark, equals(8 * 1024 * 1024));
    });

    test('forMeasuredThroughput scales down on weak hotspot and scales up on fast router', () {
      const lockedChunk = 4 * 1024 * 1024;
      final weak = AdaptiveTransferConfig.forMeasuredThroughput(
        5 * 1024 * 1024,
        lockedChunkSize: lockedChunk,
        isAndroid: true,
      );
      expect(weak.chunkSize, equals(lockedChunk));
      expect(weak.parallelStreams, equals(1));
      expect(weak.flushInterval, equals(lockedChunk));

      final fast = AdaptiveTransferConfig.forMeasuredThroughput(
        42 * 1024 * 1024,
        lockedChunkSize: lockedChunk,
        isAndroid: false,
      );
      expect(fast.chunkSize, equals(lockedChunk));
      expect(fast.parallelStreams, equals(4));
      expect(fast.flushInterval, greaterThanOrEqualTo(16 * 1024 * 1024));
    });
  });
}
