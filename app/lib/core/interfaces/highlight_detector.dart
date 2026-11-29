import 'youtube_source.dart';

/// Highlight detection strategy mode.
enum HighlightMode { algorithmic, slm }

/// Tunable bounds for sliding-window highlight detection and suppression.
class HighlightDetectionConfig {
  const HighlightDetectionConfig({
    this.minClipDuration = const Duration(seconds: 15),
    this.maxClipDuration = const Duration(seconds: 45),
    this.windowStep = const Duration(seconds: 5),
    this.snapTolerance = const Duration(seconds: 4),
    this.overlapIouThreshold = 0.35,
    this.maxClips = 5,
    this.hookPhrases = const <String, double>{},
    this.triggerWords = const <String, double>{},
    this.hookWeight = 0.50,
    this.audioWeight = 0.30,
    this.sceneWeight = 0.20,
    this.timedCommentWeight = 0.25,
  });

  final Duration minClipDuration;
  final Duration maxClipDuration;
  final Duration windowStep;
  final Duration snapTolerance;
  final double overlapIouThreshold;
  final int maxClips;
  final Map<String, double> hookPhrases;
  final Map<String, double> triggerWords;
  final double hookWeight;
  final double audioWeight;
  final double sceneWeight;
  final double timedCommentWeight;
}

/// Ranked candidate clip returned by a [HighlightDetector].
class HighlightCandidate {
  const HighlightCandidate({
    required this.start,
    required this.end,
    required this.score,
    required this.mode,
    this.title,
    this.reason,
  });

  final Duration start;
  final Duration end;
  final double score;
  final HighlightMode mode;
  final String? title;
  final String? reason;

  Duration get duration => end - start;
}

/// Input bundle passed to a [HighlightDetector].
class HighlightDetectionInput {
  const HighlightDetectionInput({
    required this.videoId,
    required this.transcriptText,
    required this.videoDuration,
    this.captions = const [],
    this.timedComments = const [],
    this.audioRmsTimeline = const [],
    this.audioBinDuration = const Duration(seconds: 1),
    this.sceneChangeTimeline = const [],
    this.sceneBinDuration = const Duration(seconds: 1),
    this.config = const HighlightDetectionConfig(),
  });

  final String videoId;
  final String transcriptText;
  final Duration videoDuration;
  final List<CaptionCue> captions;
  final List<VideoComment> timedComments;
  final List<double> audioRmsTimeline;
  final Duration audioBinDuration;
  final List<double> sceneChangeTimeline;
  final Duration sceneBinDuration;
  final HighlightDetectionConfig config;
}

/// Abstract interface implemented by Mode A (algorithmic) and Mode B (local SLM).
abstract class HighlightDetector {
  HighlightMode get mode;

  Future<List<HighlightCandidate>> detect(HighlightDetectionInput input);
}
