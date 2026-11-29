import 'dart:math' as math;

import '../../../core/interfaces/highlight_detector.dart';
import '../../../core/interfaces/slm_runtime.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/models/remote_config_dto.dart';
import '../mode_a/algorithmic_highlight_detector.dart';
import '../mode_a/hook_word_scorer.dart';
import '../mode_a/non_max_suppression.dart';
import '../mode_a/sentence_boundary_snapper.dart';
import 'slm_highlight_schema.dart';
import 'slm_model_manager.dart';
import 'transcript_chunker.dart';

class HighlightDetectionOutcome {
  const HighlightDetectionOutcome({
    required this.candidates,
    required this.effectiveMode,
    this.fallbackReason,
  });

  final List<HighlightCandidate> candidates;
  final HighlightMode effectiveMode;
  final String? fallbackReason;
}

/// Mode B [HighlightDetector] using an on-device GGUF SLM with strict JSON
/// validation, caption boundary snapping, and automatic Mode A fallback.
class SlmDetector implements HighlightDetector {
  SlmDetector({
    required SlmRuntime runtime,
    required SlmModelManager modelManager,
    required Future<SlmModelConfigDto?> Function() readModelConfig,
    required Future<String> Function() resolveModelsDir,
    required Future<bool> Function() isSlmEntitled,
    HighlightDetector? fallbackDetector,
    TranscriptChunker? chunker,
    SlmHighlightSchemaValidator? validator,
    SentenceBoundarySnapper? snapper,
    NonMaxSuppression? nms,
  }) : _runtime = runtime,
       _modelManager = modelManager,
       _readModelConfig = readModelConfig,
       _resolveModelsDir = resolveModelsDir,
       _isSlmEntitled = isSlmEntitled,
       _fallbackDetector =
           fallbackDetector ?? const AlgorithmicHighlightDetector(),
       _hasCustomChunker = chunker != null,
       _chunker = chunker ?? const TranscriptChunker(),
       _validator = validator ?? const SlmHighlightSchemaValidator(),
       _snapper = snapper ?? const SentenceBoundarySnapper(),
       _nms = nms ?? const NonMaxSuppression();

  final SlmRuntime _runtime;
  final SlmModelManager _modelManager;
  final Future<SlmModelConfigDto?> Function() _readModelConfig;
  final Future<String> Function() _resolveModelsDir;
  final Future<bool> Function() _isSlmEntitled;
  final HighlightDetector _fallbackDetector;
  final bool _hasCustomChunker;
  final TranscriptChunker _chunker;
  final SlmHighlightSchemaValidator _validator;
  final SentenceBoundarySnapper _snapper;
  final NonMaxSuppression _nms;

  String? _lastFallbackReason;
  String? get lastFallbackReason => _lastFallbackReason;
  int _latestRunId = 0;

  @override
  HighlightMode get mode => HighlightMode.slm;

  /// True when the user has AI Deep Scan unlocked and a compatible model is
  /// downloaded locally and ready to run immediately.
  Future<bool> isReadyForSlmDetection() async {
    try {
      if (!await _isSlmEntitled()) {
        return false;
      }
      final modelConfig = await _readModelConfig();
      if (modelConfig == null) {
        return false;
      }
      final modelsDir = await _resolveModelsDir();
      final status = await _modelManager.inspectStatus(
        config: modelConfig,
        modelsDir: modelsDir,
        verifySha256: false,
      );
      return status.isRamCompatible &&
          status.installState == SlmModelInstallState.installed;
    } catch (_) {
      return false;
    }
  }

  /// Cancels any active AI scan immediately so callers can switch to Quick Scan.
  Future<void> cancelActiveDetection() async {
    _latestRunId++;
    await _runtime.cancelActiveGeneration();
  }

  @override
  Future<List<HighlightCandidate>> detect(HighlightDetectionInput input) async {
    final outcome = await detectWithOutcome(input);
    return outcome.candidates;
  }

  Future<HighlightDetectionOutcome> detectWithOutcome(
    HighlightDetectionInput input, {
    void Function(int stepIndex, String detail, double fraction)? onProgress,
  }) async {
    final runId = ++_latestRunId;
    _lastFallbackReason = null;

    Future<HighlightDetectionOutcome> fallback(String reason) async {
      AppLogger.warn('SlmDetector', 'Falling back to Mode A: $reason');
      _lastFallbackReason = reason;
      onProgress?.call(2, 'Switching to Quick Scan ranking...', 0.85);
      final modeACandidates = await _fallbackDetector.detect(input);
      return HighlightDetectionOutcome(
        candidates: modeACandidates,
        effectiveMode: HighlightMode.algorithmic,
        fallbackReason: reason,
      );
    }

    try {
      AppLogger.info(
        'SlmDetector',
        'Starting Mode B detection video=${input.videoId} dur=${input.videoDuration.inSeconds}s captions=${input.captions.length}',
      );
      onProgress?.call(0, 'Step 1/3 • Loading on-device AI model...', 0.12);

      if (!await _isSlmEntitled()) {
        return fallback('Local SLM mode requires Pro; used Mode A instead.');
      }

      final modelConfig = await _readModelConfig();
      if (modelConfig == null) {
        return fallback('SLM model config unavailable; used Mode A instead.');
      }

      final modelsDir = await _resolveModelsDir();
      final status = await _modelManager.inspectStatus(
        config: modelConfig,
        modelsDir: modelsDir,
      );
      AppLogger.info(
        'SlmDetector',
        'Model id=${modelConfig.effectiveId} version=${modelConfig.version} state=${status.installState} ram=${status.deviceRamMb}/${status.minRamMb}MB',
      );
      if (!status.isRamCompatible) {
        return fallback(
          'Device RAM below ${modelConfig.minRamMb} MB requirement; used Mode A instead.',
        );
      }
      if (status.installState != SlmModelInstallState.installed) {
        return fallback(
          'GGUF model is not downloaded yet; used Mode A instead.',
        );
      }

      final configuredChars = modelConfig.maxCharsPerChunk > 0
          ? math.min(modelConfig.maxCharsPerChunk, 1000)
          : 1000;
      final effectiveChunker = _hasCustomChunker
          ? _chunker
          : TranscriptChunker(maxCharsPerChunk: configuredChars);
      final allChunks = effectiveChunker.chunk(
        captions: input.captions,
        fallbackTranscript: input.transcriptText,
        videoDuration: input.videoDuration,
      );
      if (allChunks.isEmpty) {
        return fallback('Transcript unavailable for SLM; used Mode A instead.');
      }
      if (runId != _latestRunId) {
        return const HighlightDetectionOutcome(
          candidates: [],
          effectiveMode: HighlightMode.slm,
          fallbackReason: 'Superseded by newer highlight detection request.',
        );
      }

      // On long videos (e.g. 90-min podcasts), pre-rank chunks with HookWordScorer
      // and run SLM on the top candidate windows so on-device CPU inference stays responsive.
      const maxChunksForSlm = 4;
      final selectedChunks = _selectTopChunks(
        allChunks,
        input,
        maxChunks: maxChunksForSlm,
      );
      AppLogger.info(
        'SlmDetector',
        'Chunked transcript into ${allChunks.length} chunk(s); evaluating ${selectedChunks.length} with SLM.',
      );

      // Load/switch to the active model path (runtime no-ops if already loaded).
      onProgress?.call(0, 'Step 1/3 • Opening AI model...', 0.22);
      await _runtime.loadModel(status.modelPath);
      if (runId != _latestRunId) {
        return const HighlightDetectionOutcome(
          candidates: [],
          effectiveMode: HighlightMode.slm,
          fallbackReason: 'Superseded by newer highlight detection request.',
        );
      }

      final cfg = input.config;
      final basePrompt = modelConfig.systemPrompt.trim().isNotEmpty
          ? modelConfig.systemPrompt.trim()
          : 'Select 1 viral highlight.';
      final systemPrompt =
          '$basePrompt Target ${cfg.minClipDuration.inSeconds}-${cfg.maxClipDuration.inSeconds}s. '
          'Output ONE line of minified JSON without markdown or newlines matching: '
          '{"highlights":[{"start_sec":12,"end_sec":36,"score":0.9,"title":"Hook title","reason":"Why catchy"}]}';

      final proposals = <HighlightCandidate>[];
      var chunkFailures = 0;
      Object? lastChunkError;

      for (var i = 0; i < selectedChunks.length; i++) {
        if (runId != _latestRunId) {
          AppLogger.info(
            'SlmDetector',
            'Aborting superseded Mode B run before chunk ${i + 1}/${selectedChunks.length}.',
          );
          return const HighlightDetectionOutcome(
            candidates: [],
            effectiveMode: HighlightMode.slm,
            fallbackReason: 'Superseded by newer highlight detection request.',
          );
        }
        final chunk = selectedChunks[i];
        onProgress?.call(
          1,
          'Step 2/3 • Analyzing segment ${i + 1} of ${selectedChunks.length}...',
          0.25 + ((i / selectedChunks.length) * 0.62),
        );
        final userPrompt =
            'Pick 1 best clip using exact timestamps from [${chunk.start.inSeconds}-${chunk.end.inSeconds}]:\n'
            '${chunk.formattedLines}';

        String? lastRawOutput;
        try {
          AppLogger.info(
            'SlmDetector',
            'Chunk ${i + 1}/${selectedChunks.length} [${chunk.start.inSeconds}s..${chunk.end.inSeconds}s] sending to runtime...',
          );
          final rawJson = await _runtime.generateJson(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
          );
          lastRawOutput = rawJson;

          final parsed = _validator.parseAndValidate(
            rawJson,
            videoDuration: input.videoDuration,
            config: cfg,
          );
          AppLogger.info(
            'SlmDetector',
            'Chunk ${i + 1}/${selectedChunks.length} produced ${parsed.length} valid proposal(s).',
          );

          final chunkSpan = chunk.end - chunk.start;
          for (final item in parsed) {
            var rawStart = item.start;
            var rawEnd = item.end;
            // Small models occasionally return offsets relative to chunk start (e.g. 2..20 instead of 340..358).
            if (chunk.start >= const Duration(seconds: 40) &&
                rawStart < chunk.start &&
                rawEnd <= chunkSpan + const Duration(seconds: 15)) {
              rawStart += chunk.start;
              rawEnd += chunk.start;
              if (rawEnd > input.videoDuration) {
                rawEnd = input.videoDuration;
              }
            }
            final snapped = _snapper.snap(
              rawStart: rawStart,
              rawEnd: rawEnd,
              cues: input.captions,
              videoDuration: input.videoDuration,
              minDuration: cfg.minClipDuration,
              maxDuration: cfg.maxClipDuration,
              snapTolerance: cfg.snapTolerance,
            );
            proposals.add(
              HighlightCandidate(
                start: snapped.start,
                end: snapped.end,
                score: item.score,
                mode: HighlightMode.slm,
                title: item.title,
                reason: item.reason,
              ),
            );
          }
        } catch (e, st) {
          chunkFailures++;
          lastChunkError = e;
          final rawSnippet = (lastRawOutput ?? '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final preview = rawSnippet.length > 200
              ? '${rawSnippet.substring(0, 200)}...'
              : rawSnippet;
          AppLogger.warn(
            'SlmDetector',
            'Chunk ${i + 1}/${selectedChunks.length} skipped: $e raw="$preview"\n$st',
          );
        }
      }

      onProgress?.call(2, 'Step 3/3 • Ranking top vertical clips...', 0.92);
      final finalClips = _nms.suppress(
        proposals,
        iouThreshold: cfg.overlapIouThreshold,
        maxClips: cfg.maxClips,
      );

      if (finalClips.isEmpty) {
        final detail = lastChunkError != null ? ' ($lastChunkError)' : '';
        return fallback(
          'SLM returned no usable clips across ${selectedChunks.length} chunks (failures=$chunkFailures)$detail; used Mode A instead.',
        );
      }

      AppLogger.info(
        'SlmDetector',
        'Mode B succeeded with ${finalClips.length} highlight(s) (chunkFailures=$chunkFailures/${selectedChunks.length}).',
      );
      return HighlightDetectionOutcome(
        candidates: finalClips,
        effectiveMode: HighlightMode.slm,
      );
    } catch (e, st) {
      AppLogger.error('SlmDetector', 'Mode B runtime failed', e, st);
      return fallback('Local SLM failed ($e); fell back to Mode A.');
    }
  }

  List<TranscriptChunk> _selectTopChunks(
    List<TranscriptChunk> chunks,
    HighlightDetectionInput input, {
    required int maxChunks,
  }) {
    if (chunks.length <= maxChunks) {
      return chunks;
    }
    const scorer = HookWordScorer();
    final scored = [
      for (var i = 0; i < chunks.length; i++)
        (
          index: i,
          chunk: chunks[i],
          score: scorer
              .scoreWindow(
                input.captions,
                chunks[i].start,
                chunks[i].end,
                hookPhrases: input.config.hookPhrases,
                triggerWords: input.config.triggerWords,
              )
              .score,
        ),
    ];
    scored.sort((a, b) => b.score.compareTo(a.score));
    final picked = scored.take(maxChunks).toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return picked.map((e) => e.chunk).toList();
  }
}
