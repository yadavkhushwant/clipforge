import 'dart:io';

import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/core/models/user_preferences.dart';
import 'package:clipforge/core/providers/app_providers.dart';
import 'package:clipforge/features/ingest/ingest_controller.dart';
import 'package:clipforge/features/ingest/ingest_screen.dart';
import 'package:clipforge/features/ingest/media_storage_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _TrackingYouTubeSource implements YouTubeSource {
  int downloadCalls = 0;

  static const sampleVideo = SourceVideoMetadata(
    videoId: 'cachedVid01',
    title: 'Cached Talk',
    channelName: 'TechChannel',
    channelId: 'UC99',
    duration: Duration(minutes: 4),
    license: VideoLicense.creativeCommons,
  );

  @override
  Future<List<SourceVideoMetadata>> searchVideos(
    String query, {
    bool creativeCommonsOnly = false,
  }) async => const [sampleVideo];

  @override
  Future<SourceVideoMetadata> fetchMetadata(String urlOrId) async =>
      sampleVideo;

  @override
  Future<List<CaptionTrackInfo>> fetchCaptionTracks(String videoId) async =>
      const [];

  @override
  Future<CaptionTrack> fetchCaptions({
    required String videoId,
    required CaptionTrackInfo track,
  }) => throw UnimplementedError();

  @override
  Future<String?> resolvePreviewUrl(String videoId) async => null;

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
  }) async* {
    downloadCalls += 1;
    yield DownloadProgress(
      bytesReceived: 2048,
      totalBytes: 2048,
      resumedFromBytes: 0,
      outputPath: destinationPath,
      isComplete: true,
    );
  }
}

class _FakeMediaStorageManager implements MediaStorageManager {
  _FakeMediaStorageManager({this.cached});

  CachedSourceInfo? cached;
  bool deleted = false;
  int pruneCount = 0;

  @override
  Future<CachedSourceInfo?> findCachedSource({
    required String mediaDir,
    required String videoId,
  }) async => cached;

  @override
  Future<void> deleteSourceFiles({
    required String mediaDir,
    required String videoId,
  }) async {
    deleted = true;
    cached = null;
  }

  @override
  Future<List<SavedReelInfo>> listSavedReels({
    required String mediaDir,
  }) async => const [];

  @override
  Future<void> deleteSavedReel(String path) async {}

  @override
  Future<int> pruneOldSources({
    required String mediaDir,
    String? keepVideoId,
    int maxCachedSources = 2,
    Duration maxAge = const Duration(hours: 24),
  }) async {
    pruneCount += 1;
    return 0;
  }
}

class _FixedUserPrefs extends UserPreferencesNotifier {
  @override
  Future<UserPreferences> build() async => const UserPreferences(
    rightsConfirmed: true,
    creativeCommonsOnlyDefault: false,
  );
}

void main() {
  test(
    'DeviceMediaStorageManager prunes scratch/old sources while keeping active source & exported reels',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('clipforge_prune_');
      addTearDown(() => tempDir.delete(recursive: true));

      final reelFile = File('${tempDir.path}/reel_vid1_0_20.mp4')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final assScratch = File('${tempDir.path}/reel_vid1_0_20.mp4.captions.ass')
        ..writeAsStringSync('ASS');
      final partScratch = File('${tempDir.path}/reel_vid1_0_20.mp4.part.mp4')
        ..writeAsBytesSync([9]);
      final activeSource = File('${tempDir.path}/vidActive.mp4')
        ..writeAsBytesSync(List.filled(100, 7));
      final recentSource = File('${tempDir.path}/vidRecent.mp4')
        ..writeAsBytesSync(List.filled(100, 8));
      final staleSource = File('${tempDir.path}/vidOld.mp4')
        ..writeAsBytesSync(List.filled(100, 6));
      staleSource.setLastModifiedSync(
        DateTime.now().subtract(const Duration(hours: 48)),
      );

      const manager = DeviceMediaStorageManager();
      final cached = await manager.findCachedSource(
        mediaDir: tempDir.path,
        videoId: 'vidActive',
      );
      expect(cached, isNotNull);
      expect(cached!.sizeBytes, 100);

      final deleted = await manager.pruneOldSources(
        mediaDir: tempDir.path,
        keepVideoId: 'vidActive',
        maxCachedSources: 2,
      );

      expect(deleted, greaterThanOrEqualTo(3));
      expect(reelFile.existsSync(), isTrue);
      expect(activeSource.existsSync(), isTrue);
      expect(recentSource.existsSync(), isTrue);
      expect(assScratch.existsSync(), isFalse);
      expect(partScratch.existsSync(), isFalse);
      expect(staleSource.existsSync(), isFalse);
    },
  );

  testWidgets(
    'IngestScreen reuses already-downloaded cache instead of redownloading unless user chooses Re-download',
    (tester) async {
      final source = _TrackingYouTubeSource();
      final storage = _FakeMediaStorageManager(
        cached: CachedSourceInfo(
          path: '/tmp/clipforge_media/cachedVid01.mp4',
          sizeBytes: 2 * 1024 * 1024,
          modifiedAt: DateTime(2026, 11, 28),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            youtubeSourceProvider.overrideWithValue(source),
            mediaStorageManagerProvider.overrideWithValue(storage),
            ingestDirectoryResolverProvider.overrideWithValue(
              () async => '/tmp/clipforge_media',
            ),
            authUserProvider.overrideWithValue(const AsyncData(null)),
            entitlementProvider.overrideWithBuild((_, _) async => null),
            userPreferencesProvider.overrideWith(() => _FixedUserPrefs()),
          ],
          child: const MaterialApp(home: IngestScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'cachedVid01');
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();

      // Reuses existing cached file without calling downloadVideoStream
      expect(source.downloadCalls, 0);
      expect(find.text('Using cached video (2.0 MB)'), findsOneWidget);
      expect(find.text('Re-download'), findsOneWidget);

      // Explicit Re-download deletes old source and downloads fresh
      await tester.ensureVisible(find.text('Re-download'));
      await tester.tap(find.text('Re-download'));
      await tester.pumpAndSettle();

      expect(storage.deleted, isTrue);
      expect(source.downloadCalls, 1);
      expect(
        find.text('Downloaded: /tmp/clipforge_media/cachedVid01.mp4'),
        findsOneWidget,
      );
    },
  );
}
