import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/interfaces/youtube_source.dart';
import '../../core/providers/app_providers.dart';
import 'caption_parser.dart';
import 'youtube_explode_source.dart';

final youtubeSourceProvider = Provider<YouTubeSource>((ref) {
  final source = YoutubeExplodeSource();
  ref.onDispose(source.dispose);
  return source;
});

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
    this.downloadStage = DownloadStage.idle,
    this.progress,
    this.downloadedFilePath,
    this.errorMessage,
  });

  final bool creativeCommonsOnly;
  final bool isLoading;
  final List<SourceVideoMetadata> searchResults;
  final SourceVideoMetadata? selectedVideo;
  final List<CaptionTrackInfo> captionTracks;
  final CaptionTrackInfo? selectedTrackInfo;
  final CaptionTrack? loadedCaptions;
  final DownloadStage downloadStage;
  final DownloadProgress? progress;
  final String? downloadedFilePath;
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
    DownloadStage? downloadStage,
    DownloadProgress? progress,
    bool clearProgress = false,
    String? downloadedFilePath,
    bool clearDownloadedFilePath = false,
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
      downloadStage: downloadStage ?? this.downloadStage,
      progress: clearProgress ? null : (progress ?? this.progress),
      downloadedFilePath: clearDownloadedFilePath
          ? null
          : (downloadedFilePath ?? this.downloadedFilePath),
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

    final ccDefault =
        ref.watch(userPreferencesProvider).value?.creativeCommonsOnlyDefault ??
        false;
    return IngestState(creativeCommonsOnly: ccDefault);
  }

  void toggleCreativeCommons(bool value) {
    state = state.copyWith(creativeCommonsOnly: value);
  }

  Future<void> submitQueryOrUrl(String input) async {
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
            ? 'No matching videos found. Try adjusting your query or Creative Commons filter.'
            : null,
      );
    } on IngestFailure catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.userMessage);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Could not complete YouTube search right now. Please try again.',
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
      downloadStage: DownloadStage.idle,
      clearProgress: true,
      clearDownloadedFilePath: true,
    );

    final source = ref.read(youtubeSourceProvider);
    try {
      final metadata = await source.fetchMetadata(urlOrId);
      final tracks = await source.fetchCaptionTracks(metadata.videoId);
      final preferredTrack = tracks
          .where((t) => t.languageCode.startsWith('en'))
          .firstOrNull ??
          tracks.firstOrNull;

      CaptionTrack? loaded;
      if (preferredTrack != null) {
        loaded = await source.fetchCaptions(
          videoId: metadata.videoId,
          track: preferredTrack,
        );
      }

      state = state.copyWith(
        isLoading: false,
        selectedVideo: metadata,
        captionTracks: tracks,
        selectedTrackInfo: preferredTrack,
        loadedCaptions: loaded,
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

  Future<void> startOrResumeDownload() async {
    final video = state.selectedVideo;
    if (video == null || state.downloadStage == DownloadStage.downloading) {
      return;
    }

    unawaited(_downloadSub?.cancel());
    _cancelToken = IngestCancelToken();

    final maxHeight =
        ref.read(entitlementProvider).value?.data.limits.maxResolution ?? 720;
    final dir = await ref.read(ingestDirectoryResolverProvider)();
    final destPath = '$dir/${video.videoId}.mp4';

    state = state.copyWith(
      downloadStage: DownloadStage.downloading,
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
        state = state.copyWith(
          progress: progress,
          downloadStage: progress.isComplete
              ? DownloadStage.completed
              : DownloadStage.downloading,
          downloadedFilePath: progress.isComplete ? progress.outputPath : null,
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
}

final ingestControllerProvider =
    NotifierProvider<IngestController, IngestState>(IngestController.new);
