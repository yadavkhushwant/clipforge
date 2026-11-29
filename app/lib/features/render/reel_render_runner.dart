import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/interfaces/video_renderer.dart';
import '../../core/interfaces/youtube_source.dart';
import '../../core/logging/app_logger.dart';
import '../../core/network/api_client.dart';
import '../../core/providers/app_providers.dart';
import '../ingest/ingest_controller.dart';
import '../ingest/media_storage_manager.dart';
import 'ffmpeg_video_renderer.dart';
import 'media_export_service.dart';

final savedReelsProvider = FutureProvider<List<SavedReelInfo>>((ref) async {
  final dir = await ref.watch(ingestDirectoryResolverProvider)();
  return ref.watch(mediaStorageManagerProvider).listSavedReels(mediaDir: dir);
});

final cachedSourcesProvider = FutureProvider<List<CachedSourceInfo>>((
  ref,
) async {
  final dir = await ref.watch(ingestDirectoryResolverProvider)();
  return ref
      .watch(mediaStorageManagerProvider)
      .listCachedSources(mediaDir: dir);
});

final savedProjectsProvider = FutureProvider<List<VideoProjectGroup>>((
  ref,
) async {
  final dir = await ref.watch(ingestDirectoryResolverProvider)();
  return ref
      .watch(mediaStorageManagerProvider)
      .listVideoProjects(mediaDir: dir);
});

final videoRendererProvider = Provider<VideoRenderer>(
  (ref) => FfmpegVideoRenderer(),
);

final mediaExporterProvider = Provider<MediaExporter>(
  (ref) => const DeviceMediaExporter(),
);

class QuotaReserveResult {
  const QuotaReserveResult({
    this.reservationId,
    this.remainingQuota,
    this.quotaExceeded = false,
    this.errorMessage,
  });

  final String? reservationId;
  final int? remainingQuota;
  final bool quotaExceeded;
  final String? errorMessage;

  bool get ok => reservationId != null;
}

String renderStageLabel(RenderStage stage) {
  return switch (stage) {
    RenderStage.preparing => 'Preparing captions & credit overlay...',
    RenderStage.rendering => 'Rendering 9:16 vertical reel...',
    RenderStage.finalizing => 'Finalizing MP4...',
    RenderStage.completed => 'Render complete!',
  };
}

/// Reserves a single-clip quota ticket against `/v1/quota/reserve`.
Future<QuotaReserveResult> reserveSingleClipQuota(
  Ref ref, {
  required String videoId,
  required Duration start,
  required Duration end,
}) async {
  final jobKey =
      '${videoId}_${start.inMilliseconds}_${end.inMilliseconds}_${DateTime.now().microsecondsSinceEpoch}';
  try {
    final reservation = await ref
        .read(apiClientProvider)
        .reserveQuota(idempotencyKey: jobKey, clipCount: 1);
    ref
        .read(remainingQuotaProvider.notifier)
        .setRemaining(
          reservation.remaining,
          dailyLimit: reservation.dailyLimit,
        );
    return QuotaReserveResult(
      reservationId: reservation.reservationId,
      remainingQuota: reservation.remaining,
    );
  } on QuotaExceededException catch (e) {
    return QuotaReserveResult(quotaExceeded: true, errorMessage: e.message);
  } on ApiClientException catch (e) {
    return QuotaReserveResult(errorMessage: e.message);
  }
}

/// Builds a [RenderClipRequest] from current entitlement & remote render config.
RenderClipRequest buildRenderClipRequest(
  Ref ref, {
  required String sourcePath,
  required String outputPath,
  required Duration start,
  required Duration end,
  required String channelName,
  required List<CaptionCue> captions,
  required bool captionsEnabled,
  required CaptionStyle captionStyle,
  CaptionColorPreset captionColor = CaptionColorPreset.yellow,
  CaptionBackgroundPreset captionBackground =
      CaptionBackgroundPreset.translucent,
}) {
  final targetHeight =
      ref.read(entitlementProvider).value?.data.limits.maxResolution ?? 720;
  final remoteRender = ref.read(remoteConfigProvider).value?.data.render;
  return RenderClipRequest(
    sourceVideoPath: sourcePath,
    outputPath: outputPath,
    start: start,
    end: end,
    channelName: channelName,
    targetHeight: targetHeight,
    captions: captions,
    captionsEnabled: captionsEnabled,
    captionStyle: captionStyle,
    captionColor: captionColor,
    captionBackground: captionBackground,
    disabledHardwareEncoders:
        remoteRender?.disabledHardwareEncoders ?? const [],
    preferGblur: remoteRender?.preferGblur ?? false,
    bitrate720p: remoteRender?.bitrate720p ?? '3500k',
    bitrate1080p: remoteRender?.bitrate1080p ?? '6000k',
  );
}

/// Commits quota after render success and triggers safe source cache pruning.
Future<({int? remainingQuota, String? infoMessage})> commitSingleClipQuota(
  Ref ref,
  String reservationId,
  String activeVideoId,
) async {
  try {
    final commit = await ref.read(apiClientProvider).commitQuota(reservationId);
    if (ref.mounted) {
      ref
          .read(remainingQuotaProvider.notifier)
          .setRemaining(commit.remaining, dailyLimit: commit.dailyLimit);
    }
    unawaited(pruneSourceCacheSafely(ref, activeVideoId));
    return (remainingQuota: commit.remaining, infoMessage: null);
  } on ApiClientException catch (e) {
    AppLogger.warn('Render', 'Quota commit failed after render', e);
    unawaited(pruneSourceCacheSafely(ref, activeVideoId));
    return (
      remainingQuota: null,
      infoMessage: 'Render finished (quota sync pending: ${e.message})',
    );
  }
}

/// Releases a quota reservation safely when rendering fails or is cancelled.
Future<int?> releaseSingleClipQuotaSafely(Ref ref, String reservationId) async {
  try {
    final released = await ref
        .read(apiClientProvider)
        .releaseQuota(reservationId);
    if (ref.mounted) {
      ref
          .read(remainingQuotaProvider.notifier)
          .setRemaining(released.remaining, dailyLimit: released.dailyLimit);
    }
    return released.remaining;
  } catch (e) {
    AppLogger.warn(
      'Render',
      'Could not release failed render quota reservation=$reservationId',
      e,
    );
    return null;
  }
}

/// Prunes older cached source videos while keeping rendered `reel_*.mp4` files
/// and project metadata sidecars.
Future<void> pruneSourceCacheSafely(Ref ref, String activeVideoId) async {
  try {
    if (!ref.mounted) {
      return;
    }
    final dir = await ref.read(ingestDirectoryResolverProvider)();
    if (!ref.mounted) {
      return;
    }
    final video = ref.read(ingestControllerProvider).selectedVideo;
    final storage = ref.read(mediaStorageManagerProvider);
    if (video != null && video.videoId == activeVideoId) {
      await storage.saveProjectMetadata(
        mediaDir: dir,
        metadata: ProjectMetadata(
          videoId: video.videoId,
          title: video.title,
          channelName: video.channelName,
          durationSeconds: video.duration.inSeconds,
          sourceType: video.channelId == 'local' ? 'local' : 'youtube',
          updatedAt: DateTime.now(),
        ),
      );
    }
    if (!ref.mounted) {
      return;
    }
    await storage.pruneOldSources(mediaDir: dir, keepVideoId: activeVideoId);
    if (!ref.mounted) {
      return;
    }
    ref.invalidate(savedReelsProvider);
    ref.invalidate(savedProjectsProvider);
  } catch (e) {
    AppLogger.warn('Render', 'Source cache prune failed', e);
  }
}
