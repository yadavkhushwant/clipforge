import 'dart:math' as math;
import 'dart:typed_data';

/// Normalized visual scene-change timeline.
class SceneTimeline {
  const SceneTimeline({required this.binDuration, required this.scores});

  static const empty = SceneTimeline(
    binDuration: Duration(seconds: 1),
    scores: [],
  );

  final Duration binDuration;
  final List<double> scores;

  bool get isEmpty => scores.isEmpty;

  /// Scores visual change intensity across [start]..[end].
  double scoreWindow(Duration start, Duration end) {
    if (scores.isEmpty || binDuration.inMicroseconds <= 0 || end <= start) {
      return 0.0;
    }
    final startIdx = (start.inMicroseconds ~/ binDuration.inMicroseconds).clamp(
      0,
      scores.length - 1,
    );
    final endIdx = ((end.inMicroseconds - 1) ~/ binDuration.inMicroseconds)
        .clamp(startIdx, scores.length - 1);

    var sum = 0.0;
    var peak = 0.0;
    final count = endIdx - startIdx + 1;
    for (var i = startIdx; i <= endIdx; i++) {
      final s = scores[i];
      sum += s;
      if (s > peak) {
        peak = s;
      }
    }
    final avg = sum / count;
    return (0.60 * avg + 0.40 * peak).clamp(0.0, 1.0);
  }
}

/// Pure-Dart scene-change detector working on luma frames, timestamps, or timelines.
class SceneDetector {
  const SceneDetector();

  /// Computes normalized frame-to-frame luma difference spikes binned by [binDuration].
  SceneTimeline analyzeLumaFrames(
    List<Uint8List> frames, {
    required double fps,
    Duration binDuration = const Duration(seconds: 1),
  }) {
    if (frames.length < 2 || fps <= 0 || binDuration.inMicroseconds <= 0) {
      return SceneTimeline.empty;
    }

    final totalSeconds = frames.length / fps;
    final binSeconds =
        binDuration.inMicroseconds / Duration.microsecondsPerSecond;
    final binCount = math.max(1, (totalSeconds / binSeconds).ceil());
    final binPeaks = List<double>.filled(binCount, 0.0);

    for (var i = 1; i < frames.length; i++) {
      final prev = frames[i - 1];
      final curr = frames[i];
      final len = math.min(prev.length, curr.length);
      if (len == 0) {
        continue;
      }

      // Stride sampling keeps frame diff fast for high-res frames.
      final stride = math.max(1, len ~/ 512);
      var diffSum = 0;
      var samples = 0;
      for (var p = 0; p < len; p += stride) {
        diffSum += (curr[p] - prev[p]).abs();
        samples++;
      }
      final meanDiff = samples > 0 ? diffSum / (samples * 255.0) : 0.0;
      final timestampSeconds = i / fps;
      final binIdx = (timestampSeconds / binSeconds).floor().clamp(
        0,
        binCount - 1,
      );
      if (meanDiff > binPeaks[binIdx]) {
        binPeaks[binIdx] = meanDiff;
      }
    }

    return fromNormalizedTimeline(binPeaks, binDuration: binDuration);
  }

  /// Builds a [SceneTimeline] from known scene-cut timestamps.
  SceneTimeline fromCutTimestamps(
    List<Duration> cuts, {
    required Duration totalDuration,
    Duration binDuration = const Duration(seconds: 1),
  }) {
    if (totalDuration <= Duration.zero || binDuration <= Duration.zero) {
      return SceneTimeline.empty;
    }
    final binCount = math.max(
      1,
      (totalDuration.inMicroseconds / binDuration.inMicroseconds).ceil(),
    );
    final bins = List<double>.filled(binCount, 0.0);
    for (final cut in cuts) {
      if (cut < Duration.zero || cut >= totalDuration) {
        continue;
      }
      final idx = (cut.inMicroseconds ~/ binDuration.inMicroseconds).clamp(
        0,
        binCount - 1,
      );
      bins[idx] = (bins[idx] + 1.0).clamp(0.0, 3.0);
    }
    return fromNormalizedTimeline(bins, binDuration: binDuration);
  }

  SceneTimeline fromNormalizedTimeline(
    List<double> raw, {
    Duration binDuration = const Duration(seconds: 1),
  }) {
    if (raw.isEmpty) {
      return SceneTimeline.empty;
    }
    var maxVal = 0.0;
    for (final v in raw) {
      if (v > maxVal) {
        maxVal = v;
      }
    }
    if (maxVal <= 0) {
      return SceneTimeline(
        binDuration: binDuration,
        scores: List<double>.filled(raw.length, 0.0),
      );
    }
    return SceneTimeline(
      binDuration: binDuration,
      scores: raw.map((v) => (v / maxVal).clamp(0.0, 1.0)).toList(),
    );
  }
}
