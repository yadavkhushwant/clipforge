import 'dart:async';
import 'dart:io';

import 'package:llama_cpp_dart/llama_cpp_dart.dart';

import '../../../core/interfaces/slm_runtime.dart';

/// [SlmRuntime] backed by `llama_cpp_dart` running GGUF models in a worker isolate.
class LlamaCppSlmRuntime implements SlmRuntime {
  LlamaCppSlmRuntime({
    this.contextSize = 2048,
    this.temperature = 0.2,
    this.generationTimeout = const Duration(seconds: 45),
  });

  final int contextSize;
  final double temperature;
  final Duration generationTimeout;

  LlamaParent? _parent;
  String? _loadedModelPath;

  @override
  Future<bool> isModelLoaded() async =>
      _parent != null && _loadedModelPath != null;

  @override
  Future<void> loadModel(String modelPath) async {
    if (_parent != null && _loadedModelPath == modelPath) {
      return;
    }
    await dispose();

    final file = File(modelPath);
    if (!await file.exists()) {
      throw StateError('GGUF model file does not exist at $modelPath');
    }

    final loadCommand = LlamaLoad(
      path: modelPath,
      modelParams: ModelParams(),
      contextParams: ContextParams()..nCtx = contextSize,
      samplingParams: SamplerParams()..temp = temperature,
    );

    final parent = LlamaParent(loadCommand, ChatMLFormat());
    await parent.init();
    _parent = parent;
    _loadedModelPath = modelPath;
  }

  @override
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final parent = _parent;
    if (parent == null) {
      throw StateError('No GGUF model is loaded.');
    }

    final buffer = StringBuffer();
    final sub = parent.stream.listen(buffer.write);
    try {
      parent.messages = [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userPrompt},
      ];
      final promptId = await parent.sendPrompt(userPrompt);
      await parent.waitForCompletion(promptId).timeout(generationTimeout);
      return buffer.toString().trim();
    } finally {
      await sub.cancel();
    }
  }

  @override
  Future<void> dispose() async {
    final parent = _parent;
    _parent = null;
    _loadedModelPath = null;
    if (parent != null) {
      await parent.dispose();
    }
  }
}
