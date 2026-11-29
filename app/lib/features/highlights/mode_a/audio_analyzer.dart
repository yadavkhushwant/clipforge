import 'dart:math' as math;
import 'dart:typed_data';

/// Normalized audio RMS energy timeline and positive onset deltas.
class AudioTimeline {
  const AudioTimeline({
    required this.binDuration,
    required this.rmsValues,
    required this.onsetDeltas,
  });

  static const empty = AudioTimeline(
    binDuration: Duration(seconds: 1),
    rmsValues: [],
    onsetDeltas: [],
  );

  final Duration binDuration;
  final List<double> rmsValues;
  final List<double> onsetDeltas;

  bool get isEmpty => rmsValues.isEmpty;

  /// Average combined audio energy + onset excitement inside [start]..[end].
  double scoreWindow(Duration start, Duration end) {
    if (rmsValues.isEmpty || binDuration.inMicroseconds <= 0 || end <= start) {
      return 0.0;
    }
    final startIdx = (start.inMicroseconds ~/ binDuration.inMicroseconds).clamp(
      0,
      rmsValues.length - 1,
    );
    final endIdx = ((end.inMicroseconds - 1) ~/ binDuration.inMicroseconds)
        .clamp(startIdx, rmsValues.length - 1);

    var rmsSum = 0.0;
    var peakRms = 0.0;
    var onsetSum = 0.0;
    final count = endIdx - startIdx + 1;
    for (var i = startIdx; i <= endIdx; i++) {
      final rms = rmsValues[i];
      rmsSum += rms;
      if (rms > peakRms) {
        peakRms = rms;
      }
      if (i < onsetDeltas.length) {
        onsetSum += onsetDeltas[i];
      }
    }
    final avgRms = rmsSum / count;
    final avgOnset = onsetSum / count;
    return (0.55 * avgRms + 0.25 * peakRms + 0.20 * avgOnset).clamp(0.0, 1.0);
  }
}

/// Pure-Dart RMS audio timeline analyzer supporting PCM16, WAV, and normalized bins.
class AudioAnalyzer {
  const AudioAnalyzer();

  /// Computes a normalized RMS timeline from signed 16-bit little-endian PCM bytes.
  AudioTimeline analyzePcm16(
    Uint8List pcmBytes, {
    required int sampleRate,
    int channels = 1,
    Duration binDuration = const Duration(seconds: 1),
  }) {
    if (pcmBytes.length < 2 || sampleRate <= 0 || channels <= 0) {
      return AudioTimeline.empty;
    }

    final frameBytes = 2 * channels;
    final totalFrames = pcmBytes.length ~/ frameBytes;
    final framesPerBin = math.max(
      1,
      (sampleRate * binDuration.inMicroseconds / Duration.microsecondsPerSecond)
          .round(),
    );
    if (totalFrames == 0) {
      return AudioTimeline.empty;
    }

    final byteData = ByteData.sublistView(pcmBytes);
    final rawRms = <double>[];

    for (
      var offsetFrame = 0;
      offsetFrame < totalFrames;
      offsetFrame += framesPerBin
    ) {
      final endFrame = math.min(totalFrames, offsetFrame + framesPerBin);
      var sumSquares = 0.0;
      var sampleCount = 0;

      for (var f = offsetFrame; f < endFrame; f++) {
        for (var ch = 0; ch < channels; ch++) {
          final byteIndex = (f * channels + ch) * 2;
          final sample = byteData.getInt16(byteIndex, Endian.little) / 32768.0;
          sumSquares += sample * sample;
          sampleCount++;
        }
      }
      rawRms.add(sampleCount > 0 ? math.sqrt(sumSquares / sampleCount) : 0.0);
    }

    return fromNormalizedTimeline(
      _normalizeRobust(rawRms),
      binDuration: binDuration,
    );
  }

  /// Parses an uncompressed PCM16 RIFF/WAVE buffer and computes its RMS timeline.
  AudioTimeline analyzeWavBytes(
    Uint8List wavBytes, {
    Duration binDuration = const Duration(seconds: 1),
  }) {
    if (wavBytes.length < 44) {
      return AudioTimeline.empty;
    }
    final header = String.fromCharCodes(wavBytes.sublist(0, 4));
    final wave = String.fromCharCodes(wavBytes.sublist(8, 12));
    if (header != 'RIFF' || wave != 'WAVE') {
      return AudioTimeline.empty;
    }

    final data = ByteData.sublistView(wavBytes);
    var offset = 12;
    int? channels;
    int? sampleRate;
    int? bitsPerSample;
    Uint8List? pcmData;

    while (offset + 8 <= wavBytes.length) {
      final chunkId = String.fromCharCodes(
        wavBytes.sublist(offset, offset + 4),
      );
      final chunkSize = data.getUint32(offset + 4, Endian.little);
      final payloadStart = offset + 8;
      final payloadEnd = math.min(wavBytes.length, payloadStart + chunkSize);

      if (chunkId == 'fmt ' && payloadEnd - payloadStart >= 16) {
        final audioFormat = data.getUint16(payloadStart, Endian.little);
        if (audioFormat != 1) {
          return AudioTimeline.empty; // Only uncompressed PCM supported.
        }
        channels = data.getUint16(payloadStart + 2, Endian.little);
        sampleRate = data.getUint32(payloadStart + 4, Endian.little);
        bitsPerSample = data.getUint16(payloadStart + 14, Endian.little);
      } else if (chunkId == 'data') {
        pcmData = Uint8List.sublistView(wavBytes, payloadStart, payloadEnd);
        break;
      }

      final paddedSize = chunkSize.isOdd ? chunkSize + 1 : chunkSize;
      offset = payloadStart + paddedSize;
    }

    if (pcmData == null ||
        channels == null ||
        sampleRate == null ||
        bitsPerSample != 16) {
      return AudioTimeline.empty;
    }

    return analyzePcm16(
      pcmData,
      sampleRate: sampleRate,
      channels: channels,
      binDuration: binDuration,
    );
  }

  /// Builds an [AudioTimeline] from pre-sampled RMS values.
  AudioTimeline fromNormalizedTimeline(
    List<double> raw, {
    Duration binDuration = const Duration(seconds: 1),
  }) {
    if (raw.isEmpty) {
      return AudioTimeline.empty;
    }
    final normalized = _normalizeRobust(raw);
    final deltas = List<double>.filled(normalized.length, 0.0);
    for (var i = 1; i < normalized.length; i++) {
      final diff = normalized[i] - normalized[i - 1];
      deltas[i] = diff > 0 ? diff.clamp(0.0, 1.0) : 0.0;
    }
    return AudioTimeline(
      binDuration: binDuration,
      rmsValues: normalized,
      onsetDeltas: deltas,
    );
  }

  List<double> _normalizeRobust(List<double> values) {
    if (values.isEmpty) {
      return const [];
    }
    final sorted = List<double>.from(values)..sort();
    final p95Index = ((sorted.length - 1) * 0.95).round();
    final scale = sorted[p95Index] > 0 ? sorted[p95Index] : sorted.last;
    if (scale <= 0) {
      return List<double>.filled(values.length, 0.0);
    }
    return values.map((v) => (v / scale).clamp(0.0, 1.0)).toList();
  }
}
