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

/// Validates and repairs GGUF JSON output into typed highlight proposals.
class SlmHighlightSchemaValidator {
  const SlmHighlightSchemaValidator();

  List<RawSlmHighlight> parseAndValidate(
    String rawOutput, {
    required Duration videoDuration,
    required HighlightDetectionConfig config,
  }) {
    final rawItems = _decodeItemsWithRecovery(rawOutput);
    final results = <RawSlmHighlight>[];
    final minDurationMs = config.minClipDuration.inMilliseconds;
    final maxAllowedMs = (config.maxClipDuration.inMilliseconds * 2.0).round();

    for (final item in rawItems) {
      if (item is! Map) {
        continue;
      }
      final map = item.map((k, v) => MapEntry(k.toString(), v));

      final startSec = _parseTimestampSec(
        map['start_sec'] ?? map['startSec'] ?? map['start'] ?? map['from'],
      );
      final endSec = _parseTimestampSec(
        map['end_sec'] ?? map['endSec'] ?? map['end'] ?? map['to'],
      );
      if (startSec == null || endSec == null) {
        continue;
      }

      var rawScore = _parseNum(
        map['score'] ?? map['rating'] ?? map['confidence'],
      );
      if (rawScore == null) {
        rawScore = 0.75;
      } else if (rawScore > 1.0 && rawScore <= 10.0) {
        rawScore = rawScore / 10.0;
      } else if (rawScore > 10.0 && rawScore <= 100.0) {
        rawScore = rawScore / 100.0;
      }

      final rawTitle =
          map['title'] ?? map['hook'] ?? map['headline'] ?? 'Viral Highlight';
      final title = rawTitle is String && rawTitle.trim().isNotEmpty
          ? rawTitle.trim()
          : 'Viral Highlight';

      final rawReason = map['reason'] ?? map['why'] ?? map['explanation'];
      final reason = rawReason is String && rawReason.trim().isNotEmpty
          ? rawReason.trim()
          : 'SLM highlight';

      if (startSec < 0 || endSec <= startSec) {
        continue;
      }
      final start = Duration(milliseconds: (startSec * 1000).round());
      final end = Duration(milliseconds: (endSec * 1000).round());
      if (start >= videoDuration) {
        continue;
      }
      var clampedEnd = end > videoDuration ? videoDuration : end;
      final durMs = (clampedEnd - start).inMilliseconds;
      // Allow short 2s+ spans from small models so SentenceBoundarySnapper can
      // expand them cleanly into [minClipDuration..maxClipDuration].
      if (durMs < 2000 && minDurationMs >= 2000) {
        continue;
      }
      if (durMs > maxAllowedMs && maxAllowedMs > 0) {
        clampedEnd = start + Duration(milliseconds: maxAllowedMs);
      }

      results.add(
        RawSlmHighlight(
          start: start,
          end: clampedEnd,
          score: rawScore.clamp(0.0, 1.0),
          title: title,
          reason: reason,
        ),
      );
    }

    if (results.isEmpty) {
      throw const FormatException(
        'No valid highlight items passed schema validation.',
      );
    }
    return results;
  }

  List<dynamic> _decodeItemsWithRecovery(String rawOutput) {
    final trimmed = rawOutput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Empty SLM output.');
    }

    try {
      final jsonString = _extractJsonPayload(trimmed);
      final decoded = jsonDecode(jsonString);
      return _unwrapList(decoded);
    } on FormatException {
      // Salvage any complete {...} highlight items from truncated output.
      final salvaged = _salvageCompleteObjects(trimmed);
      if (salvaged.isNotEmpty) {
        return salvaged;
      }
      rethrow;
    }
  }

  List<dynamic> _unwrapList(Object? decoded) {
    if (decoded is Map<String, dynamic>) {
      final list =
          decoded['highlights'] ??
          decoded['clips'] ??
          decoded['segments'] ??
          decoded['items'];
      if (list is List<dynamic>) {
        return list;
      }
      // Accept a single highlight object returned directly without wrapper array.
      if (decoded.containsKey('start_sec') || decoded.containsKey('start')) {
        return [decoded];
      }
      throw const FormatException('JSON object missing "highlights" array.');
    }
    if (decoded is List<dynamic>) {
      return decoded;
    }
    throw const FormatException('Expected JSON object or array.');
  }

  /// Extracts every top-level balanced `{...}` item object inside malformed or
  /// token-truncated JSON output from small local models.
  List<Map<String, dynamic>> _salvageCompleteObjects(String raw) {
    final found = <Map<String, dynamic>>[];
    var i = 0;
    while (i < raw.length) {
      if (raw[i] != '{') {
        i++;
        continue;
      }
      var depth = 0;
      var inString = false;
      var escaped = false;
      int? endIdx;
      for (var j = i; j < raw.length; j++) {
        final ch = raw[j];
        if (escaped) {
          escaped = false;
          continue;
        }
        if (ch == '\\' && inString) {
          escaped = true;
          continue;
        }
        if (ch == '"') {
          inString = !inString;
          continue;
        }
        if (!inString) {
          if (ch == '{') {
            depth++;
          } else if (ch == '}') {
            depth--;
            if (depth == 0) {
              endIdx = j;
              break;
            }
          }
        }
      }
      if (endIdx == null) {
        // Outer wrapper `{` may be unclosed when truncated mid-array; advance
        // one character so inner completed `{...}` items can still be salvaged.
        i++;
        continue;
      }
      final candidate = raw.substring(i, endIdx + 1);
      try {
        final parsed = jsonDecode(candidate);
        if (parsed is Map<String, dynamic>) {
          if (parsed.containsKey('highlights') &&
              parsed['highlights'] is List<dynamic>) {
            for (final sub in parsed['highlights'] as List<dynamic>) {
              if (sub is Map<String, dynamic>) {
                found.add(sub);
              }
            }
          } else if (parsed.containsKey('start_sec') ||
              parsed.containsKey('startSec') ||
              parsed.containsKey('start') ||
              parsed.containsKey('from')) {
            found.add(parsed);
          }
        }
      } catch (_) {
        // Skip incomplete/unparseable outer wrapper and inspect inner objects.
      }
      i = parsedInsideWrapper(raw, i, endIdx) ? i + 1 : endIdx + 1;
    }
    return found;
  }

  bool parsedInsideWrapper(String raw, int start, int end) {
    final slice = raw.substring(start, end + 1);
    return slice.contains('"highlights"') || slice.contains('"clips"');
  }

  double? _parseNum(Object? value) {
    if (value is num && value.isFinite) {
      return value.toDouble();
    }
    if (value is String) {
      final cleaned = value.trim().replaceAll(RegExp(r'[^0-9.\-]'), '');
      if (cleaned.isNotEmpty) {
        return double.tryParse(cleaned);
      }
    }
    return null;
  }

  double? _parseTimestampSec(Object? value) {
    if (value is num && value.isFinite) {
      return value.toDouble();
    }
    if (value is String) {
      final s = value.trim();
      if (s.isEmpty) {
        return null;
      }
      final colonParts = s.split(':');
      if (colonParts.length == 2 || colonParts.length == 3) {
        final nums = colonParts.map((p) => double.tryParse(p.trim())).toList();
        if (nums.every((n) => n != null)) {
          if (nums.length == 2) {
            return nums[0]! * 60 + nums[1]!;
          }
          return nums[0]! * 3600 + nums[1]! * 60 + nums[2]!;
        }
      }
      final stripped = s.replaceAll(RegExp(r's$', caseSensitive: false), '');
      return double.tryParse(stripped);
    }
    return null;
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

    if (firstBrace != -1 && (firstBracket == -1 || firstBrace < firstBracket)) {
      startIdx = firstBrace;
      closeChar = '}';
    } else if (firstBracket != -1) {
      startIdx = firstBracket;
      closeChar = ']';
    } else {
      throw const FormatException(
        'No JSON object or array found in SLM output.',
      );
    }

    final endIdx = trimmed.lastIndexOf(closeChar);
    if (endIdx <= startIdx) {
      throw const FormatException('Unterminated JSON payload in SLM output.');
    }

    return trimmed.substring(startIdx, endIdx + 1);
  }
}
