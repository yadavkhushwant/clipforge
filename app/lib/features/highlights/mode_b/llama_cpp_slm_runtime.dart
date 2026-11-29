import 'dart:async';
import 'dart:io';

import 'package:llamadart/llamadart.dart';

import '../../../core/interfaces/slm_runtime.dart';
import '../../../core/logging/app_logger.dart';

/// [SlmRuntime] backed by `llamadart` running GGUF models in a worker isolate
/// with bundled native `llama.cpp` libraries on Android/iOS/desktop.
class LlamaCppSlmRuntime implements SlmRuntime {
  LlamaCppSlmRuntime({
    this.contextSize = 1536,
    this.maxOutputTokens = 256,
    this.threads = 4,
    this.temperature = 0.15,
    this.generationTimeout = const Duration(seconds: 60),
  });

  final int contextSize;
  final int maxOutputTokens;
  final int threads;
  final double temperature;
  final Duration generationTimeout;

  LlamaEngine? _engine;
  String? _loadedModelPath;
  Future<void> _serialLock = Future<void>.value();
  bool _cancelRequested = false;

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _serialLock = _serialLock.catchError((Object _) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  @override
  Future<bool> isModelLoaded() async =>
      _engine != null && _engine!.isReady && _loadedModelPath != null;

  @override
  Future<void> loadModel(String modelPath) => _synchronized(() async {
    await _loadModelUnlocked(modelPath);
  });

  Future<LlamaEngine> _loadModelUnlocked(String modelPath) async {
    final current = _engine;
    if (current != null && current.isReady && _loadedModelPath == modelPath) {
      return current;
    }
    await _disposeEngineUnlocked();

    final file = File(modelPath);
    if (!await file.exists()) {
      throw StateError('GGUF model file does not exist at $modelPath');
    }

    final sw = Stopwatch()..start();
    AppLogger.info(
      'SlmRuntime',
      'Loading GGUF model via llamadart path=$modelPath bytes=${await file.length()}',
    );

    late final LlamaEngine engine;
    try {
      engine = await LlamaEngine.load(
        LlamaModel(ModelSource.path(modelPath)),
        params: ModelParams(
          contextSize: contextSize,
          batchSize: 512,
          numberOfThreads: threads,
          numberOfThreadsBatch: threads,
          device: ComputeDevice.auto,
        ),
      );
    } catch (e, st) {
      AppLogger.error('SlmRuntime', 'Failed to initialize LlamaEngine', e, st);
      rethrow;
    }

    _engine = engine;
    _loadedModelPath = modelPath;
    sw.stop();
    AppLogger.info(
      'SlmRuntime',
      'Model loaded in ${sw.elapsedMilliseconds}ms (nCtx=$contextSize threads=$threads runtime=${engine.runtime?.name ?? 'native'})',
    );
    return engine;
  }

  @override
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
  }) => _synchronized(() async {
    var engine = _engine;
    final modelPath = _loadedModelPath;
    if ((engine == null || !engine.isReady) && modelPath != null) {
      engine = await _loadModelUnlocked(modelPath);
    }
    if (engine == null || !engine.isReady) {
      throw StateError('No GGUF model is loaded.');
    }

    final sw = Stopwatch()..start();
    AppLogger.info(
      'SlmRuntime',
      'Generating JSON (system=${systemPrompt.length}c user=${userPrompt.length}c maxTokens=$maxOutputTokens timeout=${generationTimeout.inSeconds}s)',
    );

    final messages = <LlamaChatMessage>[
      LlamaChatMessage.fromText(role: LlamaChatRole.system, text: systemPrompt),
      LlamaChatMessage.fromText(role: LlamaChatRole.user, text: userPrompt),
    ];

    // Intentionally omit unconstrained `json_object` GBNF grammar here because
    // per-token grammar masking across Qwen2.5's 152k vocabulary slows mobile
    // CPU decoding drastically; SlmHighlightSchemaValidator handles extraction.
    final pendingCompletion = engine.complete(
      messages,
      params: GenerationParams(
        maxTokens: maxOutputTokens,
        temp: temperature,
        topK: 20,
        penalty: 1.05,
      ),
      enableThinking: false,
    );

    try {
      _cancelRequested = false;
      final completion = await pendingCompletion.timeout(generationTimeout);
      if (_cancelRequested) {
        throw StateError('AI scan cancelled by user.');
      }
      final output = completion.text.trim();
      sw.stop();
      final usage = completion.usage;
      final usageInfo = usage != null
          ? ' promptTok=${usage.promptTokens} outTok=${usage.completionTokens} ttft=${usage.timeToFirstToken?.inMilliseconds ?? -1}ms'
          : '';
      final preview = output.length > 220
          ? '${output.substring(0, 220)}...'
          : output;
      AppLogger.info(
        'SlmRuntime',
        'Generated ${output.length}c in ${sw.elapsedMilliseconds}ms$usageInfo preview="$preview"',
      );
      return output;
    } on TimeoutException {
      AppLogger.warn(
        'SlmRuntime',
        'Generation exceeded ${generationTimeout.inSeconds}s; cancelling active native generation...',
      );
      engine.cancelGeneration();
      var unwound = false;
      try {
        await pendingCompletion.timeout(const Duration(seconds: 4));
        unwound = true;
      } catch (_) {
        // Ignored; check if worker remained blocked below.
      }
      if (!unwound) {
        AppLogger.warn(
          'SlmRuntime',
          'Worker did not unwind within 4s after cancel; resetting LlamaEngine.',
        );
        await _disposeEngineUnlocked();
      }
      throw TimeoutException(
        'SLM generation timed out after ${generationTimeout.inSeconds}s',
      );
    } catch (e, st) {
      AppLogger.error(
        'SlmRuntime',
        'generateJson error after ${sw.elapsedMilliseconds}ms',
        e,
        st,
      );
      rethrow;
    }
  });

  @override
  Future<void> cancelActiveGeneration() async {
    _cancelRequested = true;
    final engine = _engine;
    if (engine != null && engine.isReady) {
      AppLogger.info('SlmRuntime', 'Cancelling active AI scan generation.');
      engine.cancelGeneration();
    }
  }

  @override
  Future<void> dispose() => _synchronized(() async {
    _loadedModelPath = null;
    await _disposeEngineUnlocked();
  });

  Future<void> _disposeEngineUnlocked() async {
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      AppLogger.info('SlmRuntime', 'Disposing LlamaEngine runtime.');
      await engine.dispose();
    }
  }
}
