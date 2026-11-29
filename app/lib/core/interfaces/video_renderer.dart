import 'youtube_source.dart';

/// Lifecycle stages of an on-device clip render job.
enum RenderStage { preparing, rendering, finalizing, completed }

/// Visual preset for burned-in ASS captions on vertical reels.
enum CaptionStyle { classicBold, boxedPill, minimalClean, centeredPop }

/// Text color presets for burned-in ASS captions.
enum CaptionColorPreset { yellow, white, cyan, coral, mint }

/// Background pill/box presets for burned-in ASS captions.
enum CaptionBackgroundPreset {
  translucent,
  solidBlack,
  violetPill,
  amberPill,
  none,
}

/// Progress snapshot emitted by [VideoRenderer.renderClip].
class RenderProgress {
  const RenderProgress({
    required this.fraction,
    required this.stage,
    required this.outputPath,
    this.elapsed = Duration.zero,
    this.isComplete = false,
  });

  final double fraction;
  final RenderStage stage;
  final String outputPath;
  final Duration elapsed;
  final bool isComplete;
}

/// User-safe error thrown when an on-device render fails or is cancelled.
class RenderFailure implements Exception {
  const RenderFailure({
    required this.userMessage,
    this.isCancelled = false,
    this.technicalDetail,
  });

  final String userMessage;
  final bool isCancelled;
  final String? technicalDetail;

  @override
  String toString() => 'RenderFailure($isCancelled): $userMessage';
}

/// Request specification for rendering a vertical 9:16 clip.
class RenderClipRequest {
  const RenderClipRequest({
    required this.sourceVideoPath,
    required this.outputPath,
    required this.start,
    required this.end,
    required this.channelName,
    required this.targetHeight,
    this.captions = const [],
    this.captionsEnabled = true,
    this.captionStyle = CaptionStyle.classicBold,
    this.captionColor = CaptionColorPreset.yellow,
    this.captionBackground = CaptionBackgroundPreset.translucent,
    this.assSubtitlePath,
    this.disabledHardwareEncoders = const [],
    this.preferGblur = false,
    this.bitrate720p = '3500k',
    this.bitrate1080p = '6000k',
  });

  final String sourceVideoPath;
  final String outputPath;
  final Duration start;
  final Duration end;

  /// Mandatory non-removable source channel attribution.
  final String channelName;

  /// Resolution height (e.g. 720 or 1080) determined by verified entitlement.
  final int targetHeight;

  final List<CaptionCue> captions;
  final bool captionsEnabled;
  final CaptionStyle captionStyle;
  final CaptionColorPreset captionColor;
  final CaptionBackgroundPreset captionBackground;
  final String? assSubtitlePath;
  final List<String> disabledHardwareEncoders;
  final bool preferGblur;
  final String bitrate720p;
  final String bitrate1080p;

  Duration get clipDuration => end - start;
}

/// Abstract interface for on-device video rendering engines (non-GPL FFmpeg).
abstract class VideoRenderer {
  Stream<RenderProgress> renderClip(RenderClipRequest request);

  Future<void> cancelActiveRender();
}
