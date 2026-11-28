import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/interfaces/video_renderer.dart';
import '../../core/logging/app_logger.dart';
import '../../core/network/api_client.dart';
import '../../core/providers/app_providers.dart';
import '../highlights/highlights_controller.dart';
import '../ingest/ingest_controller.dart';
import '../ingest/media_storage_manager.dart';
import 'ffmpeg_video_renderer.dart';
import 'media_export_service.dart';

final savedReelsProvider = FutureProvider<List<SavedReelInfo>>((ref) async {
  final dir = await ref.watch(ingestDirectoryResolverProvider)();
  return ref.watch(mediaStorageManagerProvider).listSavedReels(mediaDir: dir);
});

final videoRendererProvider = Provider<VideoRenderer>(
  (ref) => FfmpegVideoRenderer(),
);

final mediaExporterProvider = Provider<MediaExporter>(
  (ref) => const DeviceMediaExporter(),
);

enum TrimRenderStatus { idle, reservingQuota, rendering, cancelled, failed, completed }

class TrimRenderState {
  const TrimRenderState({
    required this.trimStart,
    required this.trimEnd,
    required this.videoDuration,
    this.status = TrimRenderStatus.idle,
    this.progress = 0.0,
    this.stageLabel = '',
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
  final String? outputPath;
  final int? remainingQuota;
  final bool quotaExceeded;
  final String? errorMessage;
  final String? infoMessage;

  Duration get clipDuration => trimEnd - trimStart;

  TrimRenderState copyWith({
    Duration? trimStart,
    Duration? trimEnd,
    Duration? videoDuration,
    TrimRenderStatus? status,
    double? progress,
    String? stageLabel,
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

  @override
  TrimRenderState build() {
    ref.onDispose(() {
      _renderSub?.cancel();
    });

    final ingest = ref.watch(ingestControllerProvider);
    final candidate = ref.watch(highlightsControllerProvider).selectedCandidate;

    final cues = ingest.loadedCaptions?.cues ?? const [];
    final fallbackDur = candidate?.end ??
        (cues.isNotEmpty ? cues.last.end : const Duration(seconds: 60));
    final videoDuration = (ingest.selectedVideo?.duration ?? Duration.zero) > Duration.zero
        ? ingest.selectedVideo!.duration
        : fallbackDur;

    final initialStart = candidate?.start ?? Duration.zero;
    final rawEnd = candidate?.end ??
        (videoDuration < const Duration(seconds: 20)
            ? videoDuration
            : const Duration(seconds: 20));
    final initialEnd = rawEnd > videoDuration ? videoDuration : rawEnd;

    return TrimRenderState(
      trimStart: initialStart,
      trimEnd: initialEnd > initialStart ? initialEnd : videoDuration,
      videoDuration: videoDuration,
    );
  }

  void updateRange(Duration newStart, Duration newEnd) {
    final maxDur = state.videoDuration;
    var start = newStart < Duration.zero ? Duration.zero : newStart;
    var end = newEnd > maxDur ? maxDur : newEnd;

    if (end - start < minClipDuration) {
      if (start + minClipDuration <= maxDur) {
        end = start + minClipDuration;
      } else {
        start = maxDur > minClipDuration ? maxDur - minClipDuration : Duration.zero;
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
    final sourcePath = ingest.downloadedFilePath;
    if (video == null || sourcePath == null || sourcePath.isEmpty) {
      state = state.copyWith(
        status: TrimRenderStatus.failed,
        errorMessage: 'Download the source video on device before rendering.',
      );
      return;
    }

    state = state.copyWith(
      status: TrimRenderStatus.reservingQuota,
      progress: 0.0,
      stageLabel: 'Verifying daily render quota...',
      quotaExceeded: false,
      clearError: true,
      clearInfo: true,
      clearOutputPath: true,
    );

    final jobKey =
        '${video.videoId}_${state.trimStart.inMilliseconds}_${state.trimEnd.inMilliseconds}_${DateTime.now().microsecondsSinceEpoch}';
    String reservationId;
    try {
      final reservation = await ref
          .read(apiClientProvider)
          .reserveQuota(idempotencyKey: jobKey, clipCount: 1);
      reservationId = reservation.reservationId;
      state = state.copyWith(remainingQuota: reservation.remaining);
    } on QuotaExceededException catch (e) {
      state = state.copyWith(
        status: TrimRenderStatus.failed,
        quotaExceeded: true,
        errorMessage: e.message,
      );
      return;
    } on ApiClientException catch (e) {
      state = state.copyWith(
        status: TrimRenderStatus.failed,
        errorMessage: e.message,
      );
      return;
    }

    final targetHeight =
        ref.read(entitlementProvider).value?.data.limits.maxResolution ?? 720;
    final remoteRender = ref.read(remoteConfigProvider).value?.data.render;
    final dir = await ref.read(ingestDirectoryResolverProvider)();
    final outputPath =
        '$dir/reel_${video.videoId}_${state.trimStart.inSeconds}_${state.trimEnd.inSeconds}.mp4';

    unawaited(_renderSub?.cancel());
    state = state.copyWith(
      status: TrimRenderStatus.rendering,
      progress: 0.0,
      stageLabel: 'Preparing 9:16 reframe...',
    );

    final stream = ref.read(videoRendererProvider).renderClip(
          RenderClipRequest(
            sourceVideoPath: sourcePath,
            outputPath: outputPath,
            start: state.trimStart,
            end: state.trimEnd,
            channelName: video.channelName,
            targetHeight: targetHeight,
            captions: ingest.loadedCaptions?.cues ?? const [],
            disabledHardwareEncoders:
                remoteRender?.disabledHardwareEncoders ?? const [],
            preferGblur: remoteRender?.preferGblur ?? false,
            bitrate720p: remoteRender?.bitrate720p ?? '3500k',
            bitrate1080p: remoteRender?.bitrate1080p ?? '6000k',
          ),
        );

    _renderSub = stream.listen(
      (event) async {
        if (!event.isComplete) {
          state = state.copyWith(
            progress: event.fraction,
            stageLabel: _stageLabel(event.stage),
            status: TrimRenderStatus.rendering,
          );
          return;
        }

        try {
          final commit = await ref
              .read(apiClientProvider)
              .commitQuota(reservationId);
          unawaited(_pruneSourceCacheSafely(video.videoId));
          state = state.copyWith(
            progress: 1.0,
            stageLabel: _stageLabel(RenderStage.completed),
            status: TrimRenderStatus.completed,
            outputPath: event.outputPath,
            remainingQuota: commit.remaining,
          );
        } on ApiClientException catch (e) {
          AppLogger.warn('Render', 'Quota commit failed after render', e);
          unawaited(_pruneSourceCacheSafely(video.videoId));
          state = state.copyWith(
            progress: 1.0,
            stageLabel: _stageLabel(RenderStage.completed),
            status: TrimRenderStatus.completed,
            outputPath: event.outputPath,
            infoMessage: 'Render finished (quota sync pending: ${e.message})',
          );
        }
      },
      onError: (Object error, StackTrace stackTrace) async {
        await _releaseReservationSafely(reservationId);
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
            status: error.isCancelled
                ? TrimRenderStatus.cancelled
                : TrimRenderStatus.failed,
            errorMessage: error.userMessage,
          );
        } else {
          AppLogger.error('Render', 'Unexpected render error', error, stackTrace);
          state = state.copyWith(
            status: TrimRenderStatus.failed,
            errorMessage: 'Render failed unexpectedly.',
          );
        }
      },
    );
  }

  Future<void> _pruneSourceCacheSafely(String activeVideoId) async {
    try {
      final dir = await ref.read(ingestDirectoryResolverProvider)();
      await ref
          .read(mediaStorageManagerProvider)
          .pruneOldSources(mediaDir: dir, keepVideoId: activeVideoId);
      ref.invalidate(savedReelsProvider);
    } catch (e) {
      AppLogger.warn('Render', 'Source cache prune failed', e);
    }
  }

  Future<void> _releaseReservationSafely(String reservationId) async {
    try {
      final released = await ref
          .read(apiClientProvider)
          .releaseQuota(reservationId);
      state = state.copyWith(remainingQuota: released.remaining);
    } catch (e) {
      AppLogger.warn(
        'Render',
        'Could not release failed render quota reservation=$reservationId',
        e,
      );
    }
  }

  Future<void> cancelRender() async {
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
        infoMessage: 'Saved to device gallery (ClipForge album).',
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Could not save to gallery: $e',
      );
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
      await ref.read(mediaExporterProvider).shareVideo(
            path,
            text: channel.isNotEmpty
                ? 'Clipped from $channel with ClipForge'
                : 'Created with ClipForge',
          );
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Could not open share sheet: $e',
      );
    }
  }

  String _stageLabel(RenderStage stage) {
    return switch (stage) {
      RenderStage.preparing => 'Preparing captions & credit overlay...',
      RenderStage.rendering => 'Rendering 9:16 vertical reel...',
      RenderStage.finalizing => 'Finalizing MP4...',
      RenderStage.completed => 'Render complete!',
    };
  }
}

final trimRenderControllerProvider =
    NotifierProvider<TrimRenderController, TrimRenderState>(
      TrimRenderController.new,
    );
