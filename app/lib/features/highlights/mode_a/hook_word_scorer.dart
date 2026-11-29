import 'dart:math' as math;

import '../../../core/interfaces/youtube_source.dart';

class HookWindowScore {
  const HookWindowScore({
    required this.score,
    required this.openingHookScore,
    required this.matchedHooks,
    required this.cueCount,
  });

  final double score;
  final double openingHookScore;
  final List<String> matchedHooks;
  final int cueCount;
}

/// Pure-Dart transcript hook-word and pacing scorer.
class HookWordScorer {
  const HookWordScorer();

  static const _strongPhrases = <String, double>{
    'here is why': 0.35,
    "here's why": 0.35,
    'the secret': 0.35,
    'nobody tells you': 0.40,
    'biggest mistake': 0.40,
    'stop doing': 0.35,
    'how to': 0.25,
    'the truth about': 0.35,
    'watch what happens': 0.35,
    'wait until': 0.30,
    'most people': 0.25,
    'game changer': 0.30,
    'step by step': 0.25,
  };

  static const _triggerWords = <String, double>{
    'secret': 0.18,
    'mistake': 0.20,
    'never': 0.14,
    'always': 0.10,
    'why': 0.14,
    'warning': 0.20,
    'shocking': 0.20,
    'proven': 0.16,
    'actually': 0.12,
    'instantly': 0.16,
    'impossible': 0.16,
    'crazy': 0.14,
    'best': 0.12,
    'worst': 0.16,
    'trick': 0.18,
    'hack': 0.18,
    'important': 0.12,
  };

  static final _wordRegex = RegExp(r"[\p{L}\p{M}\p{N}']+", unicode: true);
  static final _numberRegex = RegExp(r'\b\d+\b');

  /// Scores a single caption cue in [0.0, 1.0] and returns matched hook tokens.
  ({double score, List<String> hooks, int wordCount}) scoreCue(
    CaptionCue cue, {
    Map<String, double>? hookPhrases,
    Map<String, double>? triggerWords,
  }) {
    final phrases = (hookPhrases != null && hookPhrases.isNotEmpty)
        ? hookPhrases
        : _strongPhrases;
    final triggers = (triggerWords != null && triggerWords.isNotEmpty)
        ? triggerWords
        : _triggerWords;

    final lower = cue.text.toLowerCase();
    var points = 0.0;
    final matched = <String>[];

    for (final entry in phrases.entries) {
      if (lower.contains(entry.key.toLowerCase())) {
        points += entry.value;
        matched.add(entry.key);
      }
    }

    final words = _wordRegex
        .allMatches(lower)
        .map((m) => m.group(0)!)
        .toList(growable: false);

    for (final w in words) {
      final weight = triggers[w];
      if (weight != null) {
        points += weight;
        if (!matched.contains(w)) {
          matched.add(w);
        }
      }
    }

    if (cue.text.contains('?')) {
      points += 0.20;
    }
    if (cue.text.contains('!')) {
      points += 0.12;
    }
    if (_numberRegex.hasMatch(lower)) {
      points += 0.12;
    }

    final sec = cue.end > cue.start
        ? (cue.end - cue.start).inMilliseconds / 1000.0
        : 0.0;
    if (sec > 0 && words.length >= 4) {
      final wps = words.length / sec;
      if (wps >= 3.2) {
        points += 0.14;
      } else if (wps >= 2.2) {
        points += 0.07;
      }
    }

    return (
      score: points.clamp(0.0, 1.0),
      hooks: matched,
      wordCount: words.length,
    );
  }

  /// Scores all cues overlapping [start]..[end] with an opening-hook bonus.
  HookWindowScore scoreWindow(
    List<CaptionCue> cues,
    Duration start,
    Duration end, {
    Map<String, double>? hookPhrases,
    Map<String, double>? triggerWords,
  }) {
    if (cues.isEmpty || end <= start) {
      return const HookWindowScore(
        score: 0.0,
        openingHookScore: 0.0,
        matchedHooks: [],
        cueCount: 0,
      );
    }

    final openingCutoff = start + const Duration(seconds: 6);
    var totalScore = 0.0;
    var maxCueScore = 0.0;
    var openingMax = 0.0;
    var overlapCount = 0;
    var totalWords = 0;
    final hooks = <String>[];

    for (final cue in cues) {
      if (cue.end <= start || cue.start >= end) {
        continue;
      }
      overlapCount++;
      final result = scoreCue(
        cue,
        hookPhrases: hookPhrases,
        triggerWords: triggerWords,
      );
      totalScore += result.score;
      totalWords += result.wordCount;
      if (result.score > maxCueScore) {
        maxCueScore = result.score;
      }
      if (cue.start < openingCutoff && result.score > openingMax) {
        openingMax = result.score;
      }
      for (final h in result.hooks) {
        if (!hooks.contains(h) && hooks.length < 4) {
          hooks.add(h);
        }
      }
    }

    if (overlapCount == 0) {
      return const HookWindowScore(
        score: 0.0,
        openingHookScore: 0.0,
        matchedHooks: [],
        cueCount: 0,
      );
    }

    final avgScore = totalScore / overlapCount;
    final windowSec = (end - start).inMilliseconds / 1000.0;
    final densityBonus = windowSec > 0
        ? math.min(1.0, (totalWords / windowSec) / 3.0) * 0.20
        : 0.0;

    final combined =
        (0.40 * avgScore +
                0.25 * maxCueScore +
                0.25 * openingMax +
                densityBonus)
            .clamp(0.0, 1.0);

    return HookWindowScore(
      score: combined,
      openingHookScore: openingMax,
      matchedHooks: hooks,
      cueCount: overlapCount,
    );
  }
}
