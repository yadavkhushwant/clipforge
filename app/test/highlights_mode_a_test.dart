import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clipforge/core/interfaces/highlight_detector.dart';
import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/features/highlights/mode_a/algorithmic_highlight_detector.dart';
import 'package:clipforge/features/highlights/mode_a/audio_analyzer.dart';
import 'package:clipforge/features/highlights/mode_a/hook_word_scorer.dart';
import 'package:clipforge/features/highlights/mode_a/non_max_suppression.dart';
import 'package:clipforge/features/highlights/mode_a/scene_detector.dart';
import 'package:clipforge/features/highlights/mode_a/sentence_boundary_snapper.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildPcm16Wav({
  required List<double> secondAmplitudes,
  int sampleRate = 8000,
}) {
  final totalSamples = secondAmplitudes.length * sampleRate;
  final dataBytes = totalSamples * 2;
  final buffer = ByteData(44 + dataBytes);

  void writeAscii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      buffer.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  writeAscii(0, 'RIFF');
  buffer.setUint32(4, 36 + dataBytes, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  buffer.setUint32(16, 16, Endian.little);
  buffer.setUint16(20, 1, Endian.little); // PCM
  buffer.setUint16(22, 1, Endian.little); // Mono
  buffer.setUint32(24, sampleRate, Endian.little);
  buffer.setUint32(28, sampleRate * 2, Endian.little);
  buffer.setUint16(32, 2, Endian.little);
  buffer.setUint16(34, 16, Endian.little);
  writeAscii(36, 'data');
  buffer.setUint32(40, dataBytes, Endian.little);

  var sampleIndex = 0;
  for (final amp in secondAmplitudes) {
    for (var s = 0; s < sampleRate; s++) {
      final val = (math.sin(2 * math.pi * 440 * s / sampleRate) * amp * 32767)
          .round();
      buffer.setInt16(
        44 + sampleIndex * 2,
        val.clamp(-32768, 32767),
        Endian.little,
      );
      sampleIndex++;
    }
  }
  return buffer.buffer.asUint8List();
}

void main() {
  test('AudioAnalyzer computes normalized RMS timeline from WAV bytes', () {
    final wav = _buildPcm16Wav(
      secondAmplitudes: [0.05, 0.05, 0.80, 0.85, 0.10, 0.90],
    );
    const analyzer = AudioAnalyzer();
    final timeline = analyzer.analyzeWavBytes(wav);

    expect(timeline.rmsValues, hasLength(6));
    expect(timeline.rmsValues[0], lessThan(0.2));
    expect(timeline.rmsValues[2], greaterThan(0.8));
    expect(timeline.onsetDeltas[2], greaterThan(0.5));
  });

  test('SceneDetector detects frame-difference spikes across luma frames', () {
    final flat = Uint8List.fromList(List.filled(64, 20));
    final bright = Uint8List.fromList(List.filled(64, 240));

    // 2 fps -> 6 frames = 3 seconds; cut happens at frame 4 (t = 2.0s)
    final frames = [flat, flat, flat, flat, bright, bright];
    const detector = SceneDetector();
    final timeline = detector.analyzeLumaFrames(frames, fps: 2.0);

    expect(timeline.scores, hasLength(3));
    expect(timeline.scores[0], 0.0);
    expect(timeline.scores[2], 1.0);
  });

  test('HookWordScorer ranks viral hook cues above filler cues', () {
    const scorer = HookWordScorer();
    const hookCue = CaptionCue(
      start: Duration(seconds: 10),
      end: Duration(seconds: 13),
      text: "Here's why nobody tells you the 3 biggest mistakes!",
    );
    const fillerCue = CaptionCue(
      start: Duration(seconds: 20),
      end: Duration(seconds: 24),
      text: 'Okay let me adjust my microphone and open the file.',
    );

    final hookRes = scorer.scoreCue(hookCue);
    final fillerRes = scorer.scoreCue(fillerCue);

    expect(hookRes.score, greaterThan(fillerRes.score));
    expect(hookRes.hooks, isNotEmpty);
  });

  test(
    'SentenceBoundarySnapper snaps to sentence ends within duration bounds',
    () {
      const cues = [
        CaptionCue(
          start: Duration(seconds: 0),
          end: Duration(seconds: 8),
          text: 'Intro filler before the point.',
        ),
        CaptionCue(
          start: Duration(seconds: 9),
          end: Duration(seconds: 16),
          text: "Here's why most apps fail fast.",
        ),
        CaptionCue(
          start: Duration(seconds: 16),
          end: Duration(seconds: 25),
          text: 'They never measure latency on real devices.',
        ),
        CaptionCue(
          start: Duration(seconds: 26),
          end: Duration(seconds: 34),
          text: 'And that is the secret!',
        ),
      ];

      const snapper = SentenceBoundarySnapper();
      final snapped = snapper.snap(
        rawStart: const Duration(seconds: 10),
        rawEnd: const Duration(seconds: 27),
        cues: cues,
        videoDuration: const Duration(seconds: 40),
        minDuration: const Duration(seconds: 15),
        maxDuration: const Duration(seconds: 30),
        snapTolerance: const Duration(seconds: 3),
      );

      expect(snapped.start, const Duration(seconds: 9));
      expect(snapped.end, const Duration(seconds: 25));
    },
  );

  test('NonMaxSuppression keeps highest scoring non-overlapping windows', () {
    const nms = NonMaxSuppression();
    const candidates = [
      HighlightCandidate(
        start: Duration(seconds: 10),
        end: Duration(seconds: 30),
        score: 0.90,
        mode: HighlightMode.algorithmic,
      ),
      HighlightCandidate(
        start: Duration(seconds: 12),
        end: Duration(seconds: 32),
        score: 0.85,
        mode: HighlightMode.algorithmic,
      ),
      HighlightCandidate(
        start: Duration(seconds: 50),
        end: Duration(seconds: 70),
        score: 0.80,
        mode: HighlightMode.algorithmic,
      ),
    ];

    final kept = nms.suppress(candidates, iouThreshold: 0.35, maxClips: 3);
    expect(kept, hasLength(2));
    expect(kept[0].start, const Duration(seconds: 10));
    expect(kept[1].start, const Duration(seconds: 50));
  });

  test(
    'AlgorithmicHighlightDetector detects fixture highlights in isolate',
    () async {
      // 2-minute fixture transcript with two distinct hook/energy peaks around 25-45s and 80-100s
      const cues = [
        CaptionCue(
          start: Duration(seconds: 0),
          end: Duration(seconds: 12),
          text: 'Welcome back everyone, today we are setting up the desk.',
        ),
        CaptionCue(
          start: Duration(seconds: 12),
          end: Duration(seconds: 24),
          text: 'Let me check the camera angle and lighting for a moment.',
        ),
        CaptionCue(
          start: Duration(seconds: 25),
          end: Duration(seconds: 33),
          text:
              'Stop doing this 1 biggest mistake when editing vertical reels!',
        ),
        CaptionCue(
          start: Duration(seconds: 33),
          end: Duration(seconds: 43),
          text: "Here's why nobody tells you the secret behind pacing.",
        ),
        CaptionCue(
          start: Duration(seconds: 44),
          end: Duration(seconds: 78),
          text: 'Now let us scroll through a few folder settings slowly.',
        ),
        CaptionCue(
          start: Duration(seconds: 80),
          end: Duration(seconds: 89),
          text: 'Watch what happens when you fix this shocking audio trick?',
        ),
        CaptionCue(
          start: Duration(seconds: 89),
          end: Duration(seconds: 99),
          text: 'This proven hack boosts retention instantly.',
        ),
        CaptionCue(
          start: Duration(seconds: 100),
          end: Duration(seconds: 120),
          text: 'Thanks for watching, see you next week.',
        ),
      ];

      final audioBins = List<double>.filled(120, 0.15);
      for (var i = 25; i <= 43; i++) {
        audioBins[i] = 0.92;
      }
      for (var i = 80; i <= 99; i++) {
        audioBins[i] = 0.88;
      }

      final sceneBins = List<double>.filled(120, 0.10);
      sceneBins[26] = 0.95;
      sceneBins[34] = 0.85;
      sceneBins[81] = 0.90;

      const detector = AlgorithmicHighlightDetector();
      final results = await detector.detect(
        HighlightDetectionInput(
          videoId: 'fixture-vid',
          transcriptText: cues.map((c) => c.text).join(' '),
          videoDuration: const Duration(seconds: 120),
          captions: cues,
          audioRmsTimeline: audioBins,
          sceneChangeTimeline: sceneBins,
          config: const HighlightDetectionConfig(
            minClipDuration: Duration(seconds: 15),
            maxClipDuration: Duration(seconds: 25),
            maxClips: 2,
          ),
        ),
      );

      expect(results, hasLength(2));
      expect(results.first.mode, HighlightMode.algorithmic);
      expect(results.first.score, greaterThan(0.5));

      // Both peaks (~25-44s and ~80-100s) should be selected without overlap
      final starts = results.map((r) => r.start.inSeconds).toList()..sort();
      expect(starts[0], inInclusiveRange(20, 30));
      expect(starts[1], inInclusiveRange(75, 85));
    },
  );
}
