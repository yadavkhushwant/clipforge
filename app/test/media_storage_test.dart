import 'dart:io';

import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/core/models/user_preferences.dart';
import 'package:clipforge/core/providers/app_providers.dart';
import 'package:clipforge/features/ingest/ingest_controller.dart';
import 'package:clipforge/features/ingest/ingest_screen.dart';
import 'package:clipforge/features/ingest/media_storage_manager.dart';
import 'package:clipforge/features/settings/storage_management_sheet.dart';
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
  Future<List<CachedSourceInfo>> listCachedSources({
    required String mediaDir,
  }) async => cached != null ? [cached!] : const [];

  @override
  Future<void> deleteCachedSourceFile(String path) async {
    deleted = true;
    cached = null;
  }

  @override
  Future<int> clearAllCachedSources({required String mediaDir}) async {
    final had = cached != null ? 1 : 0;
    deleted = true;
    cached = null;
    return had;
  }

  @override
  Future<void> saveProjectMetadata({
    required String mediaDir,
    required ProjectMetadata metadata,
  }) async {}

  @override
  Future<List<SavedReelInfo>> listSavedReels({
    required String mediaDir,
  }) async => const [];

  @override
  Future<List<VideoProjectGroup>> listVideoProjects({
    required String mediaDir,
  }) async => const [];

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

      // Default single-source policy removes older source downloads when another is active.
      final prunedToOne = await manager.pruneOldSources(
        mediaDir: tempDir.path,
        keepVideoId: 'vidActive',
      );
      expect(prunedToOne, 1);
      expect(reelFile.existsSync(), isTrue);
      expect(activeSource.existsSync(), isTrue);
      expect(recentSource.existsSync(), isFalse);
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
      expect(find.text('Saved for Offline • 2.0 MB'), findsOneWidget);
      expect(find.text('Re-sync Source'), findsOneWidget);
      expect(find.text('Find Best Clips'), findsOneWidget);
      expect(find.text('Open Editor'), findsOneWidget);

      // Explicit Re-sync Source deletes old source and downloads fresh
      await tester.ensureVisible(find.text('Re-sync Source'));
      await tester.tap(find.text('Re-sync Source'));
      await tester.pumpAndSettle();

      expect(storage.deleted, isTrue);
      expect(source.downloadCalls, 1);
      expect(find.text('Find Best Clips'), findsOneWidget);
    },
  );

  test(
    'DeviceMediaStorageManager segregates reels into projects by videoId and deletes projects',
    () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'clipforge_proj_test_',
      );
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      const manager = DeviceMediaStorageManager();
      await manager.saveProjectMetadata(
        mediaDir: tempDir.path,
        metadata: ProjectMetadata(
          videoId: 'vidAlpha',
          title: 'Alpha Podcast',
          channelName: '@AlphaHost',
          updatedAt: DateTime(2026, 11, 29, 10),
        ),
      );
      await manager.saveProjectMetadata(
        mediaDir: tempDir.path,
        metadata: ProjectMetadata(
          videoId: 'vidBeta',
          title: 'Beta Keynote',
          channelName: '@BetaDev',
          updatedAt: DateTime(2026, 11, 29, 11),
        ),
      );

      File(
        '${tempDir.path}/reel_vidAlpha_0_20.mp4',
      ).writeAsBytesSync(List.filled(64, 1));
      File(
        '${tempDir.path}/reel_vidAlpha_30_50.mp4',
      ).writeAsBytesSync(List.filled(64, 2));
      File(
        '${tempDir.path}/reel_vidBeta_5_25.mp4',
      ).writeAsBytesSync(List.filled(64, 3));

      final projects = await manager.listVideoProjects(mediaDir: tempDir.path);
      expect(projects, hasLength(2));
      final alpha = projects.firstWhere((p) => p.videoId == 'vidAlpha');
      expect(alpha.title, 'Alpha Podcast');
      expect(alpha.channelName, '@AlphaHost');
      expect(alpha.reels, hasLength(2));

      await manager.deleteProject(mediaDir: tempDir.path, videoId: 'vidAlpha');
      final remaining = await manager.listVideoProjects(mediaDir: tempDir.path);
      expect(remaining, hasLength(1));
      expect(remaining.single.videoId, 'vidBeta');
    },
  );

  testWidgets(
    'StorageManagementCard and sheet show details and delete cached sources and reels',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'clipforge_storage_ui_',
      );
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      const manager = DeviceMediaStorageManager();
      await manager.saveProjectMetadata(
        mediaDir: tempDir.path,
        metadata: ProjectMetadata(
          videoId: 'srcVid01',
          title: 'Keynote Deep Dive',
          channelName: '@KeynoteCreator',
          updatedAt: DateTime(2026, 11, 29, 12),
        ),
      );
      File(
        '${tempDir.path}/srcVid01.mp4',
      ).writeAsBytesSync(List.filled(2048, 5));
      File(
        '${tempDir.path}/reel_srcVid01_0_20.mp4',
      ).writeAsBytesSync(List.filled(4096, 7));

      final sources = await manager.listCachedSources(mediaDir: tempDir.path);
      expect(sources, hasLength(1));
      expect(sources.single.title, 'Keynote Deep Dive');
      expect(sources.single.channelName, '@KeynoteCreator');
      expect(sources.single.isPartial, isFalse);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ingestDirectoryResolverProvider.overrideWithValue(
              () async => tempDir.path,
            ),
            authUserProvider.overrideWithValue(const AsyncData(null)),
            userPreferencesProvider.overrideWith(() => _FixedUserPrefs()),
          ],
          child: const MaterialApp(
            home: Scaffold(body: StorageManagementCard()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Storage Management'), findsOneWidget);
      expect(find.textContaining('Source cache: 1 video(s)'), findsOneWidget);
      expect(find.textContaining('Exported reels: 1 reel(s)'), findsOneWidget);

      await tester.tap(find.text('Manage Storage'));
      await tester.pumpAndSettle();

      expect(find.text('Cached Source Videos (1)'), findsOneWidget);
      expect(find.text('Exported Reels (1)'), findsOneWidget);
      expect(find.text('Keynote Deep Dive'), findsNWidgets(2));
      expect(find.textContaining('srcVid01.mp4'), findsOneWidget);
      expect(find.textContaining('reel_srcVid01_0_20.mp4'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete cached video'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Cached Video?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(File('${tempDir.path}/srcVid01.mp4').existsSync(), isTrue);

      await tester.tap(find.byTooltip('Delete cached video'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Cached Source Videos (0)'), findsOneWidget);
      expect(File('${tempDir.path}/srcVid01.mp4').existsSync(), isFalse);

      await tester.tap(find.byTooltip('Delete reel'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Reel?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Exported Reels (0)'), findsOneWidget);
      expect(
        File('${tempDir.path}/reel_srcVid01_0_20.mp4').existsSync(),
        isFalse,
      );
    },
  );
}
