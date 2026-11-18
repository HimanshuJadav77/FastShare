import 'package:fastshare/core/utilities/fast_logger.dart';

/// Lightweight in-memory rate limiter with sliding window semantics.
/// Used to throttle rapid connection requests, port scans, and discovery storms.
class RateLimiter {
  final int maxAttempts;
  final Duration window;
  final Map<String, List<DateTime>> _attempts = {};

  RateLimiter({
    this.maxAttempts = 5,
    this.window = const Duration(seconds: 10),
  });

  /// Checks if an action from [key] (e.g. IP address) is allowed.
  /// Records the timestamp if allowed, or logs a warning if rate limited.
  bool allow(String key) {
    final now = DateTime.now();
    final cutoff = now.subtract(window);

    final timestamps = _attempts.putIfAbsent(key, () => []);
    timestamps.removeWhere((t) => t.isBefore(cutoff));

    if (timestamps.length >= maxAttempts) {
      FastLogger.warning(
        'Rate limit exceeded for $key (${timestamps.length}/$maxAttempts in ${window.inSeconds}s)',
        category: 'SECURITY',
      );
      return false;
    }

    timestamps.add(now);
    return true;
  }

  /// Clears tracked history for a specific key
  void reset(String key) {
    _attempts.remove(key);
  }

  /// Clears all tracked history
  void clearAll() {
    _attempts.clear();
  }
}

