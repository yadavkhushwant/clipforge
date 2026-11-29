import 'dart:async';

import 'package:clipforge/core/interfaces/video_renderer.dart';
import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/core/models/user_preferences.dart';
import 'package:clipforge/core/providers/app_providers.dart';
import 'package:clipforge/features/home/home_screen.dart';
import 'package:clipforge/features/ingest/ingest_controller.dart';
import 'package:clipforge/features/ingest/ingest_screen.dart';
import 'package:clipforge/features/ingest/media_storage_manager.dart';
import 'package:clipforge/features/render/clip_video_player.dart';
import 'package:clipforge/features/render/trim_render_controller.dart';
import 'package:clipforge/features/render/trim_render_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _PreviewYouTubeSource implements YouTubeSource {
  @override
  Future<List<SourceVideoMetadata>> searchVideos(
    String query, {
    bool creativeCommonsOnly = false,
  }) async => const [];

  @override
  Future<SourceVideoMetadata> fetchMetadata(String urlOrId) async =>
      const SourceVideoMetadata(
        videoId: 'ytPrev00001',
        title: 'Previewable Talk',
        channelName: 'CreatorOne',
        channelId: 'UC1',
        duration: Duration(minutes: 2),
        license: VideoLicense.creativeCommons,
      );

  @override
  Future<List<CaptionTrackInfo>> fetchCaptionTracks(String videoId) async =>
      const [];

  @override
  Future<CaptionTrack> fetchCaptions({
    required String videoId,
    required CaptionTrackInfo track,
  }) => throw UnimplementedError();

  @override
  Future<String?> resolvePreviewUrl(String videoId) async =>
      'https://example.com/preview/$videoId.mp4';

  @override
  Future<List<VideoComment>> fetchTopComments(
    String videoId, {
    int maxPages = 2,
  }) async => const [];

  @override
  Stream<DownloadProgress> downloadVideoStream({
    required String videoId,
    required String destinationPath,
    int maxHeight = 720,
    IngestCancelToken? cancelToken,
  }) => const Stream.empty();
}

class _FakeStorageWithReels implements MediaStorageManager {
  _FakeStorageWithReels(this.reels);

  final List<SavedReelInfo> reels;

  @override
  Future<CachedSourceInfo?> findCachedSource({
    required String mediaDir,
    required String videoId,
  }) async => null;

  @override
  Future<List<CachedSourceInfo>> listCachedSources({
    required String mediaDir,
  }) async => const [];

  @override
  Future<void> deleteCachedSourceFile(String path) async {}

  @override
  Future<int> clearAllCachedSources({required String mediaDir}) async => 0;

  @override
  Future<void> deleteSourceFiles({
    required String mediaDir,
    required String videoId,
  }) async {}

  @override
  Future<void> saveProjectMetadata({
    required String mediaDir,
    required ProjectMetadata metadata,
  }) async {}

  @override
  Future<List<SavedReelInfo>> listSavedReels({
    required String mediaDir,
  }) async => reels;

  @override
  Future<List<VideoProjectGroup>> listVideoProjects({
    required String mediaDir,
  }) async {
    final grouped = <String, List<SavedReelInfo>>{};
    for (final reel in reels) {
      final id = reel.videoId.isNotEmpty
          ? reel.videoId
          : extractVideoIdFromReelName(reel.name);
      grouped.putIfAbsent(id, () => []).add(reel);
    }
    return [
      for (final entry in grouped.entries)
        VideoProjectGroup(
          videoId: entry.key,
          title: 'Project ${entry.key}',
          channelName: 'Creator',
          reels: entry.value,
          totalSizeBytes: entry.value.fold<int>(0, (s, r) => s + r.sizeBytes),
          latestModifiedAt: entry.value.first.modifiedAt,
        ),
    ];
  }

  @override
  Future<void> deleteSavedReel(String path) async {}

  @override
  Future<int> deleteAllSavedReels({required String mediaDir}) async => 0;

  @override
  Future<void> deleteProject({
    required String mediaDir,
    required String videoId,
  }) async {}

  @override
  Future<int> pruneOldSources({
    required String mediaDir,
    String? keepVideoId,
    int maxCachedSources = 2,
    Duration maxAge = const Duration(hours: 24),
  }) async => 0;
}

class _FakeRendererQuick implements VideoRenderer {
  @override
  Stream<RenderProgress> renderClip(RenderClipRequest request) async* {
    yield RenderProgress(
      fraction: 1.0,
      stage: RenderStage.completed,
      outputPath: request.outputPath,
      isComplete: true,
    );
  }

  @override
  Future<void> cancelActiveRender() async {}
}

class _FixedPrefs extends UserPreferencesNotifier {
  @override
  Future<UserPreferences> build() async => const UserPreferences(
    rightsConfirmed: true,
    creativeCommonsOnlyDefault: false,
  );
}

void main() {
  testWidgets(
    'IngestScreen shows YouTube video preview player when Preview YouTube Video is tapped',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            youtubeSourceProvider.overrideWithValue(_PreviewYouTubeSource()),
            mediaStorageManagerProvider.overrideWithValue(
              _FakeStorageWithReels(const []),
            ),
            ingestDirectoryResolverProvider.overrideWithValue(
              () async => '/tmp/clipforge_media',
            ),
            authUserProvider.overrideWithValue(const AsyncData(null)),
            entitlementProvider.overrideWithBuild((_, _) async => null),
            userPreferencesProvider.overrideWith(() => _FixedPrefs()),
            videoPreviewBuilderProvider.overrideWithValue(
              (
                context, {
                filePath,
                networkUrl,
                trimStart,
                trimEnd,
                targetAspectRatio,
                maxHeight = 220,
                autoPlay = false,
                onDurationResolved,
              }) => Text('MOCK_PLAYER net=$networkUrl file=$filePath'),
            ),
          ],
          child: const MaterialApp(home: IngestScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'ytPrev00001');
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();

      // Preview stream loads automatically without requiring download.
      expect(
        find.text(
          'MOCK_PLAYER net=https://example.com/preview/ytPrev00001.mp4 file=null',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'TrimRenderScreen displays source trim preview player with synced trim bounds',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          youtubeSourceProvider.overrideWithValue(_PreviewYouTubeSource()),
          videoRendererProvider.overrideWithValue(_FakeRendererQuick()),
          mediaStorageManagerProvider.overrideWithValue(
            _FakeStorageWithReels(const []),
          ),
          ingestDirectoryResolverProvider.overrideWithValue(
            () async => '/tmp/clipforge_media',
          ),
          authUserProvider.overrideWithValue(const AsyncData(null)),
          entitlementProvider.overrideWithBuild((_, _) async => null),
          userPreferencesProvider.overrideWith(() => _FixedPrefs()),
          videoPreviewBuilderProvider.overrideWithValue(
            (
              context, {
              filePath,
              networkUrl,
              trimStart,
              trimEnd,
              targetAspectRatio,
              maxHeight = 220,
              autoPlay = false,
              onDurationResolved,
            }) => Text(
              'TRIM_PLAYER file=$filePath start=${trimStart?.inSeconds} end=${trimEnd?.inSeconds}',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: TrimRenderScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Seed local video state after initial async provider resolution.
      container
          .read(ingestControllerProvider.notifier)
          .state = const IngestState(
        selectedVideo: SourceVideoMetadata(
          videoId: 'local_1',
          title: 'Local MP4',
          channelName: '@Creator',
          channelId: 'local',
          duration: Duration(seconds: 40),
          license: VideoLicense.unknown,
        ),
        downloadStage: DownloadStage.completed,
        downloadedFilePath: '/tmp/local_1.mp4',
      );
      await tester.pumpAndSettle();

      expect(find.text('9:16 Studio Stage'), findsOneWidget);
      expect(
        find.text('TRIM_PLAYER file=/tmp/local_1.mp4 start=0 end=20'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'HomeScreen lists projects by video and opens project sheet to play 9:16 reel',
    (tester) async {
      final savedReels = [
        SavedReelInfo(
          path: '/tmp/clipforge_media/reel_vid1_5_25.mp4',
          name: 'reel_vid1_5_25.mp4',
          videoId: 'vid1',
          sizeBytes: 3 * 1024 * 1024,
          modifiedAt: DateTime(2026, 11, 28),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaStorageManagerProvider.overrideWithValue(
              _FakeStorageWithReels(savedReels),
            ),
            ingestDirectoryResolverProvider.overrideWithValue(
              () async => '/tmp/clipforge_media',
            ),
            authUserProvider.overrideWithValue(const AsyncData(null)),
            entitlementProvider.overrideWithBuild((_, _) async => null),
            userPreferencesProvider.overrideWith(() => _FixedPrefs()),
            videoPreviewBuilderProvider.overrideWithValue(
              (
                context, {
                filePath,
                networkUrl,
                trimStart,
                trimEnd,
                targetAspectRatio,
                maxHeight = 220,
                autoPlay = false,
                onDurationResolved,
              }) => Text(
                'REEL_PLAYER file=$filePath ratio=${targetAspectRatio?.toStringAsFixed(2)}',
              ),
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your Projects'), findsOneWidget);
      expect(find.text('Project vid1'), findsOneWidget);

      await tester.ensureVisible(find.text('Project vid1'));
      await tester.tap(find.text('Project vid1'));
      await tester.pumpAndSettle();

      expect(find.text('Reel #1'), findsOneWidget);
      await tester.tap(find.text('Reel #1'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'REEL_PLAYER file=/tmp/clipforge_media/reel_vid1_5_25.mp4 ratio=0.56',
        ),
        findsOneWidget,
      );
    },
  );
}
