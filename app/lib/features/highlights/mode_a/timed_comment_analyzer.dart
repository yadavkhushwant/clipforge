import 'dart:math' as math;

import '../../../core/interfaces/youtube_source.dart';

class TimedCommentTimeline {
  const TimedCommentTimeline({
    required this.scores,
    required this.binDuration,
    required this.mentionCount,
  });

  final List<double> scores;
  final Duration binDuration;
  final int mentionCount;

  bool get isEmpty => scores.isEmpty || mentionCount == 0;

  double scoreWindow(Duration start, Duration end) {
    if (isEmpty || end <= start) {
      return 0.0;
    }
    final binMs = binDuration.inMilliseconds;
    if (binMs <= 0) {
      return 0.0;
    }
    final iStart = (start.inMilliseconds ~/ binMs).clamp(0, scores.length - 1);
    final iEnd = ((end.inMilliseconds - 1) ~/ binMs).clamp(
      iStart,
      scores.length - 1,
    );

    var peak = 0.0;
    var sum = 0.0;
    var count = 0;
    for (var i = iStart; i <= iEnd; i++) {
      final v = scores[i];
      if (v > peak) {
        peak = v;
      }
      sum += v;
      count++;
    }
    if (count == 0) {
      return 0.0;
    }
    final mean = sum / count;
    return (0.65 * peak + 0.35 * mean).clamp(0.0, 1.0);
  }
}

/// Extracts `mm:ss` and `hh:mm:ss` timestamps from top YouTube comments and
/// converts them into a normalized engagement timeline.
class TimedCommentAnalyzer {
  const TimedCommentAnalyzer();

  static final _timestampRegex = RegExp(
    r'\b(?:(\d{1,2}):)?(\d{1,2}):(\d{2})\b',
  );

  TimedCommentTimeline analyze({
    required List<VideoComment> comments,
    required Duration videoDuration,
    Duration binDuration = const Duration(seconds: 1),
  }) {
    final totalSec = videoDuration.inSeconds;
    if (comments.isEmpty || totalSec <= 0) {
      return TimedCommentTimeline(
        scores: const [],
        binDuration: binDuration,
        mentionCount: 0,
      );
    }

    final raw = List<double>.filled(totalSec, 0.0);
    var mentions = 0;

    for (final comment in comments) {
      final weight =
          1.0 +
          math.log(1 + math.max(0, comment.likeCount)) +
          (comment.isHearted ? 1.5 : 0.0) +
          math.min(10, math.max(0, comment.replyCount)) * 0.25;

      final matches = _timestampRegex.allMatches(comment.text);
      final seenSecInComment = <int>{};
      for (final m in matches) {
        final hours = m.group(1) != null ? int.tryParse(m.group(1)!) ?? 0 : 0;
        final mins = int.tryParse(m.group(2)!) ?? 0;
        final secs = int.tryParse(m.group(3)!) ?? 0;
        if (mins >= 60 && hours > 0) {
          continue;
        }
        if (secs >= 60) {
          continue;
        }
        final sec = hours * 3600 + mins * 60 + secs;
        if (sec < 0 || sec >= totalSec || !seenSecInComment.add(sec)) {
          continue;
        }
        mentions++;
        // Spread engagement across [-3s .. +14s] around the commented start time.
        final winStart = math.max(0, sec - 3);
        final winEnd = math.min(totalSec - 1, sec + 14);
        for (var t = winStart; t <= winEnd; t++) {
          final decay = t < sec ? 0.6 : (1.0 - ((t - sec) / 18.0) * 0.5);
          raw[t] += weight * decay;
        }
      }
    }

    if (mentions == 0) {
      return TimedCommentTimeline(
        scores: const [],
        binDuration: binDuration,
        mentionCount: 0,
      );
    }

    final maxVal = raw.fold<double>(0.0, (a, b) => a > b ? a : b);
    final normalized = maxVal > 0
        ? raw.map((v) => (v / maxVal).clamp(0.0, 1.0)).toList(growable: false)
        : raw;

    return TimedCommentTimeline(
      scores: normalized,
      binDuration: binDuration,
      mentionCount: mentions,
    );
  }
}
