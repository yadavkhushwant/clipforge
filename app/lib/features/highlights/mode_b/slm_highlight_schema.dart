import 'dart:convert';

import '../../../core/interfaces/highlight_detector.dart';

class RawSlmHighlight {
  const RawSlmHighlight({
    required this.start,
    required this.end,
    required this.score,
    required this.title,
    required this.reason,
  });

  final Duration start;
  final Duration end;
  final double score;
  final String title;
  final String reason;
}

/// Strictly validates GGUF JSON output into typed highlight proposals.
class SlmHighlightSchemaValidator {
  const SlmHighlightSchemaValidator();

  List<RawSlmHighlight> parseAndValidate(
    String rawOutput, {
    required Duration videoDuration,
    required HighlightDetectionConfig config,
  }) {
    final jsonString = _extractJsonPayload(rawOutput);
    final decoded = jsonDecode(jsonString);

    List<dynamic> rawItems;
    if (decoded is Map<String, dynamic>) {
      final list = decoded['highlights'];
      if (list is! List<dynamic>) {
        throw const FormatException('JSON object missing "highlights" array.');
      }
      rawItems = list;
    } else if (decoded is List<dynamic>) {
      rawItems = decoded;
    } else {
      throw const FormatException('Expected JSON object or array.');
    }

    final minMs = (config.minClipDuration.inMilliseconds * 0.5).round();
    final maxMs = (config.maxClipDuration.inMilliseconds * 1.35).round();
    final results = <RawSlmHighlight>[];

    for (final item in rawItems) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Each highlight entry must be a JSON object.');
      }
      final startSec = _requireNum(item['start_sec'], 'start_sec').toDouble();
      final endSec = _requireNum(item['end_sec'], 'end_sec').toDouble();
      final score = _requireNum(item['score'], 'score').toDouble();
      final title = item['title'];
      if (title is! String || title.trim().isEmpty) {
        throw const FormatException('Highlight "title" must be a non-empty string.');
      }
      final reason = item['reason'] is String
          ? (item['reason'] as String).trim()
          : 'SLM highlight';

      if (startSec < 0 || endSec <= startSec) {
        continue;
      }
      final start = Duration(milliseconds: (startSec * 1000).round());
      final end = Duration(milliseconds: (endSec * 1000).round());
      if (end > videoDuration + const Duration(seconds: 1)) {
        continue;
      }
      final clampedEnd = end > videoDuration ? videoDuration : end;
      final durMs = (clampedEnd - start).inMilliseconds;
      if (durMs < minMs || durMs > maxMs) {
        continue;
      }

      results.add(
        RawSlmHighlight(
          start: start,
          end: clampedEnd,
          score: score.clamp(0.0, 1.0),
          title: title.trim(),
          reason: reason.isEmpty ? 'SLM highlight' : reason,
        ),
      );
    }

    if (results.isEmpty) {
      throw const FormatException('No valid highlight items passed schema validation.');
    }
    return results;
  }

  num _requireNum(Object? value, String field) {
    if (value is num && value.isFinite) {
      return value;
    }
    throw FormatException('Field "$field" must be a finite number.');
  }

  String _extractJsonPayload(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Empty SLM output.');
    }

    final fenceMatch = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (fenceMatch != null) {
      trimmed = fenceMatch.group(1)!.trim();
    }

    final firstBrace = trimmed.indexOf('{');
    final firstBracket = trimmed.indexOf('[');
    int startIdx;
    String closeChar;

    if (firstBrace != -1 &&
        (firstBracket == -1 || firstBrace < firstBracket)) {
      startIdx = firstBrace;
      closeChar = '}';
    } else if (firstBracket != -1) {
      startIdx = firstBracket;
      closeChar = ']';
    } else {
      throw const FormatException('No JSON object or array found in SLM output.');
    }

    final endIdx = trimmed.lastIndexOf(closeChar);
    if (endIdx <= startIdx) {
      throw const FormatException('Unterminated JSON payload in SLM output.');
    }

    return trimmed.substring(startIdx, endIdx + 1);
  }
}
