import 'dart:developer' as dev;

import 'package:flutter/foundation.dart';

/// Lightweight structured logger for tracing warnings and errors without exposing secrets.
class AppLogger {
  const AppLogger._();

  static void info(String tag, String message) {
    _emit('INFO', tag, message);
  }

  static void warn(String tag, String message, [Object? error]) {
    final full = error != null ? '$message | $error' : message;
    _emit('WARN', tag, full, level: 900);
  }

  static void error(
    String tag,
    String message, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    final full = error != null ? '$message | $error' : message;
    _emit(
      'ERROR',
      tag,
      full,
      level: 1000,
      error: error,
      stackTrace: stackTrace,
    );
  }

  static void _emit(
    String severity,
    String tag,
    String message, {
    int level = 800,
    Object? error,
    StackTrace? stackTrace,
  }) {
    final formatted = '[$severity][$tag] $message';
    dev.log(
      formatted,
      name: 'ClipForge.$tag',
      level: level,
      error: error,
      stackTrace: stackTrace,
    );
    if (kDebugMode) {
      debugPrint(formatted);
    }
  }
}
