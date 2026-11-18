import 'package:flutter_test/flutter_test.dart';
import 'package:fastshare/core/security/rate_limiter.dart';

void main() {
  group('RateLimiter Sliding Window', () {
    test('allows requests up to maxAttempts', () {
      final limiter = RateLimiter(maxAttempts: 3, window: const Duration(seconds: 1));
      const key = '192.168.1.100';

      expect(limiter.allow(key), isTrue);
      expect(limiter.allow(key), isTrue);
      expect(limiter.allow(key), isTrue);

      // 4th request exceeds maxAttempts
      expect(limiter.allow(key), isFalse);
    });

    test('isolates rate limits per distinct IP key', () {
      final limiter = RateLimiter(maxAttempts: 2, window: const Duration(seconds: 1));
      const ipA = '192.168.1.1';
      const ipB = '192.168.1.2';

      expect(limiter.allow(ipA), isTrue);
      expect(limiter.allow(ipA), isTrue);
      expect(limiter.allow(ipA), isFalse);

      // ipB should remain allowed
      expect(limiter.allow(ipB), isTrue);
      expect(limiter.allow(ipB), isTrue);
      expect(limiter.allow(ipB), isFalse);
    });

    test('reset clears recorded attempts for a specific key', () {
      final limiter = RateLimiter(maxAttempts: 1, window: const Duration(seconds: 1));
      const ip = '10.0.0.5';

      expect(limiter.allow(ip), isTrue);
      expect(limiter.allow(ip), isFalse);

      limiter.reset(ip);
      expect(limiter.allow(ip), isTrue);
    });
  });
}

