import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/interfaces/highlight_detector.dart';
import '../../core/interfaces/video_renderer.dart';
import '../../core/interfaces/youtube_source.dart';
import '../../core/logging/app_logger.dart';
import '../../core/providers/app_providers.dart';
import '../ingest/ingest_controller.dart';
import '../render/reel_render_runner.dart';
import '../settings/studio_defaults_sheet.dart';
import 'mode_a/algorithmic_highlight_detector.dart';
import 'mode_b/slm_model_manager.dart';
import 'mode_b/slm_providers.dart';

final algorithmicDetectorProvider = Provider<HighlightDetector>(
  (ref) => const AlgorithmicHighlightDetector(),
);

class HighlightsState {
  const HighlightsState({
    this.activeVideoId,
    this.hasScannedCurrentVideo = false,
    this.requestedMode = HighlightMode.algorithmic,
    this.effectiveMode = HighlightMode.algorithmic,
    this.isDetecting = false,
    this.scanStepIndex = 0,
    this.scanProgress = 0.0,
    this.scanStageLabel = '',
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

  final String? activeVideoId;
  final bool hasScannedCurrentVideo;
  final HighlightMode requestedMode;
  final HighlightMode effectiveMode;
  final bool isDetecting;
  final int scanStepIndex;
  final double scanProgress;
  final String scanStageLabel;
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

  int get batchStepIndex {
    if (batchStageLabel.startsWith('Step 4/4') ||
        batchCurrentProgress >= 0.96) {
      return 3;
    }
    if (batchStageLabel.startsWith('Step 3/4') ||
        batchCurrentProgress >= 0.40) {
      return 2;
    }
    if (batchStageLabel.startsWith('Step 2/4') ||
        batchCurrentProgress >= 0.36) {
      return 1;
    }
    return 0;
  }

  HighlightsState copyWith({
    String? activeVideoId,
    bool clearActiveVideoId = false,
    bool? hasScannedCurrentVideo,
    HighlightMode? requestedMode,
    HighlightMode? effectiveMode,
    bool? isDetecting,
    int? scanStepIndex,
    double? scanProgress,
    String? scanStageLabel,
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
      activeVideoId: clearActiveVideoId
          ? null
          : (activeVideoId ?? this.activeVideoId),
      hasScannedCurrentVideo:
          hasScannedCurrentVideo ?? this.hasScannedCurrentVideo,
      requestedMode: requestedMode ?? this.requestedMode,
      effectiveMode: effectiveMode ?? this.effectiveMode,
      isDetecting: isDetecting ?? this.isDetecting,
      scanStepIndex: scanStepIndex ?? this.scanStepIndex,
      scanProgress: scanProgress ?? this.scanProgress,
      scanStageLabel: scanStageLabel ?? this.scanStageLabel,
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
  bool _userManuallyPickedMode = false;
  int _detectionEpoch = 0;
  int _batchEpoch = 0;

  bool _isAiReadyFast() {
    final slmUnlocked =
        ref.read(entitlementProvider).value?.data.limits.slmUnlocked ?? false;
    if (!slmUnlocked) {
      return false;
    }
    final dlState = ref.read(slmModelDownloadControllerProvider);
    final activeId = dlState.activeModelId;
    if (activeId != null &&
        dlState.statusesById[activeId]?.installState ==
            SlmModelInstallState.installed) {
      return true;
    }
    return dlState.statusesById.values.any(
      (s) => s.installState == SlmModelInstallState.installed,
    );
  }

  void refreshRecommendedMode() {
    if (_userManuallyPickedMode ||
        state.hasScannedCurrentVideo ||
        state.isDetecting) {
      return;
    }
    if (_isAiReadyFast() && state.requestedMode != HighlightMode.slm) {
      state = state.copyWith(
        requestedMode: HighlightMode.slm,
        effectiveMode: HighlightMode.slm,
        clearFallbackNotice: true,
      );
    }
  }

  @override
  HighlightsState build() {
    ref.listen<String?>(
      ingestControllerProvider.select((s) => s.selectedVideo?.videoId),
      (_, nextVideoId) {
        if (nextVideoId != state.activeVideoId) {
          resetForNewVideo(videoId: nextVideoId);
        }
      },
    );

    final prefs = ref.read(userPreferencesProvider).value;
    final defaultMode = prefs != null
        ? parseHighlightMode(prefs.defaultHighlightMode)
        : HighlightMode.algorithmic;
    return HighlightsState(
      activeVideoId: ref.read(ingestControllerProvider).selectedVideo?.videoId,
      requestedMode: defaultMode,
      effectiveMode: defaultMode,
      selectedClipLengthSeconds: prefs?.defaultClipLengthSeconds,
    );
  }

  /// Clears previous candidates, batch results, and errors when switching
  /// videos or starting a new project.
  void resetForNewVideo({String? videoId}) {
    _detectionEpoch++;
    _batchEpoch++;
    _batchCancelRequested = false;
    _userManuallyPickedMode = false;
    final prefs = ref.read(userPreferencesProvider).value;
    state = HighlightsState(
      activeVideoId: videoId,
      hasScannedCurrentVideo: false,
      requestedMode: state.requestedMode,
      effectiveMode: state.requestedMode,
      selectedClipLengthSeconds: prefs?.defaultClipLengthSeconds,
    );
  }

  /// Prepares HighlightsScreen for the currently selected video by clearing stale
  /// suggestions from older videos and pre-selecting the recommended scan mode
  /// toggle without auto-running before the user chooses.
  Future<void> syncForCurrentVideo() async {
    final currentVideoId = ref
        .read(ingestControllerProvider)
        .selectedVideo
        ?.videoId;
    if (currentVideoId != state.activeVideoId) {
      resetForNewVideo(videoId: currentVideoId);
    }

    final prefs = ref.read(userPreferencesProvider).value;
    final defaultLen = prefs?.defaultClipLengthSeconds;
    final slmReady =
        _isAiReadyFast() ||
        await ref.read(slmDetectorProvider).isReadyForSlmDetection();
    if (!ref.mounted) {
      return;
    }

    if (!state.hasScannedCurrentVideo && !state.isDetecting) {
      final recommendedMode = _userManuallyPickedMode
          ? state.requestedMode
          : (slmReady ? HighlightMode.slm : HighlightMode.algorithmic);
      state = state.copyWith(
        activeVideoId: currentVideoId,
        requestedMode: recommendedMode,
        effectiveMode: recommendedMode,
        selectedClipLengthSeconds: defaultLen,
        clearSelectedClipLength: defaultLen == null,
        clearFallbackNotice: true,
      );
    }

    // Ensure streamable preview URL is ready in background if not downloaded yet.
    final ingest = ref.read(ingestControllerProvider);
    if (ingest.downloadedFilePath == null &&
        ingest.previewUrl == null &&
        currentVideoId != null) {
      Future.microtask(
        () => ref.read(ingestControllerProvider.notifier).ensurePreviewUrl(),
      );
    }
  }

  /// Backwards-compatible helper: prepares current video defaults and scans.
  Future<void> initForCurrentVideo() async {
    await syncForCurrentVideo();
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
    _userManuallyPickedMode = true;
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
    if (state.hasScannedCurrentVideo) {
      await detectFromCurrentIngest();
    }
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
    if (state.hasScannedCurrentVideo) {
      await detectFromCurrentIngest();
    }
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
      scanStepIndex: 0,
      scanProgress: 0.1,
      scanStageLabel: state.requestedMode == HighlightMode.slm
          ? 'Step 1/3 • Loading on-device AI model...'
          : 'Step 1/3 • Grouping transcript & comments...',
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
            .detectWithOutcome(
              input,
              onProgress: (stepIdx, detail, frac) {
                if (!ref.mounted || detectionEpoch != _detectionEpoch) {
                  return;
                }
                state = state.copyWith(
                  scanStepIndex: stepIdx,
                  scanProgress: frac,
                  scanStageLabel: detail,
                );
              },
            );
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
          activeVideoId: video.videoId,
          hasScannedCurrentVideo: true,
          isDetecting: false,
          scanStepIndex: 2,
          scanProgress: 1.0,
          scanStageLabel: 'Done',
          effectiveMode: outcome.effectiveMode,
          candidates: outcome.candidates,
          selectedIndex: 0,
          selectedIndices: {
            for (var i = 0; i < outcome.candidates.length; i++) i,
          },
          fallbackNotice: outcome.fallbackReason,
        );
      } else {
        state = state.copyWith(
          scanStepIndex: 1,
          scanProgress: 0.52,
          scanStageLabel: 'Step 2/3 • Scoring hook & peak moments...',
        );
        final candidates = await ref
            .read(algorithmicDetectorProvider)
            .detect(input);
        if (!ref.mounted || detectionEpoch != _detectionEpoch) {
          return;
        }
        state = state.copyWith(
          scanStepIndex: 2,
          scanProgress: 0.92,
          scanStageLabel: 'Step 3/3 • Selecting top vertical clips...',
        );
        AppLogger.info(
          'Highlights',
          'Finished Mode A candidates=${candidates.length}',
        );
        state = state.copyWith(
          activeVideoId: video.videoId,
          hasScannedCurrentVideo: true,
          isDetecting: false,
          scanStepIndex: 2,
          scanProgress: 1.0,
          scanStageLabel: 'Done',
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
    if (video == null) {
      state = state.copyWith(
        errorMessage: 'Select a video first before exporting reels.',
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
    final batchEpoch = ++_batchEpoch;
    final exported = <String>[];
    var failedCount = 0;
    var cancelled = false;

    bool isBatchStale() => !ref.mounted || batchEpoch != _batchEpoch;

    String? sourcePath = ingest.downloadedFilePath;
    if (sourcePath == null || sourcePath.isEmpty) {
      state = state.copyWith(
        isBatchRendering: true,
        batchCurrentClip: 0,
        batchTotalClips: indices.length,
        batchCurrentProgress: 0.02,
        batchStageLabel: 'Step 1/4 • Preparing source video...',
        batchExportedPaths: const [],
        batchFailedCount: 0,
        batchQuotaExceeded: false,
        clearError: true,
        clearBatchSummary: true,
      );
      try {
        sourcePath = await ref
            .read(ingestControllerProvider.notifier)
            .prepareSourceForExport(
              onProgress: (frac) {
                if (_batchCancelRequested || isBatchStale()) {
                  return;
                }
                final pct = (frac * 100).round();
                state = state.copyWith(
                  batchCurrentProgress: (frac * 0.35).clamp(0.02, 0.35),
                  batchStageLabel:
                      'Step 1/4 • Preparing source video ($pct%)...',
                );
              },
            );
      } on IngestFailure catch (e) {
        if (isBatchStale()) {
          return;
        }
        state = state.copyWith(
          isBatchRendering: false,
          errorMessage: e.kind == IngestFailureKind.cancelled
              ? null
              : e.userMessage,
          batchSummaryMessage: e.kind == IngestFailureKind.cancelled
              ? 'Batch export cancelled.'
              : null,
        );
        return;
      } catch (e) {
        if (isBatchStale()) {
          return;
        }
        state = state.copyWith(
          isBatchRendering: false,
          errorMessage: 'Could not prepare source video: $e',
        );
        return;
      }
      if (isBatchStale()) {
        return;
      }
      if (sourcePath == null || sourcePath.isEmpty || _batchCancelRequested) {
        state = state.copyWith(
          isBatchRendering: false,
          errorMessage: _batchCancelRequested
              ? null
              : 'Source video could not be prepared.',
        );
        return;
      }
    }

    if (isBatchStale()) {
      return;
    }

    state = state.copyWith(
      isBatchRendering: true,
      batchCurrentClip: 0,
      batchTotalClips: indices.length,
      batchCurrentProgress: 0.38,
      batchStageLabel:
          'Step 2/4 • Verifying export pass (1 ticket for ${indices.length} reels)...',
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
    if (isBatchStale()) {
      if (reserve.ok && reserve.reservationId != null) {
        await releaseSingleClipQuotaSafely(ref, reserve.reservationId!);
      }
      return;
    }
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
      if (_batchCancelRequested || isBatchStale()) {
        cancelled = true;
        break;
      }

      final candidateIndex = indices[step];
      final candidate = state.candidates[candidateIndex];
      final window = _clampClipRange(candidate.start, candidate.end, maxDur);

      state = state.copyWith(
        batchCurrentClip: step + 1,
        batchCurrentProgress: 0.40 + ((step / indices.length) * 0.55),
        batchStageLabel:
            'Step 3/4 • Preparing Reel ${step + 1} of ${indices.length}...',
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
          if (isBatchStale()) {
            clipCancelled = true;
            cancelled = true;
            break;
          }
          if (!event.isComplete) {
            final overall =
                0.40 + (((step + event.fraction) / indices.length) * 0.55);
            state = state.copyWith(
              batchCurrentProgress: overall.clamp(0.40, 0.95),
              batchStageLabel:
                  'Step 3/4 • Reel ${step + 1}/${indices.length}: ${renderStageLabel(event.stage)}',
            );
          } else {
            renderedPath = event.outputPath;
          }
        }
        if (isBatchStale() || _batchCancelRequested) {
          clipCancelled = true;
          cancelled = true;
        } else {
          final finalPath = renderedPath ?? outputPath;
          await exporter.saveToGallery(finalPath);
          exported.add(finalPath);
          if (!isBatchStale()) {
            state = state.copyWith(
              batchCurrentProgress:
                  (0.40 + (((step + 1) / indices.length) * 0.55)).clamp(
                    0.40,
                    0.96,
                  ),
              batchExportedPaths: List<String>.unmodifiable(exported),
            );
          }
        }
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

      if (clipCancelled || _batchCancelRequested || isBatchStale()) {
        cancelled = true;
        break;
      }
    }

    if (isBatchStale()) {
      await releaseSingleClipQuotaSafely(ref, reservationId);
      return;
    }

    if (exported.isNotEmpty) {
      state = state.copyWith(
        batchCurrentProgress: 0.97,
        batchStageLabel: 'Step 4/4 • Finalizing & saving reels...',
      );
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
      selectedIndices: exported.isNotEmpty && !cancelled ? const {} : null,
    );
  }

  /// Clears finished project working state when leaving to Projects or starting
  /// a fresh workflow.
  Future<void> finishAndClearProject() async {
    resetForNewVideo();
    await ref.read(ingestControllerProvider.notifier).reset();
  }

  Future<void> cancelBatchRender() async {
    if (!state.isBatchRendering) {
      return;
    }
    _batchCancelRequested = true;
    ref.read(ingestControllerProvider.notifier).cancelSourcePreparation();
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
