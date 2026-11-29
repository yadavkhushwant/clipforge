import 'package:clipforge/core/interfaces/highlight_detector.dart';
import 'package:clipforge/core/interfaces/video_renderer.dart';
import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/core/models/user_preferences.dart';
import 'package:clipforge/core/providers/app_providers.dart';
import 'package:clipforge/features/highlights/highlights_controller.dart';
import 'package:clipforge/features/highlights/highlights_screen.dart';
import 'package:clipforge/features/highlights/mode_a/algorithmic_highlight_detector.dart';
import 'package:clipforge/features/highlights/mode_a/sliding_window_scorer.dart';
import 'package:clipforge/features/highlights/mode_a/timed_comment_analyzer.dart';
import 'package:clipforge/features/ingest/ingest_controller.dart';
import 'package:clipforge/features/render/ass_subtitle_builder.dart';
import 'package:clipforge/features/render/clip_video_player.dart';
import 'package:clipforge/features/render/trim_render_controller.dart';
import 'package:clipforge/features/render/trim_render_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FixedPrefs extends UserPreferencesNotifier {
  @override
  Future<UserPreferences> build() async => const UserPreferences(
    rightsConfirmed: true,
    creativeCommonsOnlyDefault: false,
  );
}

class _CapturingRenderer implements VideoRenderer {
  RenderClipRequest? lastRequest;

  @override
  Stream<RenderProgress> renderClip(RenderClipRequest request) async* {
    lastRequest = request;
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

class _SyncAlgorithmicDetector extends AlgorithmicHighlightDetector {
  const _SyncAlgorithmicDetector();

  @override
  Future<List<HighlightCandidate>> detect(
    HighlightDetectionInput input,
  ) async => detectSync(input);
}

void main() {
  test(
    'TimedCommentAnalyzer extracts timestamps weighted by likes & boosts Mode A window',
    () {
      const analyzer = TimedCommentAnalyzer();
      final timeline = analyzer.analyze(
        videoDuration: const Duration(minutes: 5),
        comments: const [
          VideoComment(
            text: '1:40 this moment blew my mind!',
            likeCount: 1200,
            isHearted: true,
          ),
          VideoComment(text: 'Great video overall'),
          VideoComment(text: '99:59 out of bounds timestamp'),
        ],
      );

      expect(timeline.mentionCount, 1);
      expect(
        timeline.scoreWindow(
          const Duration(seconds: 95),
          const Duration(seconds: 120),
        ),
        greaterThan(0.7),
      );
      expect(
        timeline.scoreWindow(
          const Duration(seconds: 5),
          const Duration(seconds: 25),
        ),
        0.0,
      );

      const scorer = SlidingWindowScorer();
      final results = scorer.scoreAndSelect(
        HighlightDetectionInput(
          videoId: 'vid-comments',
          transcriptText: '',
          videoDuration: const Duration(minutes: 4),
          captions: [
            for (var i = 0; i < 12; i++)
              CaptionCue(
                start: Duration(seconds: i * 20),
                end: Duration(seconds: (i + 1) * 20),
                text: 'Neutral discussion segment number $i.',
              ),
          ],
          timedComments: const [
            VideoComment(
              text: '1:42 best breakdown in the entire podcast',
              likeCount: 2500,
              isHearted: true,
            ),
          ],
        ),
      );

      expect(results, isNotEmpty);
      expect(results.first.start.inSeconds, inInclusiveRange(80, 120));
      expect(results.first.reason, contains('Timed comments peak'));
    },
  );

  test(
    'AssSubtitleBuilder deduplicates rolling overlapping captions & honors enable/style options',
    () {
      const builder = AssSubtitleBuilder();

      // Overlapping rolling captions (like YouTube auto-captions)
      const cues = [
        CaptionCue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 5),
          text: 'Hello everyone today we',
        ),
        CaptionCue(
          start: Duration(seconds: 3),
          end: Duration(seconds: 7),
          text: 'today we discuss shadow economy',
        ),
      ];

      final assBoxed = builder.build(
        clipStart: Duration.zero,
        clipEnd: const Duration(seconds: 10),
        captions: cues,
        channelName: 'Raj Shamani',
        captionsEnabled: true,
        captionStyle: CaptionStyle.boxedPill,
      );

      expect(assBoxed, contains('Credit: Raj Shamani'));
      expect(assBoxed, contains('Source: Raj Shamani'));
      expect(assBoxed, contains('BorderStyle'));
      expect(assBoxed, contains(',3,14,0,2,'));

      // Extract Dialogue: 1,... lines and verify strict non-overlap & deduplicated prefix
      final dialogueLines = assBoxed
          .split('\n')
          .where((l) => l.startsWith('Dialogue: 1,'))
          .toList();
      expect(dialogueLines, hasLength(2));
      // End of line 1 must be strictly <= start of line 2 (no overlapping text!)
      final parts1 = dialogueLines[0].split(',');
      final parts2 = dialogueLines[1].split(',');
      expect(parts1[2].compareTo(parts2[1]), lessThanOrEqualTo(0));
      // Second line should NOT repeat "today we"
      expect(dialogueLines[1], isNot(contains('today')));
      expect(dialogueLines[1], contains('shadow'));

      // When captionsEnabled=false, mandatory credit stays, captions omitted
      final assDisabled = builder.build(
        clipStart: Duration.zero,
        clipEnd: const Duration(seconds: 10),
        captions: cues,
        channelName: 'Raj Shamani',
        captionsEnabled: false,
      );
      expect(assDisabled, contains('Credit: Raj Shamani'));
      expect(assDisabled, contains('Source: Raj Shamani'));
      expect(assDisabled, isNot(contains('Dialogue: 1,')));
    },
  );

  testWidgets(
    'HighlightsScreen lets user select clip length (20s..60s) and custom hook words',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          algorithmicDetectorProvider.overrideWithValue(
            const _SyncAlgorithmicDetector(),
          ),
          authUserProvider.overrideWithValue(const AsyncData(null)),
          entitlementProvider.overrideWithBuild((_, _) async => null),
          userPreferencesProvider.overrideWith(() => _FixedPrefs()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: HighlightsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      container.read(ingestControllerProvider.notifier).state = IngestState(
        selectedVideo: const SourceVideoMetadata(
          videoId: 'vid-hook',
          title: 'Podcast Episode',
          channelName: 'Host',
          duration: Duration(minutes: 3),
          license: VideoLicense.creativeCommons,
        ),
        loadedCaptions: CaptionTrack(
          info: const CaptionTrackInfo(
            id: 'en',
            languageCode: 'en',
            languageName: 'English',
            isAutoGenerated: false,
          ),
          cues: [
            for (var i = 0; i < 18; i++)
              CaptionCue(
                start: Duration(seconds: i * 10),
                end: Duration(seconds: (i + 1) * 10),
                text: i >= 12 && i <= 14
                    ? 'The shadow economy tariff affects everything cleanly.'
                    : 'General intro filler sentence $i.',
              ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Optional Focus Topics card is shown, and AI Deep Scan toggle appears first.
      expect(find.text('Focus Topics'), findsOneWidget);
      expect(find.text('Optional'), findsOneWidget);
      expect(find.text('Find Best Clips'), findsOneWidget);
      expect(container.read(highlightsControllerProvider).candidates, isEmpty);

      // Update clip length via Reel Settings -> Change, enter custom hook "tariff", then tap Find Best Clips
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30s'));
      await tester.pump();
      await tester.ensureVisible(find.text('Save Defaults'));
      await tester.tap(find.text('Save Defaults'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'tariff');
      await tester.pump();
      await tester.ensureVisible(find.text('Scan Again'));
      await tester.tap(find.text('Scan Again'));
      await tester.pumpAndSettle();

      final st = container.read(highlightsControllerProvider);
      expect(st.selectedClipLengthSeconds, 30);
      expect(st.customHooksRaw, 'tariff');
      expect(st.candidates, isNotEmpty);
      expect(st.candidates.first.duration.inSeconds, inInclusiveRange(20, 35));
      expect(st.candidates.first.reason, contains('tariff'));

      // Switching to a new video immediately clears old recommendations.
      container
          .read(ingestControllerProvider.notifier)
          .state = const IngestState(
        selectedVideo: SourceVideoMetadata(
          videoId: 'vid-second',
          title: 'Second Video',
          channelName: 'Host2',
          duration: Duration(minutes: 2),
          license: VideoLicense.unknown,
        ),
      );
      await tester.pumpAndSettle();
      expect(container.read(highlightsControllerProvider).candidates, isEmpty);
      expect(
        container.read(highlightsControllerProvider).hasScannedCurrentVideo,
        isFalse,
      );
    },
  );

  testWidgets(
    'TrimRenderScreen lets user toggle captions and choose caption style',
    (tester) async {
      final renderer = _CapturingRenderer();
      final container = ProviderContainer(
        overrides: [
          videoRendererProvider.overrideWithValue(renderer),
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
            }) => const SizedBox(height: 60),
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

      await tester.ensureVisible(find.text('Captions'));
      await tester.tap(find.text('Captions'));
      await tester.pumpAndSettle();

      expect(find.text('On-Screen Captions'), findsOneWidget);
      expect(find.text('Caption Preview'), findsOneWidget);
      expect(find.text('Boxed Pill'), findsOneWidget);

      await tester.ensureVisible(find.text('Boxed Pill'));
      await tester.tap(find.text('Boxed Pill'));
      await tester.pumpAndSettle();
      expect(
        container.read(trimRenderControllerProvider).captionStyle,
        CaptionStyle.boxedPill,
      );

      await tester.ensureVisible(find.text('Cyan'));
      await tester.tap(find.text('Cyan'));
      await tester.pumpAndSettle();
      expect(
        container.read(trimRenderControllerProvider).captionColor,
        CaptionColorPreset.cyan,
      );

      await tester.ensureVisible(find.text('Violet Pill'));
      await tester.tap(find.text('Violet Pill'));
      await tester.pumpAndSettle();
      expect(
        container.read(trimRenderControllerProvider).captionBackground,
        CaptionBackgroundPreset.violetPill,
      );

      await tester.ensureVisible(find.byType(SwitchListTile));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(
        container.read(trimRenderControllerProvider).captionsEnabled,
        isFalse,
      );
      expect(
        find.text(
          'Captions are hidden for this export (source credit still stays on screen).',
        ),
        findsOneWidget,
      );
    },
  );
}
