import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/interfaces/highlight_detector.dart';
import '../../core/interfaces/video_renderer.dart';
import '../../core/logging/app_logger.dart';
import '../../core/providers/app_providers.dart';
import '../ingest/ingest_controller.dart';
import '../render/reel_render_runner.dart';
import '../settings/studio_defaults_sheet.dart';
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
    this.selectedIndices = const {},
    this.customHooksRaw = '',
    this.selectedClipLengthSeconds,
    this.fallbackNotice,
    this.errorMessage,
    this.isBatchRendering = false,
    this.batchCurrentClip = 0,
    this.batchTotalClips = 0,
    this.batchCurrentProgress = 0.0,
    this.batchStageLabel = '',
    this.batchExportedPaths = const [],
    this.batchFailedCount = 0,
    this.batchQuotaExceeded = false,
    this.batchSummaryMessage,
  });

  final HighlightMode requestedMode;
  final HighlightMode effectiveMode;
  final bool isDetecting;
  final List<HighlightCandidate> candidates;
  final int selectedIndex;
  final Set<int> selectedIndices;
  final String customHooksRaw;
  final int? selectedClipLengthSeconds;
  final String? fallbackNotice;
  final String? errorMessage;
  final bool isBatchRendering;
  final int batchCurrentClip;
  final int batchTotalClips;
  final double batchCurrentProgress;
  final String batchStageLabel;
  final List<String> batchExportedPaths;
  final int batchFailedCount;
  final bool batchQuotaExceeded;
  final String? batchSummaryMessage;

  HighlightCandidate? get selectedCandidate =>
      candidates.isNotEmpty &&
          selectedIndex >= 0 &&
          selectedIndex < candidates.length
      ? candidates[selectedIndex]
      : null;

  bool isCandidateChecked(int index) => selectedIndices.contains(index);

  int get checkedCount =>
      selectedIndices.where((i) => i >= 0 && i < candidates.length).length;

  bool get allChecked =>
      candidates.isNotEmpty && checkedCount == candidates.length;

  List<HighlightCandidate> get checkedCandidates => [
    for (var i = 0; i < candidates.length; i++)
      if (selectedIndices.contains(i)) candidates[i],
  ];

  HighlightsState copyWith({
    HighlightMode? requestedMode,
    HighlightMode? effectiveMode,
    bool? isDetecting,
    List<HighlightCandidate>? candidates,
    int? selectedIndex,
    Set<int>? selectedIndices,
    String? customHooksRaw,
    int? selectedClipLengthSeconds,
    bool clearSelectedClipLength = false,
    String? fallbackNotice,
    bool clearFallbackNotice = false,
    String? errorMessage,
    bool clearError = false,
    bool? isBatchRendering,
    int? batchCurrentClip,
    int? batchTotalClips,
    double? batchCurrentProgress,
    String? batchStageLabel,
    List<String>? batchExportedPaths,
    int? batchFailedCount,
    bool? batchQuotaExceeded,
    String? batchSummaryMessage,
    bool clearBatchSummary = false,
  }) {
    return HighlightsState(
      requestedMode: requestedMode ?? this.requestedMode,
      effectiveMode: effectiveMode ?? this.effectiveMode,
      isDetecting: isDetecting ?? this.isDetecting,
      candidates: candidates ?? this.candidates,
      selectedIndex: selectedIndex ?? this.selectedIndex,
      selectedIndices: selectedIndices ?? this.selectedIndices,
      customHooksRaw: customHooksRaw ?? this.customHooksRaw,
      selectedClipLengthSeconds: clearSelectedClipLength
          ? null
          : (selectedClipLengthSeconds ?? this.selectedClipLengthSeconds),
      fallbackNotice: clearFallbackNotice
          ? null
          : (fallbackNotice ?? this.fallbackNotice),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isBatchRendering: isBatchRendering ?? this.isBatchRendering,
      batchCurrentClip: batchCurrentClip ?? this.batchCurrentClip,
      batchTotalClips: batchTotalClips ?? this.batchTotalClips,
      batchCurrentProgress: batchCurrentProgress ?? this.batchCurrentProgress,
      batchStageLabel: batchStageLabel ?? this.batchStageLabel,
      batchExportedPaths: batchExportedPaths ?? this.batchExportedPaths,
      batchFailedCount: batchFailedCount ?? this.batchFailedCount,
      batchQuotaExceeded: batchQuotaExceeded ?? this.batchQuotaExceeded,
      batchSummaryMessage: clearBatchSummary
          ? null
          : (batchSummaryMessage ?? this.batchSummaryMessage),
    );
  }
}

class HighlightsController extends Notifier<HighlightsState> {
  bool _batchCancelRequested = false;
  int _detectionEpoch = 0;

  @override
  HighlightsState build() {
    final prefs = ref.read(userPreferencesProvider).value;
    final defaultMode = prefs != null
        ? parseHighlightMode(prefs.defaultHighlightMode)
        : HighlightMode.algorithmic;
    return HighlightsState(
      requestedMode: defaultMode,
      effectiveMode: defaultMode,
      selectedClipLengthSeconds: prefs?.defaultClipLengthSeconds,
    );
  }

  /// Applies saved studio clip-length default and prefers AI Deep Scan when
  /// the user has access and a downloaded model, otherwise Quick Scan.
  Future<void> initForCurrentVideo() async {
    final prefs = ref.read(userPreferencesProvider).value;
    final defaultLen = prefs?.defaultClipLengthSeconds;
    final slmReady = await ref
        .read(slmDetectorProvider)
        .isReadyForSlmDetection();
    if (!ref.mounted) {
      return;
    }
    final preferredMode = slmReady
        ? HighlightMode.slm
        : HighlightMode.algorithmic;
    state = state.copyWith(
      requestedMode: preferredMode,
      effectiveMode: preferredMode,
      selectedClipLengthSeconds: defaultLen,
      clearSelectedClipLength: defaultLen == null,
      clearFallbackNotice: true,
    );
    await detectFromCurrentIngest();
  }

  /// Cancels an active AI Deep Scan and immediately runs Quick Scan instead.
  Future<void> cancelAiAndRunQuickScan() async {
    await ref.read(slmDetectorProvider).cancelActiveDetection();
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(
      requestedMode: HighlightMode.algorithmic,
      effectiveMode: HighlightMode.algorithmic,
      isDetecting: false,
      clearFallbackNotice: true,
      clearError: true,
    );
    await detectFromCurrentIngest();
  }

  /// Applies saved home defaults (clip length) when present.
  Future<void> syncWithStudioDefaults({bool rerun = false}) async {
    final prefs = ref.read(userPreferencesProvider).value;
    if (prefs == null) {
      return;
    }
    final defaultLen = prefs.defaultClipLengthSeconds;
    state = state.copyWith(
      selectedClipLengthSeconds: defaultLen,
      clearSelectedClipLength: defaultLen == null,
      clearFallbackNotice: true,
    );
    if (rerun && ref.read(ingestControllerProvider).selectedVideo != null) {
      await detectFromCurrentIngest();
    }
  }

  Future<void> setMode(HighlightMode mode) async {
    if (state.isDetecting &&
        state.requestedMode == HighlightMode.slm &&
        mode == HighlightMode.algorithmic) {
      await cancelAiAndRunQuickScan();
      return;
    }
    if (state.requestedMode == mode) {
      return;
    }
    state = state.copyWith(requestedMode: mode, clearFallbackNotice: true);
    await detectFromCurrentIngest();
  }

  Future<void> applyCustomOptions({
    String? customHooksRaw,
    int? clipLengthSeconds,
    bool updateClipLength = false,
  }) async {
    state = state.copyWith(
      customHooksRaw: customHooksRaw ?? state.customHooksRaw,
      selectedClipLengthSeconds: updateClipLength ? clipLengthSeconds : null,
      clearSelectedClipLength: updateClipLength && clipLengthSeconds == null,
      clearFallbackNotice: true,
    );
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
        errorMessage:
            'Import a YouTube video first before detecting highlights.',
      );
      return;
    }

    final cues = ingest.loadedCaptions?.cues ?? const [];
    final transcript = cues.map((c) => c.text).join(' ');
    final duration = video.duration > Duration.zero
        ? video.duration
        : (cues.isNotEmpty ? cues.last.end : const Duration(minutes: 1));

    final remoteModeA = ref.read(remoteConfigProvider).value?.data.modeA;
    final mergedPhrases = <String, double>{...?remoteModeA?.hookPhrases};
    final mergedWords = <String, double>{...?remoteModeA?.triggerWords};
    for (final rawToken in state.customHooksRaw.split(RegExp(r'[,\n]+'))) {
      final token = rawToken.trim().toLowerCase();
      if (token.isEmpty) {
        continue;
      }
      if (token.contains(' ')) {
        mergedPhrases[token] = 0.55;
      } else {
        mergedWords[token] = 0.40;
      }
    }

    final chosenLen = state.selectedClipLengthSeconds;
    final minSeconds = chosenLen != null
        ? math.max(5, chosenLen - 5)
        : (remoteModeA?.minClipSeconds ?? 20).clamp(5, 120);
    final maxSeconds = chosenLen != null
        ? chosenLen.clamp(10, 120)
        : (remoteModeA?.maxClipSeconds ?? 45).clamp(10, 180);

    final detectionConfig = HighlightDetectionConfig(
      minClipDuration: Duration(seconds: minSeconds),
      maxClipDuration: Duration(seconds: maxSeconds),
      windowStep: Duration(
        seconds: (remoteModeA?.windowStepSeconds ?? 5).clamp(1, 30),
      ),
      maxClips: (remoteModeA?.maxClips ?? 5).clamp(1, 15),
      hookPhrases: mergedPhrases,
      triggerWords: mergedWords,
      hookWeight: remoteModeA?.hookWeight ?? 0.50,
      audioWeight: remoteModeA?.audioWeight ?? 0.30,
      sceneWeight: remoteModeA?.sceneWeight ?? 0.20,
    );

    final input = HighlightDetectionInput(
      videoId: video.videoId,
      transcriptText: transcript,
      videoDuration: duration,
      captions: cues,
      timedComments: ingest.topComments,
      audioRmsTimeline: audioRmsTimeline,
      sceneChangeTimeline: sceneChangeTimeline,
      config: detectionConfig,
    );

    final detectionEpoch = ++_detectionEpoch;
    state = state.copyWith(
      isDetecting: true,
      clearError: true,
      clearFallbackNotice: true,
      clearBatchSummary: true,
      batchExportedPaths: const [],
      batchFailedCount: 0,
      batchQuotaExceeded: false,
    );

    try {
      AppLogger.info(
        'Highlights',
        'Detecting highlights requestedMode=${state.requestedMode.name} video=${video.videoId} dur=${duration.inSeconds}s cues=${cues.length}',
      );
      if (state.requestedMode == HighlightMode.slm) {
        final outcome = await ref
            .read(slmDetectorProvider)
            .detectWithOutcome(input);
        if (!ref.mounted || detectionEpoch != _detectionEpoch) {
          AppLogger.info(
            'Highlights',
            'Discarding superseded Mode B result epoch=$detectionEpoch (current=$_detectionEpoch).',
          );
          return;
        }
        AppLogger.info(
          'Highlights',
          'Finished mode=${outcome.effectiveMode.name} candidates=${outcome.candidates.length} notice=${outcome.fallbackReason}',
        );
        state = state.copyWith(
          isDetecting: false,
          effectiveMode: outcome.effectiveMode,
          candidates: outcome.candidates,
          selectedIndex: 0,
          selectedIndices: {
            for (var i = 0; i < outcome.candidates.length; i++) i,
          },
          fallbackNotice: outcome.fallbackReason,
        );
      } else {
        final candidates = await ref
            .read(algorithmicDetectorProvider)
            .detect(input);
        if (!ref.mounted || detectionEpoch != _detectionEpoch) {
          return;
        }
        AppLogger.info(
          'Highlights',
          'Finished Mode A candidates=${candidates.length}',
        );
        state = state.copyWith(
          isDetecting: false,
          effectiveMode: HighlightMode.algorithmic,
          candidates: candidates,
          selectedIndex: 0,
          selectedIndices: {for (var i = 0; i < candidates.length; i++) i},
        );
      }
    } catch (e, st) {
      if (!ref.mounted || detectionEpoch != _detectionEpoch) {
        return;
      }
      AppLogger.error('Highlights', 'Highlight detection threw error', e, st);
      state = state.copyWith(
        isDetecting: false,
        errorMessage: 'Highlight detection failed: $e',
      );
    }
  }

  void selectCandidate(int index) {
    state = state.copyWith(selectedIndex: index);
  }

  void toggleCandidateChecked(int index) {
    if (index < 0 ||
        index >= state.candidates.length ||
        state.isBatchRendering) {
      return;
    }
    final next = Set<int>.from(state.selectedIndices);
    if (!next.remove(index)) {
      next.add(index);
    }
    state = state.copyWith(selectedIndices: next, clearBatchSummary: true);
  }

  void selectAllCandidates() {
    if (state.isBatchRendering) {
      return;
    }
    state = state.copyWith(
      selectedIndices: {for (var i = 0; i < state.candidates.length; i++) i},
      clearBatchSummary: true,
    );
  }

  void deselectAllCandidates() {
    if (state.isBatchRendering) {
      return;
    }
    state = state.copyWith(selectedIndices: const {}, clearBatchSummary: true);
  }

  void toggleAllCandidates() {
    if (state.allChecked) {
      deselectAllCandidates();
    } else {
      selectAllCandidates();
    }
  }

  Future<void> generateAndExportSelectedReels() async {
    if (state.isBatchRendering || state.isDetecting) {
      return;
    }

    final indices =
        state.selectedIndices
            .where((i) => i >= 0 && i < state.candidates.length)
            .toList()
          ..sort();
    if (indices.isEmpty) {
      state = state.copyWith(
        batchSummaryMessage:
            'Select at least one suggested reel to generate and export.',
      );
      return;
    }

    final prefs = await ref.read(userPreferencesProvider.future);
    if (!prefs.rightsConfirmed) {
      state = state.copyWith(
        errorMessage: 'Confirm content rights in onboarding before rendering.',
      );
      return;
    }

    final ingest = ref.read(ingestControllerProvider);
    final video = ingest.selectedVideo;
    final sourcePath = ingest.downloadedFilePath;
    if (video == null || sourcePath == null || sourcePath.isEmpty) {
      state = state.copyWith(
        errorMessage: 'Download the source video on device before generating.',
      );
      return;
    }

    final captionsEnabled = prefs.defaultCaptionsEnabled;
    final captionStyle = parseCaptionStyle(prefs.defaultCaptionStyle);
    final captionColor = parseCaptionColor(prefs.defaultCaptionColor);
    final captionBg = parseCaptionBackground(prefs.defaultCaptionBg);
    final dir = await ref.read(ingestDirectoryResolverProvider)();
    final renderer = ref.read(videoRendererProvider);
    final exporter = ref.read(mediaExporterProvider);
    final maxDur = video.duration > Duration.zero
        ? video.duration
        : (ingest.loadedCaptions?.cues.isNotEmpty == true
              ? ingest.loadedCaptions!.cues.last.end
              : const Duration(minutes: 5));

    _batchCancelRequested = false;
    final exported = <String>[];
    var failedCount = 0;
    var cancelled = false;

    state = state.copyWith(
      isBatchRendering: true,
      batchCurrentClip: 0,
      batchTotalClips: indices.length,
      batchCurrentProgress: 0.0,
      batchStageLabel:
          'Verifying quota (1 ticket for ${indices.length}-reel batch)...',
      batchExportedPaths: const [],
      batchFailedCount: 0,
      batchQuotaExceeded: false,
      clearError: true,
      clearBatchSummary: true,
    );

    final firstWindow = _clampClipRange(
      state.candidates[indices.first].start,
      state.candidates[indices.first].end,
      maxDur,
    );
    final lastWindow = _clampClipRange(
      state.candidates[indices.last].start,
      state.candidates[indices.last].end,
      maxDur,
    );
    // Reserve 1 single quota unit for the entire batch (up to 5 reels).
    final reserve = await reserveSingleClipQuota(
      ref,
      videoId: video.videoId,
      start: firstWindow.start,
      end: lastWindow.end,
    );
    if (!reserve.ok) {
      state = state.copyWith(
        isBatchRendering: false,
        batchQuotaExceeded: reserve.quotaExceeded,
        errorMessage: reserve.errorMessage,
      );
      return;
    }

    final reservationId = reserve.reservationId!;

    for (var step = 0; step < indices.length; step++) {
      if (_batchCancelRequested) {
        cancelled = true;
        break;
      }

      final candidateIndex = indices[step];
      final candidate = state.candidates[candidateIndex];
      final window = _clampClipRange(candidate.start, candidate.end, maxDur);

      state = state.copyWith(
        batchCurrentClip: step + 1,
        batchCurrentProgress: 0.0,
        batchStageLabel: 'Preparing Reel #${candidateIndex + 1}...',
      );

      final outputPath =
          '$dir/reel_${video.videoId}_${window.start.inSeconds}_${window.end.inSeconds}_c${candidateIndex + 1}.mp4';
      final request = buildRenderClipRequest(
        ref,
        sourcePath: sourcePath,
        outputPath: outputPath,
        start: window.start,
        end: window.end,
        channelName: video.channelName,
        captions: ingest.loadedCaptions?.cues ?? const [],
        captionsEnabled: captionsEnabled,
        captionStyle: captionStyle,
        captionColor: captionColor,
        captionBackground: captionBg,
      );

      String? renderedPath;
      var clipCancelled = false;
      try {
        await for (final event in renderer.renderClip(request)) {
          if (!event.isComplete) {
            state = state.copyWith(
              batchCurrentProgress: event.fraction,
              batchStageLabel:
                  'Reel #${candidateIndex + 1}: ${renderStageLabel(event.stage)}',
            );
          } else {
            renderedPath = event.outputPath;
          }
        }
        final finalPath = renderedPath ?? outputPath;
        await exporter.saveToGallery(finalPath);
        exported.add(finalPath);
        state = state.copyWith(
          batchCurrentProgress: 1.0,
          batchExportedPaths: List<String>.unmodifiable(exported),
        );
      } on RenderFailure catch (e, st) {
        if (e.isCancelled || _batchCancelRequested) {
          clipCancelled = true;
          cancelled = true;
        } else {
          AppLogger.error(
            'BatchRender',
            'Clip #${candidateIndex + 1} render failed: ${e.userMessage}',
            e.technicalDetail,
            st,
          );
          failedCount++;
          state = state.copyWith(batchFailedCount: failedCount);
        }
      } catch (e, st) {
        if (_batchCancelRequested) {
          clipCancelled = true;
          cancelled = true;
        } else {
          AppLogger.error(
            'BatchRender',
            'Unexpected error exporting clip #${candidateIndex + 1}',
            e,
            st,
          );
          failedCount++;
          state = state.copyWith(batchFailedCount: failedCount);
        }
      }

      if (clipCancelled || _batchCancelRequested) {
        cancelled = true;
        break;
      }
    }

    if (exported.isNotEmpty) {
      await commitSingleClipQuota(ref, reservationId, video.videoId);
    } else {
      await releaseSingleClipQuotaSafely(ref, reservationId);
      await pruneSourceCacheSafely(ref, video.videoId);
    }

    final summary = cancelled
        ? 'Batch cancelled (${exported.length}/${indices.length} reel(s) saved to gallery).'
        : failedCount > 0
        ? 'Exported ${exported.length} of ${indices.length} reels to gallery ($failedCount failed).'
        : 'Generated & exported ${exported.length} reel(s) to your device gallery!';

    state = state.copyWith(
      isBatchRendering: false,
      batchCurrentProgress: 1.0,
      batchStageLabel: summary,
      batchSummaryMessage: summary,
    );
  }

  Future<void> cancelBatchRender() async {
    if (!state.isBatchRendering) {
      return;
    }
    _batchCancelRequested = true;
    await ref.read(videoRendererProvider).cancelActiveRender();
  }

  static ({Duration start, Duration end}) _clampClipRange(
    Duration rawStart,
    Duration rawEnd,
    Duration maxDuration,
  ) {
    const minClip = Duration(seconds: 3);
    const maxClip = Duration(seconds: 60);
    var start = rawStart < Duration.zero ? Duration.zero : rawStart;
    var end = rawEnd > maxDuration ? maxDuration : rawEnd;
    if (end - start < minClip) {
      if (start + minClip <= maxDuration) {
        end = start + minClip;
      } else {
        start = maxDuration > minClip ? maxDuration - minClip : Duration.zero;
        end = maxDuration;
      }
    }
    if (end - start > maxClip) {
      end = start + maxClip;
    }
    return (start: start, end: end);
  }
}

final highlightsControllerProvider =
    NotifierProvider<HighlightsController, HighlightsState>(
      HighlightsController.new,
    );
