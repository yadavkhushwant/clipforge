import '../../../core/interfaces/highlight_detector.dart';
import '../../../core/interfaces/slm_runtime.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/models/remote_config_dto.dart';
import '../mode_a/algorithmic_highlight_detector.dart';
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

  @override
  HighlightMode get mode => HighlightMode.slm;

  @override
  Future<List<HighlightCandidate>> detect(HighlightDetectionInput input) async {
    final outcome = await detectWithOutcome(input);
    return outcome.candidates;
  }

  Future<HighlightDetectionOutcome> detectWithOutcome(
    HighlightDetectionInput input,
  ) async {
    _lastFallbackReason = null;

    Future<HighlightDetectionOutcome> fallback(String reason) async {
      AppLogger.warn('SlmDetector', 'Falling back to Mode A: $reason');
      _lastFallbackReason = reason;
      final modeACandidates = await _fallbackDetector.detect(input);
      return HighlightDetectionOutcome(
        candidates: modeACandidates,
        effectiveMode: HighlightMode.algorithmic,
        fallbackReason: reason,
      );
    }

    try {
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

      final effectiveChunker = _hasCustomChunker
          ? _chunker
          : TranscriptChunker(
              maxCharsPerChunk: modelConfig.maxCharsPerChunk > 0
                  ? modelConfig.maxCharsPerChunk
                  : 2400,
            );
      final chunks = effectiveChunker.chunk(
        captions: input.captions,
        fallbackTranscript: input.transcriptText,
        videoDuration: input.videoDuration,
      );
      if (chunks.isEmpty) {
        return fallback('Transcript unavailable for SLM; used Mode A instead.');
      }

      // Load/switch to the active model path (runtime no-ops if already loaded).
      await _runtime.loadModel(status.modelPath);

      final cfg = input.config;
      final basePrompt = modelConfig.systemPrompt.trim().isNotEmpty
          ? modelConfig.systemPrompt.trim()
          : 'You select viral short-form video highlights.';
      final systemPrompt =
          '$basePrompt (${cfg.minClipDuration.inSeconds}-${cfg.maxClipDuration.inSeconds}s). '
          'Respond ONLY with strict JSON matching: '
          '{"highlights":[{"start_sec":number,"end_sec":number,"score":number,"title":string,"reason":string}]}.';

      final proposals = <HighlightCandidate>[];
      for (final chunk in chunks) {
        final userPrompt =
            'Video duration: ${input.videoDuration.inSeconds}s.\n'
            'Find up to ${cfg.maxClips} engaging clips in this transcript chunk:\n'
            '${chunk.formattedLines}';

        final rawJson = await _runtime.generateJson(
          systemPrompt: systemPrompt,
          userPrompt: userPrompt,
        );

        final parsed = _validator.parseAndValidate(
          rawJson,
          videoDuration: input.videoDuration,
          config: cfg,
        );

        for (final item in parsed) {
          final snapped = _snapper.snap(
            rawStart: item.start,
            rawEnd: item.end,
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
      }

      final finalClips = _nms.suppress(
        proposals,
        iouThreshold: cfg.overlapIouThreshold,
        maxClips: cfg.maxClips,
      );

      if (finalClips.isEmpty) {
        return fallback('SLM returned no usable clips; used Mode A instead.');
      }

      return HighlightDetectionOutcome(
        candidates: finalClips,
        effectiveMode: HighlightMode.slm,
      );
    } catch (_) {
      return fallback('Local SLM failed or timed out; fell back to Mode A.');
    }
  }
}
