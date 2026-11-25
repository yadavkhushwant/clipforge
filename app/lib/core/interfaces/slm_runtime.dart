/// Abstract interface for on-device Small Language Model inference runtimes.
abstract class SlmRuntime {
  Future<bool> isModelLoaded();

  Future<void> loadModel(String modelPath);

  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
  });

  Future<void> dispose();
}
