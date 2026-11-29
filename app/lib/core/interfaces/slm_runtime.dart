/// Abstract interface for on-device Small Language Model inference runtimes.
abstract class SlmRuntime {
  Future<bool> isModelLoaded();

  Future<void> loadModel(String modelPath);

  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
  });

  /// Requests immediate cancellation of any active generation without blocking.
  Future<void> cancelActiveGeneration();

  Future<void> dispose();
}
