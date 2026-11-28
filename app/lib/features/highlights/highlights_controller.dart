import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/interfaces/highlight_detector.dart';
import '../../core/providers/app_providers.dart';
import '../ingest/ingest_controller.dart';
import 'mode_a/algorithmic_highlight_detector.dart';
import 'mode_b/slm_providers.dart';

final algorithmicDetectorProvider = Provider<HighlightDetector>(
  (ref) => const AlgorithmicHighlightDetector(),
);

class HighlightsState {
  const HighlightsState({
    this.requestedMode = HighlightMode.algorithmic,
    this.effectiveMode = HighlightMode.algorithmic,
    this.isDetecting = false,
    this.candidates = const [],
    this.selectedIndex = 0,
    this.fallbackNotice,
    this.errorMessage,
  });

  final HighlightMode requestedMode;
  final HighlightMode effectiveMode;
  final bool isDetecting;
  final List<HighlightCandidate> candidates;
  final int selectedIndex;
  final String? fallbackNotice;
  final String? errorMessage;

  HighlightCandidate? get selectedCandidate =>
      candidates.isNotEmpty &&
          selectedIndex >= 0 &&
          selectedIndex < candidates.length
      ? candidates[selectedIndex]
      : null;

  HighlightsState copyWith({
    HighlightMode? requestedMode,
    HighlightMode? effectiveMode,
    bool? isDetecting,
    List<HighlightCandidate>? candidates,
    int? selectedIndex,
    String? fallbackNotice,
    bool clearFallbackNotice = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return HighlightsState(
      requestedMode: requestedMode ?? this.requestedMode,
      effectiveMode: effectiveMode ?? this.effectiveMode,
      isDetecting: isDetecting ?? this.isDetecting,
      candidates: candidates ?? this.candidates,
      selectedIndex: selectedIndex ?? this.selectedIndex,
      fallbackNotice: clearFallbackNotice
          ? null
          : (fallbackNotice ?? this.fallbackNotice),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class HighlightsController extends Notifier<HighlightsState> {
  @override
  HighlightsState build() => const HighlightsState();

  Future<void> setMode(HighlightMode mode) async {
    if (state.requestedMode == mode) {
      return;
    }
    state = state.copyWith(requestedMode: mode, clearFallbackNotice: true);
    await detectFromCurrentIngest();
  }

  Future<void> detectFromCurrentIngest({
    List<double> audioRmsTimeline = const [],
    List<double> sceneChangeTimeline = const [],
  }) async {
    final ingest = ref.read(ingestControllerProvider);
    final video = ingest.selectedVideo;
    if (video == null) {
      state = state.copyWith(
        errorMessage: 'Import a YouTube video first before detecting highlights.',
      );
      return;
    }

    final cues = ingest.loadedCaptions?.cues ?? const [];
    final transcript = cues.map((c) => c.text).join(' ');
    final duration = video.duration > Duration.zero
        ? video.duration
        : (cues.isNotEmpty ? cues.last.end : const Duration(minutes: 1));

    final remoteModeA = ref.read(remoteConfigProvider).value?.data.modeA;
    final detectionConfig = remoteModeA == null
        ? const HighlightDetectionConfig()
        : HighlightDetectionConfig(
            minClipDuration: Duration(
              seconds: remoteModeA.minClipSeconds.clamp(5, 120),
            ),
            maxClipDuration: Duration(
              seconds: remoteModeA.maxClipSeconds.clamp(10, 180),
            ),
            windowStep: Duration(
              seconds: remoteModeA.windowStepSeconds.clamp(1, 30),
            ),
            maxClips: remoteModeA.maxClips.clamp(1, 15),
            hookPhrases: remoteModeA.hookPhrases,
            triggerWords: remoteModeA.triggerWords,
            hookWeight: remoteModeA.hookWeight,
            audioWeight: remoteModeA.audioWeight,
            sceneWeight: remoteModeA.sceneWeight,
          );

    final input = HighlightDetectionInput(
      videoId: video.videoId,
      transcriptText: transcript,
      videoDuration: duration,
      captions: cues,
      audioRmsTimeline: audioRmsTimeline,
      sceneChangeTimeline: sceneChangeTimeline,
      config: detectionConfig,
    );

    state = state.copyWith(
      isDetecting: true,
      clearError: true,
      clearFallbackNotice: true,
    );

    try {
      if (state.requestedMode == HighlightMode.slm) {
        final outcome = await ref
            .read(slmDetectorProvider)
            .detectWithOutcome(input);
        state = state.copyWith(
          isDetecting: false,
          effectiveMode: outcome.effectiveMode,
          candidates: outcome.candidates,
          selectedIndex: 0,
          fallbackNotice: outcome.fallbackReason,
        );
      } else {
        final candidates = await ref
            .read(algorithmicDetectorProvider)
            .detect(input);
        state = state.copyWith(
          isDetecting: false,
          effectiveMode: HighlightMode.algorithmic,
          candidates: candidates,
          selectedIndex: 0,
        );
      }
    } catch (e) {
      state = state.copyWith(
        isDetecting: false,
        errorMessage: 'Highlight detection failed: $e',
      );
    }
  }

  void selectCandidate(int index) {
    state = state.copyWith(selectedIndex: index);
  }
}

final highlightsControllerProvider =
    NotifierProvider<HighlightsController, HighlightsState>(
      HighlightsController.new,
    );
