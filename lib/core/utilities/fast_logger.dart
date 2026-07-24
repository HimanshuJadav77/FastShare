import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';

enum LogLevel { debug, info, warning, error }

class FastLogger {
  static void log(String message, {String category = 'APP', LogLevel level = LogLevel.info, Object? error, StackTrace? stackTrace}) {
    if (kReleaseMode && level == LogLevel.debug) return;

    final timestamp = DateTime.now().toIso8601String().substring(11, 23);
    final prefix = '[$timestamp][$category][${level.name.toUpperCase()}]';
    final fullMsg = '$prefix $message';

    if (kDebugMode) {
      debugPrint(fullMsg);
      if (error != null) debugPrint('   Error: $error');
      if (stackTrace != null) debugPrint('   StackTrace: $stackTrace');
    }

    developer.log(
      message,
      name: category,
      level: _levelToInt(level),
      error: error,
      stackTrace: stackTrace,
    );
  }

  static void debug(String message, {String category = 'DEBUG'}) =>
      log(message, category: category, level: LogLevel.debug);

  static void info(String message, {String category = 'INFO'}) =>
      log(message, category: category, level: LogLevel.info);

  static void warning(String message, {String category = 'WARN', Object? error}) =>
      log(message, category: category, level: LogLevel.warning, error: error);

  static void error(String message, {String category = 'ERROR', Object? error, StackTrace? stackTrace}) =>
      log(message, category: category, level: LogLevel.error, error: error, stackTrace: stackTrace);

  static int _levelToInt(LogLevel level) {
    switch (level) {
      case LogLevel.debug: return 500;
      case LogLevel.info: return 800;
      case LogLevel.warning: return 900;
      case LogLevel.error: return 1000;
    }
  }
}
