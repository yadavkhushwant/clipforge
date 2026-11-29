import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/interfaces/youtube_source.dart';
import '../../core/logging/app_logger.dart';
import '../../core/providers/app_providers.dart';
import 'caption_parser.dart';
import 'local_media_picker.dart';
import 'media_storage_manager.dart';
import 'youtube_explode_source.dart';

final youtubeSourceProvider = Provider<YouTubeSource>((ref) {
  final source = YoutubeExplodeSource();
  ref.onDispose(source.dispose);
  return source;
});

final localMediaPickerProvider = Provider<LocalMediaPicker>(
  (ref) => const FilePickerLocalMediaPicker(),
);

final mediaStorageManagerProvider = Provider<MediaStorageManager>(
  (ref) => const DeviceMediaStorageManager(),
);

typedef IngestDirectoryResolver = Future<String> Function();

final ingestDirectoryResolverProvider = Provider<IngestDirectoryResolver>((
  ref,
) {
  return () async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/clipforge_media';
  };
});

enum DownloadStage { idle, downloading, paused, completed, failed }

class IngestState {
  const IngestState({
    this.creativeCommonsOnly = false,
    this.isLoading = false,
    this.searchResults = const [],
    this.selectedVideo,
    this.captionTracks = const [],
    this.selectedTrackInfo,
    this.loadedCaptions,
    this.topComments = const [],
    this.downloadStage = DownloadStage.idle,
    this.progress,
    this.downloadedFilePath,
    this.isCachedDownload = false,
    this.cachedSizeBytes,
    this.previewUrl,
    this.isLoadingPreview = false,
    this.errorMessage,
  });

  final bool creativeCommonsOnly;
  final bool isLoading;
  final List<SourceVideoMetadata> searchResults;
  final SourceVideoMetadata? selectedVideo;
  final List<CaptionTrackInfo> captionTracks;
  final CaptionTrackInfo? selectedTrackInfo;
  final CaptionTrack? loadedCaptions;
  final List<VideoComment> topComments;
  final DownloadStage downloadStage;
  final DownloadProgress? progress;
  final String? downloadedFilePath;
  final bool isCachedDownload;
  final int? cachedSizeBytes;
  final String? previewUrl;
  final bool isLoadingPreview;
  final String? errorMessage;

  IngestState copyWith({
    bool? creativeCommonsOnly,
    bool? isLoading,
    List<SourceVideoMetadata>? searchResults,
    SourceVideoMetadata? selectedVideo,
    bool clearSelectedVideo = false,
    List<CaptionTrackInfo>? captionTracks,
    CaptionTrackInfo? selectedTrackInfo,
    bool clearSelectedTrackInfo = false,
    CaptionTrack? loadedCaptions,
    bool clearLoadedCaptions = false,
    List<VideoComment>? topComments,
    DownloadStage? downloadStage,
    DownloadProgress? progress,
    bool clearProgress = false,
    String? downloadedFilePath,
    bool clearDownloadedFilePath = false,
    bool? isCachedDownload,
    int? cachedSizeBytes,
    bool clearCachedSizeBytes = false,
    String? previewUrl,
    bool clearPreviewUrl = false,
    bool? isLoadingPreview,
    String? errorMessage,
    bool clearError = false,
  }) {
    return IngestState(
      creativeCommonsOnly: creativeCommonsOnly ?? this.creativeCommonsOnly,
      isLoading: isLoading ?? this.isLoading,
      searchResults: searchResults ?? this.searchResults,
      selectedVideo: clearSelectedVideo
          ? null
          : (selectedVideo ?? this.selectedVideo),
      captionTracks: captionTracks ?? this.captionTracks,
      selectedTrackInfo: clearSelectedTrackInfo
          ? null
          : (selectedTrackInfo ?? this.selectedTrackInfo),
      loadedCaptions: clearLoadedCaptions
          ? null
          : (loadedCaptions ?? this.loadedCaptions),
      topComments: topComments ?? this.topComments,
      downloadStage: downloadStage ?? this.downloadStage,
      progress: clearProgress ? null : (progress ?? this.progress),
      downloadedFilePath: clearDownloadedFilePath
          ? null
          : (downloadedFilePath ?? this.downloadedFilePath),
      isCachedDownload: isCachedDownload ?? this.isCachedDownload,
      cachedSizeBytes: clearCachedSizeBytes
          ? null
          : (cachedSizeBytes ?? this.cachedSizeBytes),
      previewUrl: clearPreviewUrl ? null : (previewUrl ?? this.previewUrl),
      isLoadingPreview: isLoadingPreview ?? this.isLoadingPreview,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class IngestController extends Notifier<IngestState> {
  IngestCancelToken? _cancelToken;
  StreamSubscription<DownloadProgress>? _downloadSub;

  @override
  IngestState build() {
    ref.onDispose(() {
      _cancelToken?.cancel();
      _downloadSub?.cancel();
    });

    return const IngestState();
  }

  void toggleCreativeCommons(bool value) {
    state = state.copyWith(creativeCommonsOnly: value);
  }

  Future<void> submitQueryOrUrl(String input) async {
    final ingestConfig = ref.read(remoteConfigProvider).value?.data.ingest;
    if (ingestConfig != null && !ingestConfig.youtubeEnabled) {
      state = state.copyWith(
        errorMessage: ingestConfig.remoteNotice?.isNotEmpty == true
            ? ingestConfig.remoteNotice
            : 'YouTube import is temporarily disabled. Please import a local video (.mp4) below.',
      );
      return;
    }

    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        errorMessage: 'Paste a YouTube link or enter search keywords.',
      );
      return;
    }

    final videoId = extractYouTubeVideoId(trimmed);
    if (videoId != null) {
      await loadVideo(videoId);
      return;
    }

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearSelectedVideo: true,
      captionTracks: const [],
      clearSelectedTrackInfo: true,
      clearLoadedCaptions: true,
      downloadStage: DownloadStage.idle,
      clearProgress: true,
      clearDownloadedFilePath: true,
      isCachedDownload: false,
      clearCachedSizeBytes: true,
      clearPreviewUrl: true,
      isLoadingPreview: false,
    );

    try {
      final results = await ref
          .read(youtubeSourceProvider)
          .searchVideos(
            trimmed,
            creativeCommonsOnly: state.creativeCommonsOnly,
          );
      state = state.copyWith(
        isLoading: false,
        searchResults: results,
        errorMessage: results.isEmpty
            ? 'No matching videos found. Try different keywords.'
            : null,
      );
    } on IngestFailure catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.userMessage);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage:
            'Could not complete YouTube search right now. Please try again.',
      );
    }
  }

  Future<void> loadVideo(String urlOrId) async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      searchResults: const [],
      captionTracks: const [],
      clearSelectedTrackInfo: true,
      clearLoadedCaptions: true,
      topComments: const [],
      downloadStage: DownloadStage.idle,
      clearProgress: true,
      clearDownloadedFilePath: true,
      isCachedDownload: false,
      clearCachedSizeBytes: true,
      clearPreviewUrl: true,
      isLoadingPreview: false,
    );

    final source = ref.read(youtubeSourceProvider);
    try {
      final metadata = await source.fetchMetadata(urlOrId);
      final tracks = await source.fetchCaptionTracks(metadata.videoId);
      final preferredTrack =
          tracks.where((t) => t.languageCode.startsWith('en')).firstOrNull ??
          tracks.firstOrNull;

      CaptionTrack? loaded;
      if (preferredTrack != null) {
        loaded = await source.fetchCaptions(
          videoId: metadata.videoId,
          track: preferredTrack,
        );
      }
      final topComments = await source.fetchTopComments(metadata.videoId);

      final dir = await ref.read(ingestDirectoryResolverProvider)();
      final storage = ref.read(mediaStorageManagerProvider);
      await storage.saveProjectMetadata(
        mediaDir: dir,
        metadata: ProjectMetadata(
          videoId: metadata.videoId,
          title: metadata.title,
          channelName: metadata.channelName,
          durationSeconds: metadata.duration.inSeconds,
          sourceType: 'youtube',
          updatedAt: DateTime.now(),
        ),
      );
      await storage.pruneOldSources(
        mediaDir: dir,
        keepVideoId: metadata.videoId,
        maxCachedSources: 1,
      );
      final cached = await storage.findCachedSource(
        mediaDir: dir,
        videoId: metadata.videoId,
      );
      if (cached != null) {
        AppLogger.info(
          'Ingest',
          'Reusing existing cached download video=${metadata.videoId} bytes=${cached.sizeBytes}',
        );
      }

      String? streamPreviewUrl;
      if (cached == null) {
        try {
          streamPreviewUrl = await source.resolvePreviewUrl(metadata.videoId);
        } catch (_) {
          // Best-effort streaming preview; user can retry or proceed to clips.
        }
      }

      state = state.copyWith(
        isLoading: false,
        selectedVideo: metadata,
        captionTracks: tracks,
        selectedTrackInfo: preferredTrack,
        loadedCaptions: loaded,
        topComments: topComments,
        downloadStage: cached != null
            ? DownloadStage.completed
            : DownloadStage.idle,
        downloadedFilePath: cached?.path,
        isCachedDownload: cached != null,
        cachedSizeBytes: cached?.sizeBytes,
        previewUrl: streamPreviewUrl,
      );
    } on IngestFailure catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.userMessage);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to load video metadata. Please try again.',
      );
    }
  }

  Future<void> selectCaptionTrack(CaptionTrackInfo track) async {
    final video = state.selectedVideo;
    if (video == null) {
      return;
    }
    state = state.copyWith(
      isLoading: true,
      selectedTrackInfo: track,
      clearError: true,
    );
    try {
      final loaded = await ref
          .read(youtubeSourceProvider)
          .fetchCaptions(videoId: video.videoId, track: track);
      state = state.copyWith(isLoading: false, loadedCaptions: loaded);
    } on IngestFailure catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.userMessage);
    }
  }

  Future<void> startOrResumeDownload({bool forceRedownload = false}) async {
    final video = state.selectedVideo;
    if (video == null || state.downloadStage == DownloadStage.downloading) {
      return;
    }

    final dir = await ref.read(ingestDirectoryResolverProvider)();
    final storage = ref.read(mediaStorageManagerProvider);

    if (!forceRedownload) {
      final cached = await storage.findCachedSource(
        mediaDir: dir,
        videoId: video.videoId,
      );
      if (cached != null) {
        AppLogger.info(
          'Ingest',
          'Skipping re-download; using cached video=${video.videoId}',
        );
        state = state.copyWith(
          downloadStage: DownloadStage.completed,
          downloadedFilePath: cached.path,
          isCachedDownload: true,
          cachedSizeBytes: cached.sizeBytes,
          clearError: true,
        );
        return;
      }
    } else {
      await storage.deleteSourceFiles(mediaDir: dir, videoId: video.videoId);
    }

    await storage.pruneOldSources(mediaDir: dir, keepVideoId: video.videoId);

    unawaited(_downloadSub?.cancel());
    _cancelToken = IngestCancelToken();

    final maxHeight =
        ref.read(entitlementProvider).value?.data.limits.maxResolution ?? 720;
    final destPath = '$dir/${video.videoId}.mp4';

    state = state.copyWith(
      downloadStage: DownloadStage.downloading,
      isCachedDownload: false,
      clearCachedSizeBytes: true,
      clearDownloadedFilePath: true,
      clearProgress: true,
      clearError: true,
    );

    final stream = ref
        .read(youtubeSourceProvider)
        .downloadVideoStream(
          videoId: video.videoId,
          destinationPath: destPath,
          maxHeight: maxHeight,
          cancelToken: _cancelToken,
        );

    _downloadSub = stream.listen(
      (progress) {
        if (progress.isComplete) {
          unawaited(
            storage.pruneOldSources(mediaDir: dir, keepVideoId: video.videoId),
          );
        }
        state = state.copyWith(
          progress: progress,
          downloadStage: progress.isComplete
              ? DownloadStage.completed
              : DownloadStage.downloading,
          downloadedFilePath: progress.isComplete ? progress.outputPath : null,
          isCachedDownload: false,
        );
      },
      onError: (Object error) {
        if (error is IngestFailure) {
          state = state.copyWith(
            downloadStage: error.kind == IngestFailureKind.cancelled
                ? DownloadStage.paused
                : DownloadStage.failed,
            errorMessage: error.userMessage,
          );
        } else {
          state = state.copyWith(
            downloadStage: DownloadStage.failed,
            errorMessage: 'Download failed unexpectedly. Please retry.',
          );
        }
      },
    );
  }

  void pauseDownload() {
    _cancelToken?.cancel();
  }

  Future<void> loadPreviewStream() async {
    final video = state.selectedVideo;
    if (video == null ||
        video.channelId == 'local' ||
        state.isLoadingPreview ||
        state.previewUrl != null) {
      return;
    }
    state = state.copyWith(isLoadingPreview: true);
    final url = await ref
        .read(youtubeSourceProvider)
        .resolvePreviewUrl(video.videoId);
    state = state.copyWith(
      isLoadingPreview: false,
      previewUrl: url,
      errorMessage: url == null
          ? 'Could not resolve stream preview; download on device to watch.'
          : null,
    );
  }

  Future<void> importLocalVideo({
    required String sourceCredit,
    String? titleOverride,
  }) async {
    final credit = sourceCredit.trim();
    if (credit.isEmpty) {
      state = state.copyWith(
        errorMessage:
            'Enter a source / channel credit before importing a local video.',
      );
      return;
    }

    try {
      final picker = ref.read(localMediaPickerProvider);
      final picked = await picker.pickVideoFile();
      if (picked == null) {
        return;
      }
      final bytes = await picker.fileLengthIfExists(picked.path);
      if (bytes == null) {
        state = state.copyWith(
          errorMessage: 'Selected local video file could not be read.',
        );
        return;
      }

      unawaited(_downloadSub?.cancel());
      _cancelToken?.cancel();

      final cleanTitle =
          (titleOverride != null && titleOverride.trim().isNotEmpty)
          ? titleOverride.trim()
          : _titleFromFileName(picked.name);
      final localId = 'local_${DateTime.now().millisecondsSinceEpoch}';
      final dir = await ref.read(ingestDirectoryResolverProvider)();
      await ref
          .read(mediaStorageManagerProvider)
          .saveProjectMetadata(
            mediaDir: dir,
            metadata: ProjectMetadata(
              videoId: localId,
              title: cleanTitle,
              channelName: credit,
              durationSeconds: 0,
              sourceType: 'local',
              updatedAt: DateTime.now(),
            ),
          );
      await ref
          .read(mediaStorageManagerProvider)
          .pruneOldSources(
            mediaDir: dir,
            keepVideoId: localId,
            maxCachedSources: 1,
          );

      AppLogger.info(
        'Ingest',
        'Imported local video name=${picked.name} bytes=$bytes credit=$credit',
      );

      state = state.copyWith(
        isLoading: false,
        clearError: true,
        searchResults: const [],
        selectedVideo: SourceVideoMetadata(
          videoId: localId,
          title: cleanTitle,
          channelName: credit,
          channelId: 'local',
          duration: Duration.zero,
          license: VideoLicense.unknown,
        ),
        captionTracks: const [],
        clearSelectedTrackInfo: true,
        clearLoadedCaptions: true,
        downloadStage: DownloadStage.completed,
        progress: DownloadProgress(
          bytesReceived: bytes,
          totalBytes: bytes,
          resumedFromBytes: 0,
          outputPath: picked.path,
          isComplete: true,
        ),
        downloadedFilePath: picked.path,
      );
    } catch (e, st) {
      AppLogger.error('Ingest', 'Local video import failed', e, st);
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Could not import local video: $e',
      );
    }
  }

  Future<void> importLocalCaptions() async {
    final video = state.selectedVideo;
    if (video == null) {
      state = state.copyWith(
        errorMessage:
            'Select or import a video first before attaching captions.',
      );
      return;
    }

    try {
      final picker = ref.read(localMediaPickerProvider);
      final picked = await picker.pickSubtitleFile();
      if (picked == null) {
        return;
      }

      final lowerName = picked.name.toLowerCase();
      if (!lowerName.endsWith('.srt') && !lowerName.endsWith('.vtt')) {
        state = state.copyWith(
          errorMessage: 'Please select a .srt or .vtt captions file.',
        );
        return;
      }

      final raw = await picker.readTextFile(picked.path);
      final cues = parseSubtitleText(raw);
      if (cues.isEmpty) {
        state = state.copyWith(
          errorMessage: 'No valid caption cues found in ${picked.name}.',
        );
        return;
      }

      final trackInfo = CaptionTrackInfo(
        id: 'local:${picked.name}',
        languageCode: 'und',
        languageName: 'Local (${picked.name})',
        isAutoGenerated: false,
      );

      final updatedDuration = video.duration > Duration.zero
          ? video.duration
          : cues.last.end;

      AppLogger.info(
        'Ingest',
        'Loaded local captions file=${picked.name} cues=${cues.length}',
      );

      state = state.copyWith(
        clearError: true,
        selectedVideo: SourceVideoMetadata(
          videoId: video.videoId,
          title: video.title,
          channelName: video.channelName,
          channelId: video.channelId,
          duration: updatedDuration,
          license: video.license,
          thumbnailUrl: video.thumbnailUrl,
          isLive: video.isLive,
        ),
        selectedTrackInfo: trackInfo,
        loadedCaptions: CaptionTrack(info: trackInfo, cues: cues),
      );
    } catch (e, st) {
      AppLogger.error('Ingest', 'Local caption import failed', e, st);
      state = state.copyWith(errorMessage: 'Could not read captions file: $e');
    }
  }

  /// Resets ingest state cleanly when starting a new project or finishing export.
  Future<void> reset() async {
    await _downloadSub?.cancel();
    _downloadSub = null;
    _cancelToken?.cancel();
    _cancelToken = null;
    state = const IngestState();
  }

  /// Lazily resolves a streamable `previewUrl` if not yet fetched.
  Future<String?> ensurePreviewUrl() async {
    final video = state.selectedVideo;
    if (video == null || video.channelId == 'local') {
      return null;
    }
    if (state.previewUrl != null && state.previewUrl!.isNotEmpty) {
      return state.previewUrl;
    }
    try {
      final url = await ref
          .read(youtubeSourceProvider)
          .resolvePreviewUrl(video.videoId);
      if (ref.mounted && url != null && url.isNotEmpty) {
        state = state.copyWith(previewUrl: url);
      }
      return url;
    } catch (_) {
      return null;
    }
  }

  /// Cancels any active silent source preparation for export.
  void cancelSourcePreparation() {
    _cancelToken?.cancel();
  }

  /// Ensures a local playable source MP4 exists for FFmpeg rendering, fetching
  /// it silently via [YouTubeSource.downloadVideoStream] if not yet cached.
  Future<String?> prepareSourceForExport({
    required void Function(double fraction) onProgress,
  }) async {
    final video = state.selectedVideo;
    if (video == null) {
      return null;
    }

    final existingPath = state.downloadedFilePath;
    if (existingPath != null && existingPath.isNotEmpty) {
      onProgress(1.0);
      return existingPath;
    }

    if (video.channelId == 'local') {
      return null;
    }

    final dir = await ref.read(ingestDirectoryResolverProvider)();
    final storage = ref.read(mediaStorageManagerProvider);
    final cached = await storage.findCachedSource(
      mediaDir: dir,
      videoId: video.videoId,
    );
    if (cached != null) {
      state = state.copyWith(
        downloadStage: DownloadStage.completed,
        downloadedFilePath: cached.path,
        isCachedDownload: true,
        cachedSizeBytes: cached.sizeBytes,
      );
      onProgress(1.0);
      return cached.path;
    }

    await storage.pruneOldSources(
      mediaDir: dir,
      keepVideoId: video.videoId,
      maxCachedSources: 1,
    );

    await _downloadSub?.cancel();
    _downloadSub = null;
    final token = IngestCancelToken();
    _cancelToken = token;

    final maxHeight =
        ref.read(entitlementProvider).value?.data.limits.maxResolution ?? 720;
    final destPath = '$dir/${video.videoId}.mp4';

    final stream = ref
        .read(youtubeSourceProvider)
        .downloadVideoStream(
          videoId: video.videoId,
          destinationPath: destPath,
          maxHeight: maxHeight,
          cancelToken: token,
        );

    String? completedPath;
    await for (final event in stream) {
      if (token.isCancelled) {
        throw const IngestFailure(
          kind: IngestFailureKind.cancelled,
          userMessage: 'Export cancelled.',
        );
      }
      final frac = (event.fraction ?? 0.0).clamp(0.0, 1.0);
      onProgress(frac);
      if (event.isComplete) {
        completedPath = event.outputPath;
      }
    }

    final finalPath = completedPath ?? destPath;
    await storage.pruneOldSources(
      mediaDir: dir,
      keepVideoId: video.videoId,
      maxCachedSources: 1,
    );
    if (ref.mounted) {
      state = state.copyWith(
        downloadStage: DownloadStage.completed,
        downloadedFilePath: finalPath,
        isCachedDownload: false,
      );
    }
    onProgress(1.0);
    return finalPath;
  }

  void clearCachedDownloadStateIfDeleted(String deletedPath) {
    if (state.downloadedFilePath == deletedPath) {
      state = state.copyWith(
        downloadStage: DownloadStage.idle,
        clearDownloadedFilePath: true,
        isCachedDownload: false,
        clearCachedSizeBytes: true,
        clearProgress: true,
      );
    }
  }

  void clearAllCachedDownloadState() {
    if (state.downloadedFilePath != null &&
        state.selectedVideo?.channelId != 'local') {
      state = state.copyWith(
        downloadStage: DownloadStage.idle,
        clearDownloadedFilePath: true,
        isCachedDownload: false,
        clearCachedSizeBytes: true,
        clearProgress: true,
      );
    }
  }

  static String _titleFromFileName(String fileName) {
    final dotIdx = fileName.lastIndexOf('.');
    final base = dotIdx > 0 ? fileName.substring(0, dotIdx) : fileName;
    final cleaned = base.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    return cleaned.isEmpty ? 'Local Video' : cleaned;
  }
}

final ingestControllerProvider =
    NotifierProvider<IngestController, IngestState>(IngestController.new);
