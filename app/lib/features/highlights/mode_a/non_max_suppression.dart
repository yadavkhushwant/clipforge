import 'dart:math' as math;

import '../../../core/interfaces/highlight_detector.dart';

/// Removes overlapping highlight windows, preserving the highest-ranked clips.
class NonMaxSuppression {
  const NonMaxSuppression();

  List<HighlightCandidate> suppress(
    List<HighlightCandidate> candidates, {
    double iouThreshold = 0.35,
    double containmentThreshold = 0.70,
    int maxClips = 5,
  }) {
    if (candidates.isEmpty || maxClips <= 0) {
      return const [];
    }

    final sorted = List<HighlightCandidate>.from(candidates)
      ..sort((a, b) => b.score.compareTo(a.score));

    final kept = <HighlightCandidate>[];
    for (final candidate in sorted) {
      if (candidate.end <= candidate.start) {
        continue;
      }
      final overlaps = kept.any(
        (existing) => _shouldSuppress(
          existing,
          candidate,
          iouThreshold: iouThreshold,
          containmentThreshold: containmentThreshold,
        ),
      );
      if (!overlaps) {
        kept.add(candidate);
        if (kept.length >= maxClips) {
          break;
        }
      }
    }
    return kept;
  }

  bool _shouldSuppress(
    HighlightCandidate a,
    HighlightCandidate b, {
    required double iouThreshold,
    required double containmentThreshold,
  }) {
    final interStart = math.max(a.start.inMicroseconds, b.start.inMicroseconds);
    final interEnd = math.min(a.end.inMicroseconds, b.end.inMicroseconds);
    final intersection = math.max(0, interEnd - interStart);
    if (intersection == 0) {
      return false;
    }

    final lenA = a.duration.inMicroseconds;
    final lenB = b.duration.inMicroseconds;
    final union = lenA + lenB - intersection;
    final iou = union > 0 ? intersection / union : 0.0;
    final minLen = math.min(lenA, lenB);
    final containment = minLen > 0 ? intersection / minLen : 0.0;

    return iou >= iouThreshold || containment >= containmentThreshold;
  }
}
