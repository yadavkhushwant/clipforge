import 'package:clipforge/core/interfaces/highlight_detector.dart';
import 'package:clipforge/core/interfaces/video_renderer.dart';
import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/core/models/quota_dto.dart';
import 'package:clipforge/core/models/remote_config_dto.dart';
import 'package:clipforge/core/models/user_preferences.dart';
import 'package:clipforge/core/network/api_client.dart';
import 'package:clipforge/core/providers/app_providers.dart';
import 'package:clipforge/core/storage/offline_cache_repository.dart';
import 'package:clipforge/core/theme/app_theme.dart';
import 'package:clipforge/features/auth/auth_repository.dart';
import 'package:clipforge/features/highlights/highlights_controller.dart';
import 'package:clipforge/features/highlights/highlights_screen.dart';
import 'package:clipforge/features/highlights/mode_a/algorithmic_highlight_detector.dart';
import 'package:clipforge/features/highlights/mode_b/slm_providers.dart';
import 'package:clipforge/features/home/home_screen.dart';
import 'package:clipforge/features/ingest/ingest_controller.dart';
import 'package:clipforge/features/render/clip_video_player.dart';
import 'package:clipforge/features/render/media_export_service.dart';
import 'package:clipforge/features/render/trim_render_controller.dart';
import 'package:clipforge/features/render/trim_render_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

class _TrackingApiClient extends ClipForgeApiClient {
  _TrackingApiClient(OfflineCacheRepository cache)
    : super(dio: Dio(), readAccessToken: () async => 'jwt', cache: cache);

  int reserveCalls = 0;
  int commitCalls = 0;
  int releaseCalls = 0;
  final List<int> reservedClipCounts = [];

  @override
  Future<QuotaReserveDto> reserveQuota({
    required String idempotencyKey,
    int clipCount = 1,
  }) async {
    reserveCalls++;
    reservedClipCounts.add(clipCount);
    return QuotaReserveDto(
      reservationId: 'res-$reserveCalls',
      status: 'reserved',
      dailyLimit: 20,
      usedCount: reserveCalls - 1,
      reservedCount: 1,
      remaining: 20 - reserveCalls,
      expiresAt: DateTime.utc(2030, 1, 1),
    );
  }

  @override
  Future<QuotaCommitDto> commitQuota(String reservationId) async {
    commitCalls++;
    return QuotaCommitDto(
      reservationId: reservationId,
      status: 'committed',
      dailyLimit: 20,
      usedCount: commitCalls,
      remaining: 20 - commitCalls,
      committedAt: DateTime.utc(2030, 1, 1),
    );
  }

  @override
  Future<QuotaReleaseDto> releaseQuota(String reservationId) async {
    releaseCalls++;
    return QuotaReleaseDto(
      reservationId: reservationId,
      status: 'released',
      dailyLimit: 20,
      usedCount: commitCalls,
      reservedCount: 0,
      remaining: 20 - commitCalls,
    );
  }
}

class _BatchRecordingRenderer implements VideoRenderer {
  final List<RenderClipRequest> requests = [];

  @override
  Stream<RenderProgress> renderClip(RenderClipRequest request) async* {
    requests.add(request);
    yield RenderProgress(
      fraction: 0.4,
      stage: RenderStage.preparing,
      outputPath: request.outputPath,
    );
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

class _RecordingExporter implements MediaExporter {
  final List<String> savedPaths = [];
  final List<String> sharedPaths = [];

  @override
  Future<void> saveToGallery(String videoPath) async {
    savedPaths.add(videoPath);
  }

  @override
  Future<void> shareVideo(String videoPath, {String? text}) async {
    sharedPaths.add(videoPath);
  }
}

class _FixedFiveDetector extends AlgorithmicHighlightDetector {
  const _FixedFiveDetector();

  @override
  Future<List<HighlightCandidate>> detect(HighlightDetectionInput input) async {
    return [
      for (var i = 0; i < 5; i++)
        HighlightCandidate(
          start: Duration(seconds: i * 25),
          end: Duration(seconds: i * 25 + 20),
          score: 0.90 - i * 0.08,
          mode: HighlightMode.algorithmic,
          title: 'Hook Moment #${i + 1}',
          reason: 'Hooks: secret, why; Timed comment burst',
        ),
    ];
  }
}

class _NoopSlmController extends SlmModelDownloadController {
  @override
  SlmModelDownloadState build() => const SlmModelDownloadState();
}

Widget _fakePreview(
  BuildContext context, {
  String? filePath,
  String? networkUrl,
  Duration? trimStart,
  Duration? trimEnd,
  double? targetAspectRatio,
  double maxHeight = 220,
  bool autoPlay = false,
  ValueChanged<Duration>? onDurationResolved,
}) {
  return Container(
    key: ValueKey(
      'preview:${filePath ?? networkUrl}:${targetAspectRatio ?? 0}',
    ),
    height: 60,
    alignment: Alignment.center,
    child: Text(
      'Preview(${trimStart?.inSeconds ?? 0}-${trimEnd?.inSeconds ?? 0})',
    ),
  );
}

void main() {
  testWidgets(
    'HomeScreen shows Default Studio Settings card and persists changes via sheet',
    (tester) async {
      final cache = OfflineCacheRepository(
        keyValueStore: InMemoryKeyValueStore(),
        secureTokenStore: InMemorySecureTokenStore(),
      );
      await cache.savePreferences(
        'user-studio',
        const UserPreferences(rightsConfirmed: true),
      );

      final authRepo1 = FakeAuthRepository(
        initialUser: const AuthUser(id: 'user-studio', email: 'a@b.com'),
      );
      addTearDown(authRepo1.dispose);
      final container = ProviderContainer(
        overrides: [
          offlineCacheRepositoryProvider.overrideWithValue(cache),
          authRepositoryProvider.overrideWithValue(authRepo1),
          authUserProvider.overrideWithValue(
            const AsyncData(AuthUser(id: 'user-studio', email: 'a@b.com')),
          ),
          entitlementProvider.overrideWithBuild((_, _) async => null),
          remoteConfigProvider.overrideWithBuild(
            (_, _) async => CachedResult(
              data: const RemoteConfigDto(
                tiers: <String, TierLimitsDto>{},
                slmModel: SlmModelConfigDto(
                  id: 'qwen-0.5b',
                  name: 'Qwen 0.5B',
                  version: 'v1',
                  url: 'https://example.com/qwen.gguf',
                  sha256: 'abc123',
                  sizeBytes: 350000000,
                  minRamMb: 2048,
                ),
                slmModels: [
                  SlmModelConfigDto(
                    id: 'qwen-0.5b',
                    name: 'Qwen 0.5B',
                    version: 'v1',
                    url: 'https://example.com/qwen.gguf',
                    sha256: 'abc123',
                    sizeBytes: 350000000,
                    minRamMb: 2048,
                  ),
                ],
                quotaReservationTtlSeconds: 600,
              ),
              fromCache: false,
              isStale: false,
            ),
          ),
          slmModelDownloadControllerProvider.overrideWith(
            _NoopSlmController.new,
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reel Presets'), findsOneWidget);
      expect(find.text('Length: Auto (20-45s)'), findsOneWidget);
      expect(find.text('Captions: Classic Bold • On'), findsOneWidget);

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();

      // Update default duration to 30s and caption style to Boxed Pill in sheet.
      await tester.tap(find.text('30s'));
      await tester.pump();
      await tester.ensureVisible(find.text('Boxed Pill'));
      await tester.tap(find.text('Boxed Pill'));
      await tester.pump();
      await tester.ensureVisible(find.text('Save Defaults'));
      await tester.tap(find.text('Save Defaults'));
      await tester.pumpAndSettle();

      expect(find.text('Length: 30s'), findsOneWidget);
      expect(find.text('Captions: Boxed Pill • On'), findsOneWidget);

      final persisted = await cache.loadPreferences('user-studio');
      expect(persisted.defaultClipLengthSeconds, 30);
      expect(persisted.defaultCaptionStyle, 'boxedPill');
    },
  );

  testWidgets(
    'HighlightsScreen defaults to all 5 reels selected, supports preview & deselecting before batch export',
    (tester) async {
      final cache = OfflineCacheRepository(
        keyValueStore: InMemoryKeyValueStore(),
        secureTokenStore: InMemorySecureTokenStore(),
      );
      await cache.savePreferences(
        'user-batch',
        const UserPreferences(
          rightsConfirmed: true,
          defaultCaptionsEnabled: true,
          defaultCaptionStyle: 'boxedPill',
        ),
      );

      final api = _TrackingApiClient(cache);
      final renderer = _BatchRecordingRenderer();
      final exporter = _RecordingExporter();

      final authRepo2 = FakeAuthRepository(
        initialUser: const AuthUser(id: 'user-batch', email: 'b@c.com'),
      );
      addTearDown(authRepo2.dispose);
      final container = ProviderContainer(
        overrides: [
          offlineCacheRepositoryProvider.overrideWithValue(cache),
          authRepositoryProvider.overrideWithValue(authRepo2),
          authUserProvider.overrideWithValue(
            const AsyncData(AuthUser(id: 'user-batch', email: 'b@c.com')),
          ),
          apiClientProvider.overrideWithValue(api),
          entitlementProvider.overrideWithBuild((_, _) async => null),
          remoteConfigProvider.overrideWithBuild((_, _) async => null),
          algorithmicDetectorProvider.overrideWithValue(
            const _FixedFiveDetector(),
          ),
          videoRendererProvider.overrideWithValue(renderer),
          mediaExporterProvider.overrideWithValue(exporter),
          ingestDirectoryResolverProvider.overrideWithValue(
            () async => '/tmp/clipforge_batch',
          ),
          videoPreviewBuilderProvider.overrideWithValue(_fakePreview),
          slmModelDownloadControllerProvider.overrideWith(
            _NoopSlmController.new,
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const HighlightsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      container.read(ingestControllerProvider.notifier).state = IngestState(
        downloadedFilePath: '/tmp/clipforge_batch/vid1.mp4',
        selectedVideo: const SourceVideoMetadata(
          videoId: 'vid1',
          title: 'Long Podcast',
          channelName: 'PodHost',
          duration: Duration(minutes: 4),
          license: VideoLicense.creativeCommons,
        ),
        loadedCaptions: const CaptionTrack(
          info: CaptionTrackInfo(
            id: 'en',
            languageCode: 'en',
            languageName: 'English',
            isAutoGenerated: false,
          ),
          cues: [
            CaptionCue(
              start: Duration(seconds: 2),
              end: Duration(seconds: 12),
              text: 'Why nobody talks about this.',
            ),
          ],
        ),
      );
      await container
          .read(highlightsControllerProvider.notifier)
          .detectFromCurrentIngest();
      await tester.pumpAndSettle();

      expect(find.text('Reel Presets'), findsOneWidget);
      expect(find.text('Suggested Reels (5/5 selected)'), findsOneWidget);
      expect(find.text('Generate & Export 5 Reels'), findsOneWidget);

      // Preview candidate #1 before exporting.
      await tester.ensureVisible(find.text('Preview').first);
      await tester.tap(find.text('Preview').first);
      await tester.pumpAndSettle();
      expect(find.text('Preview Reel #1'), findsOneWidget);
      expect(find.text('Preview(0-20)'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Deselect two reels -> should show 3/5 selected.
      final checkboxes = find.byType(Checkbox);
      await tester.ensureVisible(checkboxes.at(1));
      await tester.tap(checkboxes.at(1));
      await tester.pump();
      await tester.ensureVisible(checkboxes.at(3));
      await tester.tap(checkboxes.at(3));
      await tester.pumpAndSettle();

      expect(find.text('Suggested Reels (3/5 selected)'), findsOneWidget);
      expect(find.text('Generate & Export 3 Reels'), findsOneWidget);

      await tester.ensureVisible(find.text('Generate & Export 3 Reels'));
      await tester.tap(find.text('Generate & Export 3 Reels'));
      await tester.pumpAndSettle();

      expect(renderer.requests.length, 3);
      expect(
        renderer.requests.every(
          (r) => r.captionStyle == CaptionStyle.boxedPill,
        ),
        isTrue,
      );
      expect(api.reserveCalls, 1);
      expect(api.reservedClipCounts, [1]);
      expect(api.commitCalls, 1);
      expect(api.releaseCalls, 0);
      expect(exporter.savedPaths.length, 3);
      expect(
        find.text('Generated & exported 3 reel(s) to your device gallery!'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'TrimRenderScreen supports Quick Length presets and pre-export reel preview',
    (tester) async {
      final cache = OfflineCacheRepository(
        keyValueStore: InMemoryKeyValueStore(),
        secureTokenStore: InMemorySecureTokenStore(),
      );
      await cache.savePreferences(
        'user-trim',
        const UserPreferences(rightsConfirmed: true),
      );

      final api = _TrackingApiClient(cache);
      final renderer = _BatchRecordingRenderer();
      final exporter = _RecordingExporter();

      final authRepo3 = FakeAuthRepository(
        initialUser: const AuthUser(id: 'user-trim', email: 'c@d.com'),
      );
      addTearDown(authRepo3.dispose);
      final container = ProviderContainer(
        overrides: [
          offlineCacheRepositoryProvider.overrideWithValue(cache),
          authRepositoryProvider.overrideWithValue(authRepo3),
          authUserProvider.overrideWithValue(
            const AsyncData(AuthUser(id: 'user-trim', email: 'c@d.com')),
          ),
          apiClientProvider.overrideWithValue(api),
          entitlementProvider.overrideWithBuild((_, _) async => null),
          remoteConfigProvider.overrideWithBuild((_, _) async => null),
          videoRendererProvider.overrideWithValue(renderer),
          mediaExporterProvider.overrideWithValue(exporter),
          ingestDirectoryResolverProvider.overrideWithValue(
            () async => '/tmp/clipforge_trim',
          ),
          videoPreviewBuilderProvider.overrideWithValue(_fakePreview),
          slmModelDownloadControllerProvider.overrideWith(
            _NoopSlmController.new,
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const TrimRenderScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      container.read(ingestControllerProvider.notifier).state = IngestState(
        downloadedFilePath: '/tmp/clipforge_trim/src.mp4',
        selectedVideo: const SourceVideoMetadata(
          videoId: 'src1',
          title: 'Tech Talk',
          channelName: 'DevChannel',
          duration: Duration(seconds: 90),
          license: VideoLicense.creativeCommons,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Duration:'), findsOneWidget);

      await tester.ensureVisible(find.text('Presets'));
      await tester.tap(find.text('Presets'));
      await tester.pumpAndSettle();
      expect(find.text('Reel Presets'), findsOneWidget);

      await tester.ensureVisible(find.text('45s'));
      await tester.tap(find.text('45s'));
      await tester.pumpAndSettle();

      expect(
        container.read(trimRenderControllerProvider).clipDuration,
        const Duration(seconds: 45),
      );

      await tester.ensureVisible(find.text('Render 720p Reel'));
      await tester.tap(find.text('Render 720p Reel'));
      await tester.pumpAndSettle();

      // Rendered reel preview is displayed BEFORE export happens.
      expect(find.text('Rendered 9:16 Reel Preview'), findsOneWidget);
      expect(exporter.savedPaths, isEmpty);

      await tester.ensureVisible(find.text('Save to Gallery'));
      await tester.tap(find.text('Save to Gallery'));
      await tester.pumpAndSettle();
      expect(exporter.savedPaths.length, 1);
    },
  );

  test('Full 5-reel batch costs exactly 1 quota ticket', () async {
    final cache = OfflineCacheRepository(
      keyValueStore: InMemoryKeyValueStore(),
      secureTokenStore: InMemorySecureTokenStore(),
    );
    await cache.savePreferences(
      'user-5batch',
      const UserPreferences(rightsConfirmed: true),
    );
    final authRepo = FakeAuthRepository(
      initialUser: const AuthUser(id: 'user-5batch', email: 'e@f.com'),
    );
    addTearDown(authRepo.dispose);

    final api = _TrackingApiClient(cache);
    final renderer = _BatchRecordingRenderer();
    final exporter = _RecordingExporter();

    final container = ProviderContainer(
      overrides: [
        offlineCacheRepositoryProvider.overrideWithValue(cache),
        authRepositoryProvider.overrideWithValue(authRepo),
        authUserProvider.overrideWithValue(
          const AsyncData(AuthUser(id: 'user-5batch', email: 'e@f.com')),
        ),
        apiClientProvider.overrideWithValue(api),
        entitlementProvider.overrideWithBuild((_, _) async => null),
        remoteConfigProvider.overrideWithBuild((_, _) async => null),
        algorithmicDetectorProvider.overrideWithValue(
          const _FixedFiveDetector(),
        ),
        videoRendererProvider.overrideWithValue(renderer),
        mediaExporterProvider.overrideWithValue(exporter),
        ingestDirectoryResolverProvider.overrideWithValue(
          () async => '/tmp/clipforge_5batch',
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(userPreferencesProvider.future);
    container.read(ingestControllerProvider.notifier).state = IngestState(
      downloadedFilePath: '/tmp/clipforge_5batch/vid.mp4',
      selectedVideo: const SourceVideoMetadata(
        videoId: 'vid5',
        title: 'Full Batch Video',
        channelName: 'Host',
        duration: Duration(minutes: 4),
        license: VideoLicense.creativeCommons,
      ),
    );

    final controller = container.read(highlightsControllerProvider.notifier);
    await controller.detectFromCurrentIngest();
    expect(container.read(highlightsControllerProvider).checkedCount, 5);

    await controller.generateAndExportSelectedReels();

    expect(renderer.requests.length, 5);
    expect(exporter.savedPaths.length, 5);
    expect(api.reserveCalls, 1);
    expect(api.reservedClipCounts, [1]);
    expect(api.commitCalls, 1);
    expect(api.releaseCalls, 0);
  });
}
