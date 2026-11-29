import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/interfaces/video_renderer.dart';
import '../../core/interfaces/youtube_source.dart';
import '../../core/logging/app_logger.dart';
import '../../core/providers/app_providers.dart';
import '../highlights/highlights_controller.dart';
import '../ingest/ingest_controller.dart';
import 'caption_design.dart';
import 'reel_render_runner.dart';

export 'reel_render_runner.dart'
    show
        cachedSourcesProvider,
        mediaExporterProvider,
        savedProjectsProvider,
        savedReelsProvider,
        videoRendererProvider;

enum TrimRenderStatus {
  idle,
  reservingQuota,
  rendering,
  cancelled,
  failed,
  completed,
}

class TrimRenderState {
  const TrimRenderState({
    required this.trimStart,
    required this.trimEnd,
    required this.videoDuration,
    this.status = TrimRenderStatus.idle,
    this.progress = 0.0,
    this.stageLabel = '',
    this.captionsEnabled = true,
    this.captionStyle = CaptionStyle.classicBold,
    this.captionColor = CaptionColorPreset.yellow,
    this.captionBackground = CaptionBackgroundPreset.translucent,
    this.outputPath,
    this.remainingQuota,
    this.quotaExceeded = false,
    this.errorMessage,
    this.infoMessage,
  });

  final Duration trimStart;
  final Duration trimEnd;
  final Duration videoDuration;
  final TrimRenderStatus status;
  final double progress;
  final String stageLabel;
  final bool captionsEnabled;
  final CaptionStyle captionStyle;
  final CaptionColorPreset captionColor;
  final CaptionBackgroundPreset captionBackground;
  final String? outputPath;
  final int? remainingQuota;
  final bool quotaExceeded;
  final String? errorMessage;
  final String? infoMessage;

  Duration get clipDuration => trimEnd - trimStart;

  int get renderStepIndex {
    if (status == TrimRenderStatus.completed ||
        stageLabel.startsWith('Step 4/4') ||
        progress >= 0.96) {
      return 3;
    }
    if (stageLabel.startsWith('Step 3/4') || progress >= 0.52) {
      return 2;
    }
    if (status == TrimRenderStatus.reservingQuota ||
        stageLabel.startsWith('Step 2/4') ||
        progress >= 0.45) {
      return 1;
    }
    return 0;
  }

  TrimRenderState copyWith({
    Duration? trimStart,
    Duration? trimEnd,
    Duration? videoDuration,
    TrimRenderStatus? status,
    double? progress,
    String? stageLabel,
    bool? captionsEnabled,
    CaptionStyle? captionStyle,
    CaptionColorPreset? captionColor,
    CaptionBackgroundPreset? captionBackground,
    String? outputPath,
    bool clearOutputPath = false,
    int? remainingQuota,
    bool? quotaExceeded,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
  }) {
    return TrimRenderState(
      trimStart: trimStart ?? this.trimStart,
      trimEnd: trimEnd ?? this.trimEnd,
      videoDuration: videoDuration ?? this.videoDuration,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      stageLabel: stageLabel ?? this.stageLabel,
      captionsEnabled: captionsEnabled ?? this.captionsEnabled,
      captionStyle: captionStyle ?? this.captionStyle,
      captionColor: captionColor ?? this.captionColor,
      captionBackground: captionBackground ?? this.captionBackground,
      outputPath: clearOutputPath ? null : (outputPath ?? this.outputPath),
      remainingQuota: remainingQuota ?? this.remainingQuota,
      quotaExceeded: quotaExceeded ?? this.quotaExceeded,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
    );
  }
}

class TrimRenderController extends Notifier<TrimRenderState> {
  static const minClipDuration = Duration(seconds: 3);
  static const maxClipDuration = Duration(seconds: 60);

  StreamSubscription<RenderProgress>? _renderSub;
  bool _prepCancelRequested = false;

  /// Clears active output, errors, and progress when starting a new project.
  Future<void> reset() async {
    _prepCancelRequested = true;
    await _renderSub?.cancel();
    _renderSub = null;
    state = TrimRenderState(
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 20),
      videoDuration: const Duration(seconds: 60),
      captionsEnabled: state.captionsEnabled,
      captionStyle: state.captionStyle,
      captionColor: state.captionColor,
      captionBackground: state.captionBackground,
    );
  }

  @override
  TrimRenderState build() {
    ref.onDispose(() {
      _renderSub?.cancel();
    });

    final ingest = ref.watch(ingestControllerProvider);
    final candidate = ref.watch(highlightsControllerProvider).selectedCandidate;
    final prefs = ref.read(userPreferencesProvider).value;

    final cues = ingest.loadedCaptions?.cues ?? const [];
    final fallbackDur =
        candidate?.end ??
        (cues.isNotEmpty ? cues.last.end : const Duration(seconds: 60));
    final videoDuration =
        (ingest.selectedVideo?.duration ?? Duration.zero) > Duration.zero
        ? ingest.selectedVideo!.duration
        : fallbackDur;

    final defaultLenSec = prefs?.defaultClipLengthSeconds ?? 20;
    final initialStart = candidate?.start ?? Duration.zero;
    final rawEnd =
        candidate?.end ??
        (videoDuration < Duration(seconds: defaultLenSec)
            ? videoDuration
            : Duration(seconds: defaultLenSec));
    final initialEnd = rawEnd > videoDuration ? videoDuration : rawEnd;

    return TrimRenderState(
      trimStart: initialStart,
      trimEnd: initialEnd > initialStart ? initialEnd : videoDuration,
      videoDuration: videoDuration,
      captionsEnabled: prefs?.defaultCaptionsEnabled ?? true,
      captionStyle: prefs != null
          ? parseCaptionStyle(prefs.defaultCaptionStyle)
          : CaptionStyle.classicBold,
      captionColor: prefs != null
          ? parseCaptionColor(prefs.defaultCaptionColor)
          : CaptionColorPreset.yellow,
      captionBackground: prefs != null
          ? parseCaptionBackground(prefs.defaultCaptionBg)
          : CaptionBackgroundPreset.translucent,
    );
  }

  /// Refreshes caption defaults after editing studio defaults from the card.
  void syncStudioDefaults() {
    final prefs = ref.read(userPreferencesProvider).value;
    if (prefs == null) {
      return;
    }
    state = state.copyWith(
      captionsEnabled: prefs.defaultCaptionsEnabled,
      captionStyle: parseCaptionStyle(prefs.defaultCaptionStyle),
      captionColor: parseCaptionColor(prefs.defaultCaptionColor),
      captionBackground: parseCaptionBackground(prefs.defaultCaptionBg),
    );
  }

  /// Snaps clip end (or shifts start earlier near video end) to [seconds].
  void setDurationPreset(int seconds) {
    final target = Duration(seconds: seconds);
    final maxDur = state.videoDuration;
    if (maxDur <= target) {
      updateRange(Duration.zero, maxDur);
      return;
    }
    var newStart = state.trimStart;
    var newEnd = newStart + target;
    if (newEnd > maxDur) {
      newEnd = maxDur;
      newStart = maxDur - target;
    }
    updateRange(newStart, newEnd);
  }

  void updateRange(Duration newStart, Duration newEnd) {
    final maxDur = state.videoDuration;
    var start = newStart < Duration.zero ? Duration.zero : newStart;
    var end = newEnd > maxDur ? maxDur : newEnd;

    if (end - start < minClipDuration) {
      if (start + minClipDuration <= maxDur) {
        end = start + minClipDuration;
      } else {
        start = maxDur > minClipDuration
            ? maxDur - minClipDuration
            : Duration.zero;
        end = maxDur;
      }
    }
    if (end - start > maxClipDuration) {
      end = start + maxClipDuration;
    }

    state = state.copyWith(
      trimStart: start,
      trimEnd: end,
      quotaExceeded: false,
      clearError: true,
      clearInfo: true,
    );
  }

  void nudgeStart(Duration delta) {
    updateRange(state.trimStart + delta, state.trimEnd);
  }

  void nudgeEnd(Duration delta) {
    updateRange(state.trimStart, state.trimEnd + delta);
  }

  void setCaptionsEnabled(bool enabled) {
    state = state.copyWith(captionsEnabled: enabled);
  }

  void setCaptionStyle(CaptionStyle style) {
    state = state.copyWith(captionStyle: style);
  }

  void setCaptionColor(CaptionColorPreset color) {
    state = state.copyWith(captionColor: color);
  }

  void setCaptionBackground(CaptionBackgroundPreset background) {
    state = state.copyWith(captionBackground: background);
  }

  void updateVideoDuration(Duration actualDuration) {
    if (actualDuration <= Duration.zero ||
        actualDuration == state.videoDuration) {
      return;
    }
    var start = state.trimStart;
    var end = state.trimEnd;
    if (start >= actualDuration) {
      start = Duration.zero;
    }
    if (end > actualDuration || end <= start) {
      final candidateEnd = start + const Duration(seconds: 20);
      end = candidateEnd <= actualDuration ? candidateEnd : actualDuration;
    }
    state = state.copyWith(
      videoDuration: actualDuration,
      trimStart: start,
      trimEnd: end,
    );
  }

  Future<void> startRender() async {
    if (state.status == TrimRenderStatus.rendering ||
        state.status == TrimRenderStatus.reservingQuota) {
      return;
    }

    final prefs = await ref.read(userPreferencesProvider.future);
    if (!prefs.rightsConfirmed) {
      state = state.copyWith(
        status: TrimRenderStatus.failed,
        errorMessage: 'Confirm content rights in onboarding before rendering.',
      );
      return;
    }

    final ingest = ref.read(ingestControllerProvider);
    final video = ingest.selectedVideo;
    if (video == null) {
      state = state.copyWith(
        status: TrimRenderStatus.failed,
        errorMessage: 'Select a video first before rendering.',
      );
      return;
    }

    _prepCancelRequested = false;
    var sourcePath = ingest.downloadedFilePath;
    if (sourcePath == null || sourcePath.isEmpty) {
      state = state.copyWith(
        status: TrimRenderStatus.rendering,
        progress: 0.02,
        stageLabel: 'Step 1/4 • Preparing source video...',
        quotaExceeded: false,
        clearError: true,
        clearInfo: true,
        clearOutputPath: true,
      );
      try {
        sourcePath = await ref
            .read(ingestControllerProvider.notifier)
            .prepareSourceForExport(
              onProgress: (frac) {
                if (_prepCancelRequested || !ref.mounted) {
                  return;
                }
                final pct = (frac * 100).round();
                state = state.copyWith(
                  progress: (frac * 0.45).clamp(0.02, 0.45),
                  stageLabel: 'Step 1/4 • Preparing source video ($pct%)...',
                );
              },
            );
      } catch (e) {
        if (!ref.mounted) {
          return;
        }
        final isCancelled =
            _prepCancelRequested ||
            (e is IngestFailure && e.kind == IngestFailureKind.cancelled);
        state = state.copyWith(
          status: isCancelled
              ? TrimRenderStatus.cancelled
              : TrimRenderStatus.failed,
          errorMessage: isCancelled
              ? 'Render cancelled.'
              : (e is IngestFailure
                    ? e.userMessage
                    : 'Could not prepare source video: $e'),
        );
        return;
      }
      if (sourcePath == null || sourcePath.isEmpty || _prepCancelRequested) {
        if (ref.mounted) {
          state = state.copyWith(
            status: _prepCancelRequested
                ? TrimRenderStatus.cancelled
                : TrimRenderStatus.failed,
            errorMessage: _prepCancelRequested
                ? 'Render cancelled.'
                : 'Source video file could not be prepared.',
          );
        }
        return;
      }
    }

    state = state.copyWith(
      status: TrimRenderStatus.reservingQuota,
      progress: 0.46,
      stageLabel: 'Step 2/4 • Preparing captions & export pass...',
      quotaExceeded: false,
      clearError: true,
      clearInfo: true,
      clearOutputPath: true,
    );

    final reserve = await reserveSingleClipQuota(
      ref,
      videoId: video.videoId,
      start: state.trimStart,
      end: state.trimEnd,
    );
    if (!reserve.ok) {
      state = state.copyWith(
        status: TrimRenderStatus.failed,
        quotaExceeded: reserve.quotaExceeded,
        errorMessage: reserve.errorMessage,
      );
      return;
    }
    final reservationId = reserve.reservationId!;
    state = state.copyWith(remainingQuota: reserve.remainingQuota);

    final dir = await ref.read(ingestDirectoryResolverProvider)();
    final outputPath =
        '$dir/reel_${video.videoId}_${state.trimStart.inSeconds}_${state.trimEnd.inSeconds}.mp4';

    unawaited(_renderSub?.cancel());
    state = state.copyWith(
      status: TrimRenderStatus.rendering,
      progress: 0.52,
      stageLabel: 'Step 3/4 • Rendering 9:16 vertical reel...',
    );

    final stream = ref
        .read(videoRendererProvider)
        .renderClip(
          buildRenderClipRequest(
            ref,
            sourcePath: sourcePath,
            outputPath: outputPath,
            start: state.trimStart,
            end: state.trimEnd,
            channelName: video.channelName,
            captions: ingest.loadedCaptions?.cues ?? const [],
            captionsEnabled: state.captionsEnabled,
            captionStyle: state.captionStyle,
            captionColor: state.captionColor,
            captionBackground: state.captionBackground,
          ),
        );

    _renderSub = stream.listen(
      (event) async {
        if (!event.isComplete) {
          state = state.copyWith(
            progress: (0.52 + event.fraction * 0.43).clamp(0.52, 0.95),
            stageLabel: 'Step 3/4 • ${renderStageLabel(event.stage)}',
            status: TrimRenderStatus.rendering,
          );
          return;
        }

        state = state.copyWith(
          progress: 0.97,
          stageLabel: 'Step 4/4 • Finalizing & saving reel...',
          status: TrimRenderStatus.rendering,
        );
        final committed = await commitSingleClipQuota(
          ref,
          reservationId,
          video.videoId,
        );
        state = state.copyWith(
          progress: 1.0,
          stageLabel: renderStageLabel(RenderStage.completed),
          status: TrimRenderStatus.completed,
          outputPath: event.outputPath,
          remainingQuota: committed.remainingQuota,
          infoMessage: committed.infoMessage,
        );
      },
      onError: (Object error, StackTrace stackTrace) async {
        final released = await releaseSingleClipQuotaSafely(ref, reservationId);
        if (error is RenderFailure) {
          if (error.isCancelled) {
            AppLogger.warn('Render', 'Render cancelled by user');
          } else {
            AppLogger.error(
              'Render',
              'Render failed: ${error.userMessage}',
              error.technicalDetail,
              stackTrace,
            );
          }
          state = state.copyWith(
            remainingQuota: released ?? state.remainingQuota,
            status: error.isCancelled
                ? TrimRenderStatus.cancelled
                : TrimRenderStatus.failed,
            errorMessage: error.userMessage,
          );
        } else {
          AppLogger.error(
            'Render',
            'Unexpected render error',
            error,
            stackTrace,
          );
          state = state.copyWith(
            remainingQuota: released ?? state.remainingQuota,
            status: TrimRenderStatus.failed,
            errorMessage: 'Render failed unexpectedly.',
          );
        }
      },
    );
  }

  Future<void> cancelRender() async {
    _prepCancelRequested = true;
    ref.read(ingestControllerProvider.notifier).cancelSourcePreparation();
    await ref.read(videoRendererProvider).cancelActiveRender();
  }

  Future<void> saveToGallery() async {
    final path = state.outputPath;
    if (path == null) {
      return;
    }
    try {
      await ref.read(mediaExporterProvider).saveToGallery(path);
      state = state.copyWith(
        infoMessage: 'Saved to device gallery (ClipForge AI album).',
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: 'Could not save to gallery: $e');
    }
  }

  Future<void> shareOutput() async {
    final path = state.outputPath;
    if (path == null) {
      return;
    }
    final channel =
        ref.read(ingestControllerProvider).selectedVideo?.channelName ?? '';
    try {
      await ref
          .read(mediaExporterProvider)
          .shareVideo(
            path,
            text: channel.isNotEmpty
                ? 'Clipped from $channel with ClipForge AI'
                : 'Created with ClipForge AI',
          );
    } catch (e) {
      state = state.copyWith(errorMessage: 'Could not open share sheet: $e');
    }
  }
}

final trimRenderControllerProvider =
    NotifierProvider<TrimRenderController, TrimRenderState>(
      TrimRenderController.new,
    );
