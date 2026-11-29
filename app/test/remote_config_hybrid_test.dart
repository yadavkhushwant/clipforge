import 'package:clipforge/core/interfaces/highlight_detector.dart';
import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/core/models/remote_config_dto.dart';
import 'package:clipforge/core/models/user_preferences.dart';
import 'package:clipforge/core/network/api_client.dart';
import 'package:clipforge/core/providers/app_providers.dart';
import 'package:clipforge/features/highlights/mode_a/hook_word_scorer.dart';
import 'package:clipforge/features/highlights/mode_a/sliding_window_scorer.dart';
import 'package:clipforge/features/ingest/ingest_controller.dart';
import 'package:clipforge/features/ingest/ingest_screen.dart';
import 'package:clipforge/features/ingest/local_media_picker.dart';
import 'package:clipforge/features/render/ffmpeg_command_builder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeLocalMediaPicker implements LocalMediaPicker {
  _FakeLocalMediaPicker({
    this.videoFile,
    this.subtitleFile,
    this.subtitleText = '',
  });

  PickedLocalFile? videoFile;
  PickedLocalFile? subtitleFile;
  String subtitleText;

  @override
  Future<PickedLocalFile?> pickVideoFile() async => videoFile;

  @override
  Future<PickedLocalFile?> pickSubtitleFile() async => subtitleFile;

  @override
  Future<int?> fileLengthIfExists(String path) async => 1024;

  @override
  Future<String> readTextFile(String path) async => subtitleText;
}

class _FakeYouTubeNoop implements YouTubeSource {
  @override
  Future<List<SourceVideoMetadata>> searchVideos(
    String query, {
    bool creativeCommonsOnly = false,
  }) async => const [];

  @override
  Future<SourceVideoMetadata> fetchMetadata(String urlOrId) =>
      throw UnimplementedError();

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
  }) => const Stream.empty();
}

void main() {
  test(
    'RemoteConfigDto parses both legacy minimal JSON and full hybrid payload',
    () {
      final legacy = RemoteConfigDto.fromJson({
        'tiers': {
          'free': {
            'tier': 'free',
            'daily_render_limit': 3,
            'max_resolution': 720,
            'slm_unlocked': false,
          },
        },
        'slm_model': {
          'version': 'v1',
          'url': 'https://example.com/m.gguf',
          'sha256': 'abc',
          'size_bytes': 100,
          'min_ram_mb': 4096,
        },
        'quota_reservation_ttl_seconds': 900,
      });

      expect(legacy.ingest.youtubeEnabled, isTrue);
      expect(legacy.modeA.maxClips, 5);
      expect(legacy.render.disabledHardwareEncoders, isEmpty);
      expect(legacy.render.bitrate720p, '3500k');
      expect(legacy.slmModel.maxCharsPerChunk, 2400);

      final full = RemoteConfigDto.fromJson({
        'tiers': {
          'free': {
            'tier': 'free',
            'daily_render_limit': 3,
            'max_resolution': 720,
            'slm_unlocked': false,
          },
        },
        'slm_model': {
          'id': 'qwen-05b',
          'name': 'Qwen 0.5B',
          'version': 'v2',
          'url': 'https://example.com/m2.gguf',
          'sha256': 'def',
          'size_bytes': 200,
          'min_ram_mb': 6144,
          'system_prompt': 'Custom prompt',
          'max_chars_per_chunk': 1800,
        },
        'slm_models': [
          {
            'id': 'qwen-05b',
            'name': 'Qwen 0.5B',
            'version': 'v2',
            'url': 'https://example.com/m2.gguf',
            'sha256': 'def',
            'size_bytes': 200,
            'min_ram_mb': 2048,
          },
          {
            'id': 'llama-1b',
            'name': 'Llama 3.2 1B',
            'version': 'v1',
            'url': 'https://example.com/llama.gguf',
            'sha256': 'ghi',
            'size_bytes': 800,
            'min_ram_mb': 3072,
          },
        ],
        'quota_reservation_ttl_seconds': 600,
        'ingest': {
          'youtube_enabled': false,
          'remote_notice': 'Use local MP4 import today',
          'preferred_clients': ['ios'],
        },
        'mode_a': {
          'min_clip_seconds': 15,
          'max_clip_seconds': 35,
          'max_clips': 3,
          'window_step_seconds': 4,
          'hook_phrases': {'सबसे बड़ी गलती': 0.45},
          'trigger_words': {'सच': 0.25},
          'hook_weight': 0.6,
          'audio_weight': 0.25,
          'scene_weight': 0.15,
        },
        'render': {
          'disabled_hardware_encoders': ['h264_mediacodec'],
          'prefer_gblur': true,
          'bitrate_720p': '2800k',
          'bitrate_1080p': '5500k',
        },
      });

      expect(full.ingest.youtubeEnabled, isFalse);
      expect(full.ingest.remoteNotice, 'Use local MP4 import today');
      expect(full.modeA.hookPhrases['सबसे बड़ी गलती'], 0.45);
      expect(full.modeA.maxClips, 3);
      expect(full.render.disabledHardwareEncoders, ['h264_mediacodec']);
      expect(full.render.preferGblur, isTrue);
      expect(full.render.bitrate1080p, '5500k');
      expect(full.slmModel.systemPrompt, 'Custom prompt');
      expect(full.availableSlmModels, hasLength(2));
      expect(full.resolveSlmModel('llama-1b').displayName, 'Llama 3.2 1B');
    },
  );

  test(
    'HookWordScorer & SlidingWindowScorer apply remote Devanagari and English hooks',
    () {
      const scorer = HookWordScorer();
      const hindiCue = CaptionCue(
        start: Duration(seconds: 5),
        end: Duration(seconds: 9),
        text: 'यह सबसे बड़ी गलती है और सच बहुत खतरनाक है!',
      );
      final scored = scorer.scoreCue(
        hindiCue,
        hookPhrases: const {'सबसे बड़ी गलती': 0.45},
        triggerWords: const {'सच': 0.25},
      );
      expect(scored.hooks, containsAll(['सबसे बड़ी गलती', 'सच']));
      expect(scored.score, greaterThan(0.6));

      const windowScorer = SlidingWindowScorer();
      final results = windowScorer.scoreAndSelect(
        const HighlightDetectionInput(
          videoId: 'local_1',
          transcriptText: 'यह सबसे बड़ी गलती है और सच बहुत खतरनाक है!',
          videoDuration: Duration(seconds: 40),
          captions: [hindiCue],
          config: HighlightDetectionConfig(
            minClipDuration: Duration(seconds: 15),
            maxClipDuration: Duration(seconds: 25),
            maxClips: 2,
            hookPhrases: {'सबसे बड़ी गलती': 0.45},
            triggerWords: {'सच': 0.25},
          ),
        ),
      );
      expect(results, isNotEmpty);
      expect(results.first.reason, contains('सबसे बड़ी गलती'));
    },
  );

  test(
    'FfmpegCommandBuilder honors remote disabledHardwareEncoders and custom bitrates',
    () {
      const builder = FfmpegCommandBuilder();
      final codec = builder.selectHardwareEncoder(
        isIos: false,
        isAndroid: true,
        disabledEncoders: const ['h264_mediacodec'],
      );
      expect(codec, 'mpeg4');

      final args = builder.buildArguments(
        sourceVideoPath: '/tmp/in.mp4',
        outputPath: '/tmp/out.mp4',
        assSubtitlePath: '/tmp/cap.ass',
        start: const Duration(seconds: 1),
        duration: const Duration(seconds: 10),
        targetHeight: 1080,
        videoCodec: 'h264_mediacodec',
        bitrate1080p: '5200k',
      );
      expect(args, containsAllInOrder(['-b:v', '5200k']));
    },
  );

  testWidgets(
    'IngestScreen supports local MP4 + SRT import with mandatory credit and remote kill switch',
    (tester) async {
      final fakePicker = _FakeLocalMediaPicker(
        videoFile: const PickedLocalFile(
          path: '/tmp/sample_podcast.mp4',
          name: 'sample_podcast.mp4',
        ),
        subtitleFile: const PickedLocalFile(
          path: '/tmp/sample_podcast.srt',
          name: 'sample_podcast.srt',
        ),
        subtitleText:
            '1\n00:00:01,000 --> 00:00:05,000\nHere is why nobody tells you this!\n',
      );

      final remoteConfig = RemoteConfigDto(
        tiers: const {
          'free': TierLimitsDto(
            tier: 'free',
            dailyRenderLimit: 3,
            maxResolution: 720,
            slmUnlocked: false,
          ),
        },
        slmModel: const SlmModelConfigDto(
          version: 'v1',
          url: 'https://example.com/m.gguf',
          sha256: 'abc',
          sizeBytes: 100,
          minRamMb: 4096,
        ),
        quotaReservationTtlSeconds: 900,
        ingest: const IngestConfigDto(
          youtubeEnabled: false,
          remoteNotice: 'YouTube temporarily paused; use local video import.',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            youtubeSourceProvider.overrideWithValue(_FakeYouTubeNoop()),
            localMediaPickerProvider.overrideWithValue(fakePicker),
            ingestDirectoryResolverProvider.overrideWithValue(
              () async => '/tmp/clipforge_media',
            ),
            authUserProvider.overrideWithValue(const AsyncData(null)),
            entitlementProvider.overrideWithBuild((_, _) async => null),
            userPreferencesProvider.overrideWith(
              () => _FixedUserPrefsNotifier(),
            ),
            remoteConfigProvider.overrideWith(
              () => _FixedRemoteConfigNotifier(remoteConfig),
            ),
          ],
          child: const MaterialApp(home: IngestScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Remote notice banner is shown when YouTube is disabled remotely.
      expect(
        find.text('YouTube temporarily paused; use local video import.'),
        findsOneWidget,
      );

      // Open local import dialog and verify mandatory creator credit validation.
      await tester.tap(find.text('Pick Local Video (.mp4)'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose Video (.mp4)'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Enter a source / channel credit before importing a local video.',
        ),
        findsOneWidget,
      );

      // Enter mandatory creator credit and pick local video + attach SRT captions.
      await tester.enterText(
        find.widgetWithText(TextField, 'Source / Creator Credit (required)'),
        '@NewsBook',
      );
      await tester.tap(find.text('Choose Video (.mp4)'));
      await tester.pumpAndSettle();

      expect(find.text('Credit: @NewsBook'), findsOneWidget);
      expect(find.text('Manual Trim & Render'), findsOneWidget);

      await tester.ensureVisible(
        find.text('Attach Local Captions (.srt / .vtt)'),
      );
      await tester.tap(find.text('Attach Local Captions (.srt / .vtt)'));
      await tester.pumpAndSettle();

      expect(find.text('1 caption cues'), findsOneWidget);
    },
  );
}

class _FixedUserPrefsNotifier extends UserPreferencesNotifier {
  @override
  Future<UserPreferences> build() async => const UserPreferences(
    rightsConfirmed: true,
    creativeCommonsOnlyDefault: false,
  );
}

class _FixedRemoteConfigNotifier extends RemoteConfigNotifier {
  _FixedRemoteConfigNotifier(this._config);

  final RemoteConfigDto _config;

  @override
  Future<CachedResult<RemoteConfigDto>?> build() async =>
      CachedResult<RemoteConfigDto>(
        data: _config,
        fromCache: false,
        isStale: false,
      );
}
