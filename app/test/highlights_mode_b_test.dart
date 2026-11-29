import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clipforge/core/interfaces/highlight_detector.dart';
import 'package:clipforge/core/interfaces/slm_runtime.dart';
import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/core/models/remote_config_dto.dart';
import 'package:clipforge/features/highlights/mode_b/device_capability_checker.dart';
import 'package:clipforge/features/highlights/mode_b/slm_detector.dart';
import 'package:clipforge/features/highlights/mode_b/slm_highlight_schema.dart';
import 'package:clipforge/features/highlights/mode_b/slm_model_manager.dart';
import 'package:clipforge/features/highlights/mode_b/transcript_chunker.dart';
import 'package:clipforge/features/ingest/resumable_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeCapabilityChecker implements DeviceCapabilityChecker {
  FakeCapabilityChecker({
    this.ramMb = 6144,
    this.freeBytes = 4 * 1024 * 1024 * 1024,
  });

  int? ramMb;
  int? freeBytes;

  @override
  Future<int?> getTotalRamMb() async => ramMb;

  @override
  Future<int?> getFreeStorageBytes(String directoryPath) async => freeBytes;
}

class FakeSlmRuntime implements SlmRuntime {
  bool loaded = false;
  String? loadedPath;
  String nextResponse = '';
  final List<String> queuedResponses = [];
  int generateCalls = 0;
  Object? nextError;

  @override
  Future<bool> isModelLoaded() async => loaded;

  @override
  Future<void> loadModel(String modelPath) async {
    loadedPath = modelPath;
    loaded = true;
  }

  @override
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    generateCalls += 1;
    if (nextError != null) {
      throw nextError!;
    }
    if (queuedResponses.isNotEmpty) {
      return queuedResponses.removeAt(0);
    }
    return nextResponse;
  }

  @override
  Future<void> dispose() async {
    loaded = false;
  }
}

void main() {
  test(
    'SlmModelManager enforces RAM & storage gates, resumes, verifies SHA-256, and deletes',
    () async {
      final modelBytes = utf8.encode('FAKE-GGUF-WEIGHTS-DATA-' * 64);
      final expectedHash = sha256.convert(modelBytes).toString();

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/model.gguf') {
          req.response.statusCode = HttpStatus.found;
          req.response.headers.set(
            HttpHeaders.locationHeader,
            '/cdn/model.gguf',
          );
          await req.response.close();
          return;
        }
        final range = req.headers.value(HttpHeaders.rangeHeader);
        if (range != null && range.startsWith('bytes=')) {
          final start = int.parse(
            range.replaceFirst('bytes=', '').split('-').first,
          );
          final slice = modelBytes.sublist(start);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-${modelBytes.length - 1}/${modelBytes.length}',
          );
          req.response.contentLength = slice.length;
          req.response.add(slice);
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.contentLength = modelBytes.length;
          req.response.add(modelBytes);
        }
        await req.response.close();
      });

      final tempDir = await Directory.systemTemp.createTemp(
        'clipforge_gguf_test_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final config = SlmModelConfigDto(
        version: 'qwen-test-v1',
        url: 'http://127.0.0.1:${server.port}/model.gguf',
        sha256: expectedHash,
        sizeBytes: modelBytes.length,
        minRamMb: 4096,
      );

      // 1. Low RAM device rejected
      final lowRamManager = SlmModelManager(
        downloader: ResumableDownloader(),
        capabilityChecker: FakeCapabilityChecker(ramMb: 2048),
      );
      expect(
        () => lowRamManager
            .downloadModel(config: config, modelsDir: tempDir.path)
            .toList(),
        throwsA(isA<SlmModelException>()),
      );

      // 2. Insufficient storage rejected
      final lowDiskManager = SlmModelManager(
        downloader: ResumableDownloader(),
        capabilityChecker: FakeCapabilityChecker(ramMb: 6144, freeBytes: 100),
      );
      expect(
        () => lowDiskManager
            .downloadModel(config: config, modelsDir: tempDir.path)
            .toList(),
        throwsA(isA<SlmModelException>()),
      );

      // 3. Resumable download + SHA-256 verification succeeds
      final manager = SlmModelManager(
        downloader: ResumableDownloader(),
        capabilityChecker: FakeCapabilityChecker(ramMb: 6144),
      );
      final modelPath = manager.resolveModelPath(tempDir.path, config);
      await File('$modelPath.part').writeAsBytes(modelBytes.sublist(0, 200));

      final progressEvents = await manager
          .downloadModel(config: config, modelsDir: tempDir.path)
          .toList();
      expect(progressEvents.last.isComplete, isTrue);

      final status = await manager.inspectStatus(
        config: config,
        modelsDir: tempDir.path,
      );
      expect(status.installState, SlmModelInstallState.installed);
      expect(status.checksumVerified, isTrue);

      // 4. Delete removes file cleanly
      await manager.deleteModel(config: config, modelsDir: tempDir.path);
      expect(await File(modelPath).exists(), isFalse);
    },
  );

  test(
    'SlmModelManager deletes file when SHA-256 checksum mismatches',
    () async {
      final modelBytes = utf8.encode('corrupted-gguf-payload');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = modelBytes.length;
        req.response.add(modelBytes);
        await req.response.close();
      });

      final tempDir = await Directory.systemTemp.createTemp(
        'clipforge_gguf_bad_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final config = SlmModelConfigDto(
        version: 'bad-v1',
        url: 'http://127.0.0.1:${server.port}/bad.gguf',
        sha256: '0' * 64,
        sizeBytes: modelBytes.length,
        minRamMb: 2048,
      );

      final manager = SlmModelManager(
        downloader: ResumableDownloader(),
        capabilityChecker: FakeCapabilityChecker(),
      );

      await expectLater(
        manager.downloadModel(config: config, modelsDir: tempDir.path).toList(),
        throwsA(isA<SlmModelException>()),
      );
      expect(
        await File(manager.resolveModelPath(tempDir.path, config)).exists(),
        isFalse,
      );
    },
  );

  test(
    'ResumableDownloader accelerates Range downloads across 4 parallel streams',
    () async {
      final payload = List<int>.generate(128 * 1024, (i) => (i * 17) % 251);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      var rangeRequestCount = 0;
      server.listen((req) async {
        req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        final range = req.headers.value(HttpHeaders.rangeHeader);
        if (range != null && range.startsWith('bytes=')) {
          rangeRequestCount++;
          final parts = range.replaceFirst('bytes=', '').split('-');
          final start = int.parse(parts[0]);
          final end = parts.length > 1 && parts[1].isNotEmpty
              ? int.parse(parts[1])
              : payload.length - 1;
          final slice = payload.sublist(start, end + 1);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/${payload.length}',
          );
          req.response.contentLength = slice.length;
          req.response.add(slice);
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.contentLength = payload.length;
          req.response.add(payload);
        }
        await req.response.close();
      });

      final tempDir = await Directory.systemTemp.createTemp(
        'clipforge_parallel_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final destPath = '${tempDir.path}/fast.gguf';
      final downloader = ResumableDownloader(
        parallelConnections: 4,
        parallelThresholdBytes: 32 * 1024,
      );
      final events = await downloader
          .download(
            url: Uri.parse('http://127.0.0.1:${server.port}/fast.gguf'),
            destinationPath: destPath,
            expectedTotalBytes: payload.length,
          )
          .toList();

      expect(events.last.isComplete, isTrue);
      expect(rangeRequestCount, greaterThanOrEqualTo(4));
      expect(await File(destPath).readAsBytes(), payload);
      expect(File('$destPath.part.0').existsSync(), isFalse);
    },
  );

  test(
    'TranscriptChunker chunks with overlap & schema validator enforces JSON',
    () {
      const cues = [
        CaptionCue(
          start: Duration(seconds: 0),
          end: Duration(seconds: 10),
          text: 'First sentence.',
        ),
        CaptionCue(
          start: Duration(seconds: 10),
          end: Duration(seconds: 20),
          text: 'Second sentence.',
        ),
        CaptionCue(
          start: Duration(seconds: 20),
          end: Duration(seconds: 30),
          text: 'Third sentence.',
        ),
        CaptionCue(
          start: Duration(seconds: 30),
          end: Duration(seconds: 40),
          text: 'Fourth sentence.',
        ),
      ];
      const chunker = TranscriptChunker(maxCharsPerChunk: 55, overlapCues: 1);
      final chunks = chunker.chunk(
        captions: cues,
        fallbackTranscript: '',
        videoDuration: const Duration(seconds: 40),
      );
      expect(chunks.length, greaterThan(1));

      const validator = SlmHighlightSchemaValidator();
      final parsed = validator.parseAndValidate(
        '''
Here is the JSON:
```json
{
  "highlights": [
    {"start_sec": 10.2, "end_sec": 29.8, "score": 0.91, "title": "Strong Hook", "reason": "Great story"}
  ]
}
```
''',
        videoDuration: const Duration(seconds: 60),
        config: const HighlightDetectionConfig(),
      );
      expect(parsed, hasLength(1));
      expect(parsed.first.title, 'Strong Hook');

      expect(
        () => validator.parseAndValidate(
          'not json at all',
          videoDuration: const Duration(seconds: 60),
          config: const HighlightDetectionConfig(),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'SlmDetector snaps GGUF highlights to captions and falls back to Mode A on failure',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'clipforge_slm_det_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final payload = utf8.encode('gguf-bytes');
      final config = SlmModelConfigDto(
        version: 'v1',
        url: 'https://cdn.example.net/model.gguf',
        sha256: sha256.convert(payload).toString(),
        sizeBytes: payload.length,
        minRamMb: 4096,
      );

      final manager = SlmModelManager(
        downloader: ResumableDownloader(),
        capabilityChecker: FakeCapabilityChecker(ramMb: 6144),
      );
      await File(
        manager.resolveModelPath(tempDir.path, config),
      ).writeAsBytes(payload);

      final runtime = FakeSlmRuntime()
        ..nextResponse = jsonEncode({
          'highlights': [
            {
              'start_sec': 11.2,
              'end_sec': 27.6,
              'score': 0.94,
              'title': 'Secret Pacing Trick',
              'reason': 'Opens with strong hook',
            },
          ],
        });

      const cues = [
        CaptionCue(
          start: Duration(seconds: 0),
          end: Duration(seconds: 9),
          text: 'Intro before the hook.',
        ),
        CaptionCue(
          start: Duration(seconds: 10),
          end: Duration(seconds: 18),
          text: "Here's why nobody tells you the pacing secret.",
        ),
        CaptionCue(
          start: Duration(seconds: 18),
          end: Duration(seconds: 28),
          text: 'Use this proven hack in every reel.',
        ),
        CaptionCue(
          start: Duration(seconds: 29),
          end: Duration(seconds: 45),
          text: 'Closing remarks.',
        ),
      ];

      final input = HighlightDetectionInput(
        videoId: 'vid-slm',
        transcriptText: cues.map((c) => c.text).join(' '),
        videoDuration: const Duration(seconds: 45),
        captions: cues,
      );

      var entitled = true;
      final detector = SlmDetector(
        runtime: runtime,
        modelManager: manager,
        readModelConfig: () async => config,
        resolveModelsDir: () async => tempDir.path,
        isSlmEntitled: () async => entitled,
      );

      // 1. Happy path -> Mode B snaps 11.2..27.6 to caption sentence bounds 10..28
      final okOutcome = await detector.detectWithOutcome(input);
      expect(okOutcome.effectiveMode, HighlightMode.slm);
      expect(okOutcome.fallbackReason, isNull);
      expect(okOutcome.candidates, hasLength(1));
      expect(okOutcome.candidates.first.start, const Duration(seconds: 10));
      expect(okOutcome.candidates.first.end, const Duration(seconds: 28));

      // 2. Invalid JSON -> falls back to Mode A
      runtime.nextResponse = 'malformed { json';
      final badJsonOutcome = await detector.detectWithOutcome(input);
      expect(badJsonOutcome.effectiveMode, HighlightMode.algorithmic);
      expect(badJsonOutcome.fallbackReason, isNotNull);
      expect(badJsonOutcome.candidates, isNotEmpty);

      // 3. Free tier (not entitled) -> falls back to Mode A
      entitled = false;
      final lockedOutcome = await detector.detectWithOutcome(input);
      expect(lockedOutcome.effectiveMode, HighlightMode.algorithmic);
      expect(lockedOutcome.fallbackReason, contains('Pro'));
    },
  );

  test(
    'SlmDetector caps long videos at top 6 chunks and tolerates bad chunks',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'clipforge_slm_cap_',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      const config = SlmModelConfigDto(
        version: 'cap-v1',
        url: 'https://example.com/cap.gguf',
        sha256: 'replace-with-sha256-checksum',
        sizeBytes: 32,
        minRamMb: 2048,
        maxCharsPerChunk: 80,
      );
      final manager = SlmModelManager(
        downloader: ResumableDownloader(),
        capabilityChecker: FakeCapabilityChecker(),
      );
      await File(
        manager.resolveModelPath(tempDir.path, config),
      ).writeAsBytes(utf8.encode('gguf'));

      final cues = [
        for (var i = 0; i < 20; i++)
          CaptionCue(
            start: Duration(seconds: i * 10),
            end: Duration(seconds: (i + 1) * 10),
            text: i == 5
                ? 'Here is why nobody tells you this biggest mistake?'
                : 'Segment number $i talking about supply chains and trade.',
          ),
      ];

      final runtime = FakeSlmRuntime()
        ..queuedResponses.addAll([
          'not valid json at all',
          '{"highlights":[]}',
          jsonEncode({
            'highlights': [
              {
                'start_sec': 45,
                'end_sec': 65,
                'score': 0.88,
                'title': 'Trade insight',
                'reason': 'Strong hook',
              },
            ],
          }),
        ])
        ..nextResponse = '{"highlights":[]}';

      final detector = SlmDetector(
        runtime: runtime,
        modelManager: manager,
        readModelConfig: () async => config,
        resolveModelsDir: () async => tempDir.path,
        isSlmEntitled: () async => true,
      );

      final outcome = await detector.detectWithOutcome(
        HighlightDetectionInput(
          videoId: 'long-pod',
          transcriptText: cues.map((c) => c.text).join(' '),
          videoDuration: const Duration(seconds: 200),
          captions: cues,
        ),
      );

      expect(outcome.effectiveMode, HighlightMode.slm);
      expect(outcome.candidates, hasLength(1));
      expect(runtime.generateCalls, lessThanOrEqualTo(4));
    },
  );

  test(
    'SlmDetector aborts superseded run and caps chunk prompt size for mobile speed',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('slm_supersede_');
      addTearDown(() async => tempDir.delete(recursive: true));

      final config = const SlmModelConfigDto(
        id: 'sup-v1',
        version: 'sup-v1',
        url: 'https://example.com/model.gguf',
        sha256: 'replace-with-sha256-checksum',
        sizeBytes: 32,
        minRamMb: 2048,
        maxCharsPerChunk: 2400,
      );
      final manager = SlmModelManager(
        downloader: ResumableDownloader(),
        capabilityChecker: FakeCapabilityChecker(),
      );
      await File(
        manager.resolveModelPath(tempDir.path, config),
      ).writeAsBytes(utf8.encode('gguf'));

      final cues = [
        for (var i = 0; i < 40; i++)
          CaptionCue(
            start: Duration(seconds: i * 10),
            end: Duration(seconds: (i + 1) * 10),
            text:
                'Here is why segment $i matters so much with long commentary and deep examples about startups and economics.',
          ),
      ];

      final gate = Completer<void>();
      var firstCallSeen = false;
      final prompts = <String>[];
      final slowRuntime = _CallbackSlmRuntime((sys, usr) async {
        prompts.add(usr);
        if (!firstCallSeen) {
          firstCallSeen = true;
          await gate.future;
        }
        return jsonEncode({
          'highlights': [
            {
              'start_sec': 10,
              'end_sec': 30,
              'score': 0.9,
              'title': 'Key highlight',
              'reason': 'Compelling hook',
            },
          ],
        });
      });

      final detector = SlmDetector(
        runtime: slowRuntime,
        modelManager: manager,
        readModelConfig: () async => config,
        resolveModelsDir: () async => tempDir.path,
        isSlmEntitled: () async => true,
      );

      final input = HighlightDetectionInput(
        videoId: 'vid-sup',
        transcriptText: cues.map((c) => c.text).join(' '),
        videoDuration: const Duration(seconds: 400),
        captions: cues,
      );

      final run1Future = detector.detectWithOutcome(input);
      // Allow run 1 to reach the first generateJson call cleanly.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final run2Future = detector.detectWithOutcome(input);
      gate.complete();

      final res1 = await run1Future;
      final res2 = await run2Future;

      expect(res1.fallbackReason, contains('Superseded'));
      expect(res2.effectiveMode, HighlightMode.slm);
      expect(res2.candidates, isNotEmpty);
      expect(prompts.length, lessThanOrEqualTo(5));
      expect(prompts.every((p) => p.length <= 1650), isTrue);
    },
  );

  test(
    'SlmHighlightSchemaValidator salvages completed items from truncated JSON and TranscriptChunker merges cues',
    () {
      const validator = SlmHighlightSchemaValidator();
      const truncatedOutput = '''
```json
{
  "highlights": [
    {
      "start": "5:40",
      "end": "6:02",
      "rating": 9,
      "title": "Shadow trade hook",
      "reason": "Strong opening claim"
    },
    {
      "start_sec": 370,
      "end_sec": 39''';

      final salvaged = validator.parseAndValidate(
        truncatedOutput,
        videoDuration: const Duration(minutes: 10),
        config: const HighlightDetectionConfig(),
      );
      expect(salvaged, hasLength(1));
      expect(salvaged.first.start, const Duration(seconds: 340));
      expect(salvaged.first.end, const Duration(seconds: 362));
      expect(salvaged.first.score, closeTo(0.9, 0.001));
      expect(salvaged.first.title, 'Shadow trade hook');

      final rapidCues = [
        for (var i = 0; i < 30; i++)
          CaptionCue(
            start: Duration(seconds: i * 2),
            end: Duration(seconds: (i + 1) * 2),
            text: 'Quick phrase $i.',
          ),
      ];
      const chunker = TranscriptChunker(maxCharsPerChunk: 1000);
      final chunks = chunker.chunk(
        captions: rapidCues,
        fallbackTranscript: '',
        videoDuration: const Duration(seconds: 60),
      );
      expect(chunks, hasLength(1));
      expect(chunks.first.formattedLines, contains('[0-'));
    },
  );
}

class _CallbackSlmRuntime implements SlmRuntime {
  _CallbackSlmRuntime(this._onGenerate);

  final Future<String> Function(String sys, String usr) _onGenerate;
  bool _loaded = false;

  @override
  Future<bool> isModelLoaded() async => _loaded;

  @override
  Future<void> loadModel(String modelPath) async {
    _loaded = true;
  }

  @override
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
  }) => _onGenerate(systemPrompt, userPrompt);

  @override
  Future<void> dispose() async {
    _loaded = false;
  }
}
