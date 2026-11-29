import 'dart:math' as math;

import '../../../core/interfaces/highlight_detector.dart';
import '../../../core/interfaces/youtube_source.dart';
import 'audio_analyzer.dart';
import 'hook_word_scorer.dart';
import 'non_max_suppression.dart';
import 'scene_detector.dart';
import 'sentence_boundary_snapper.dart';
import 'timed_comment_analyzer.dart';

/// Scans sliding windows over multi-modal signals, snaps bounds, and runs NMS.
class SlidingWindowScorer {
  const SlidingWindowScorer({
    this.audioAnalyzer = const AudioAnalyzer(),
    this.sceneDetector = const SceneDetector(),
    this.hookScorer = const HookWordScorer(),
    this.timedCommentAnalyzer = const TimedCommentAnalyzer(),
    this.snapper = const SentenceBoundarySnapper(),
    this.nms = const NonMaxSuppression(),
  });

  final AudioAnalyzer audioAnalyzer;
  final SceneDetector sceneDetector;
  final HookWordScorer hookScorer;
  final TimedCommentAnalyzer timedCommentAnalyzer;
  final SentenceBoundarySnapper snapper;
  final NonMaxSuppression nms;

  List<HighlightCandidate> scoreAndSelect(HighlightDetectionInput input) {
    final cfg = input.config;
    final total = input.videoDuration;
    if (total <= Duration.zero) {
      return const [];
    }

    final captions = input.captions.isNotEmpty
        ? input.captions
        : _fallbackCuesFromTranscript(input.transcriptText, total);

    final audioTimeline = audioAnalyzer.fromNormalizedTimeline(
      input.audioRmsTimeline,
      binDuration: input.audioBinDuration,
    );
    final sceneTimeline = sceneDetector.fromNormalizedTimeline(
      input.sceneChangeTimeline,
      binDuration: input.sceneBinDuration,
    );
    final commentTimeline = timedCommentAnalyzer.analyze(
      comments: input.timedComments,
      videoDuration: total,
    );

    final effectiveMin = total < cfg.minClipDuration
        ? total
        : cfg.minClipDuration;
    final effectiveMax = total < cfg.maxClipDuration
        ? total
        : cfg.maxClipDuration;
    final candidateDurations = _buildTargetDurations(
      effectiveMin,
      effectiveMax,
    );
    final step = cfg.windowStep > Duration.zero
        ? cfg.windowStep
        : const Duration(seconds: 5);

    final rawCandidates = <HighlightCandidate>[];

    for (final winDur in candidateDurations) {
      for (var start = Duration.zero; start + winDur <= total; start += step) {
        final rawEnd = start + winDur;
        final scored = _scoreWindow(
          start: start,
          end: rawEnd,
          captions: captions,
          audioTimeline: audioTimeline,
          sceneTimeline: sceneTimeline,
          commentTimeline: commentTimeline,
          config: cfg,
        );
        rawCandidates.add(
          HighlightCandidate(
            start: start,
            end: rawEnd,
            score: scored.score,
            mode: HighlightMode.algorithmic,
            title: scored.title,
            reason: scored.reason,
          ),
        );
      }
    }

    if (rawCandidates.isEmpty) {
      final scored = _scoreWindow(
        start: Duration.zero,
        end: total,
        captions: captions,
        audioTimeline: audioTimeline,
        sceneTimeline: sceneTimeline,
        commentTimeline: commentTimeline,
        config: cfg,
      );
      return [
        HighlightCandidate(
          start: Duration.zero,
          end: total,
          score: scored.score,
          mode: HighlightMode.algorithmic,
          title: scored.title,
          reason: scored.reason,
        ),
      ];
    }

    // Pre-filter top raw windows, snap to sentence boundaries, re-score, then run NMS.
    rawCandidates.sort((a, b) => b.score.compareTo(a.score));
    final topRaw = rawCandidates.take(cfg.maxClips * 6).toList();

    final snappedCandidates = <HighlightCandidate>[];
    for (final raw in topRaw) {
      final snapped = snapper.snap(
        rawStart: raw.start,
        rawEnd: raw.end,
        cues: captions,
        videoDuration: total,
        minDuration: effectiveMin,
        maxDuration: effectiveMax,
        snapTolerance: cfg.snapTolerance,
      );
      final rescored = _scoreWindow(
        start: snapped.start,
        end: snapped.end,
        captions: captions,
        audioTimeline: audioTimeline,
        sceneTimeline: sceneTimeline,
        commentTimeline: commentTimeline,
        config: cfg,
      );
      snappedCandidates.add(
        HighlightCandidate(
          start: snapped.start,
          end: snapped.end,
          score: rescored.score,
          mode: HighlightMode.algorithmic,
          title: rescored.title,
          reason: rescored.reason,
        ),
      );
    }

    return nms.suppress(
      snappedCandidates,
      iouThreshold: cfg.overlapIouThreshold,
      maxClips: cfg.maxClips,
    );
  }

  List<Duration> _buildTargetDurations(Duration minDur, Duration maxDur) {
    if (maxDur <= minDur) {
      return [minDur];
    }
    final mid = Duration(
      microseconds: ((minDur.inMicroseconds + maxDur.inMicroseconds) ~/ 2),
    );
    return {minDur, mid, maxDur}.toList()..sort();
  }

  ({double score, String title, String reason}) _scoreWindow({
    required Duration start,
    required Duration end,
    required List<CaptionCue> captions,
    required AudioTimeline audioTimeline,
    required SceneTimeline sceneTimeline,
    required TimedCommentTimeline commentTimeline,
    required HighlightDetectionConfig config,
  }) {
    final hasCaptions = captions.isNotEmpty;
    final hasAudio = !audioTimeline.isEmpty;
    final hasScene = !sceneTimeline.isEmpty;
    final hasComments = !commentTimeline.isEmpty;

    final hookScore = hasCaptions
        ? hookScorer.scoreWindow(
            captions,
            start,
            end,
            hookPhrases: config.hookPhrases,
            triggerWords: config.triggerWords,
          )
        : const HookWindowScore(
            score: 0.0,
            openingHookScore: 0.0,
            matchedHooks: [],
            cueCount: 0,
          );
    final audioScore = hasAudio ? audioTimeline.scoreWindow(start, end) : 0.0;
    final sceneScore = hasScene ? sceneTimeline.scoreWindow(start, end) : 0.0;
    final commentScore = hasComments
        ? commentTimeline.scoreWindow(start, end)
        : 0.0;

    final wHook = hasCaptions ? config.hookWeight : 0.0;
    final wAudio = hasAudio ? config.audioWeight : 0.0;
    final wScene = hasScene ? config.sceneWeight : 0.0;
    final wComment = hasComments ? config.timedCommentWeight : 0.0;
    final weightSum = wHook + wAudio + wScene + wComment;

    final combined = weightSum > 0
        ? ((wHook * hookScore.score +
                  wAudio * audioScore +
                  wScene * sceneScore +
                  wComment * commentScore) /
              weightSum)
        : 0.0;

    final firstCue = captions
        .where((c) => c.end > start && c.start < end)
        .firstOrNull;
    final title = firstCue != null
        ? _truncate(firstCue.text, 64)
        : 'Highlight ${_formatTime(start)}–${_formatTime(end)}';

    final reasons = <String>[];
    if (hookScore.matchedHooks.isNotEmpty) {
      reasons.add('Hooks: ${hookScore.matchedHooks.join(', ')}');
    } else if (hasCaptions && hookScore.score > 0.25) {
      reasons.add('High speech engagement');
    }
    if (hasComments && commentScore >= 0.40) {
      reasons.add('Timed comments peak');
    }
    if (hasAudio && audioScore >= 0.45) {
      reasons.add('Strong audio energy');
    }
    if (hasScene && sceneScore >= 0.45) {
      reasons.add('Dynamic scene changes');
    }
    if (reasons.isEmpty) {
      reasons.add('Balanced pacing');
    }

    return (
      score: double.parse(combined.clamp(0.0, 1.0).toStringAsFixed(4)),
      title: title,
      reason: reasons.join(' • '),
    );
  }

  List<CaptionCue> _fallbackCuesFromTranscript(
    String transcriptText,
    Duration total,
  ) {
    final trimmed = transcriptText.trim();
    if (trimmed.isEmpty || total <= Duration.zero) {
      return const [];
    }
    final sentences = trimmed
        .split(RegExp(r'(?<=[.!?])\s+'))
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (sentences.isEmpty) {
      return const [];
    }

    final totalWords = sentences.fold<int>(
      0,
      (acc, s) => acc + math.max(1, s.split(RegExp(r'\s+')).length),
    );
    var cursorUs = 0;
    final cues = <CaptionCue>[];
    for (var i = 0; i < sentences.length; i++) {
      final sentence = sentences[i].trim();
      final wordCount = math.max(1, sentence.split(RegExp(r'\s+')).length);
      final spanUs = i == sentences.length - 1
          ? total.inMicroseconds - cursorUs
          : (total.inMicroseconds * (wordCount / totalWords)).round();
      final endUs = math.min<int>(
        total.inMicroseconds,
        cursorUs + math.max<int>(1, spanUs),
      );
      cues.add(
        CaptionCue(
          start: Duration(microseconds: cursorUs),
          end: Duration(microseconds: endUs),
          text: sentence,
        ),
      );
      cursorUs = endUs;
    }
    return cues;
  }

  String _truncate(String text, int maxLen) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= maxLen) {
      return cleaned;
    }
    return '${cleaned.substring(0, maxLen - 1)}…';
  }

  String _formatTime(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
