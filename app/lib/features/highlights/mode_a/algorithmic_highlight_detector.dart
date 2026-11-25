import 'dart:isolate';

import '../../../core/interfaces/highlight_detector.dart';
import 'sliding_window_scorer.dart';

/// Mode A algorithmic [HighlightDetector] executing inside a background isolate.
class AlgorithmicHighlightDetector implements HighlightDetector {
  const AlgorithmicHighlightDetector({
    this.scorer = const SlidingWindowScorer(),
  });

  final SlidingWindowScorer scorer;

  @override
  HighlightMode get mode => HighlightMode.algorithmic;

  /// Synchronous pure-Dart entry point useful in unit tests and isolate calls.
  List<HighlightCandidate> detectSync(HighlightDetectionInput input) {
    return scorer.scoreAndSelect(input);
  }

  @override
  Future<List<HighlightCandidate>> detect(HighlightDetectionInput input) {
    return Isolate.run(() => const SlidingWindowScorer().scoreAndSelect(input));
  }
}
