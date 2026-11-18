import 'package:flutter_test/flutter_test.dart';
import 'package:fastshare/core/networking/heartbeat_manager.dart';

void main() {
  group('HeartbeatManager', () {
    test('initializes with zero failures and isRunning false', () {
      bool timeoutCalled = false;
      final heartbeat = HeartbeatManager(
        maxFailures: 3,
        onTimeout: () => timeoutCalled = true,
      );

      expect(heartbeat.isRunning, isFalse);
      expect(heartbeat.failureCount, equals(0));
      expect(timeoutCalled, isFalse);
    });

    test('recordFailure increments failure count and triggers timeout when reaching maxFailures', () {
      bool timeoutCalled = false;
      final heartbeat = HeartbeatManager(
        maxFailures: 2,
        onTimeout: () => timeoutCalled = true,
      );

      heartbeat.recordFailure();
      expect(heartbeat.failureCount, equals(1));
      expect(timeoutCalled, isFalse);

      heartbeat.recordFailure();
      expect(timeoutCalled, isTrue);
    });

    test('resetFailures clears the consecutive failure counter', () {
      final heartbeat = HeartbeatManager(
        maxFailures: 3,
        onTimeout: () {},
      );

      heartbeat.recordFailure();
      heartbeat.recordFailure();
      expect(heartbeat.failureCount, equals(2));

      heartbeat.resetFailures();
      expect(heartbeat.failureCount, equals(0));
    });

    test('stop clears timer and resets failure count', () {
      final heartbeat = HeartbeatManager(
        maxFailures: 2,
        onTimeout: () {},
      );

      heartbeat.recordFailure();
      expect(heartbeat.failureCount, equals(1));

      heartbeat.stop();
      expect(heartbeat.failureCount, equals(0));
      expect(heartbeat.isRunning, isFalse);
    });

    test('recordFailure suppresses failure and timeout when isTransferActive returns true', () {
      bool timeoutCalled = false;
      bool transferActive = true;
      final heartbeat = HeartbeatManager(
        maxFailures: 2,
        onTimeout: () => timeoutCalled = true,
        isTransferActive: () => transferActive,
      );

      heartbeat.recordFailure();
      heartbeat.recordFailure();
      expect(heartbeat.failureCount, equals(0));
      expect(timeoutCalled, isFalse);

      transferActive = false;
      heartbeat.recordFailure();
      expect(heartbeat.failureCount, equals(1));
      heartbeat.recordFailure();
      expect(timeoutCalled, isTrue);
    });

    test('recordFailure suppresses failure when isTransferAdvancing is true but counts failures when false', () {
      bool timeoutCalled = false;
      bool transferAdvancing = true;
      final heartbeat = HeartbeatManager(
        maxFailures: 2,
        onTimeout: () => timeoutCalled = true,
        isTransferAdvancing: () => transferAdvancing,
      );

      heartbeat.recordFailure();
      expect(heartbeat.failureCount, equals(0));
      expect(timeoutCalled, isFalse);

      transferAdvancing = false;
      heartbeat.recordFailure();
      expect(heartbeat.failureCount, equals(1));
      heartbeat.recordFailure();
      expect(timeoutCalled, isTrue);
    });
  });
}

