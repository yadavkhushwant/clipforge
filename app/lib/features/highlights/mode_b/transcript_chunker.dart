import '../../../core/interfaces/youtube_source.dart';

class TranscriptChunk {
  const TranscriptChunk({
    required this.start,
    required this.end,
    required this.formattedLines,
  });

  final Duration start;
  final Duration end;
  final String formattedLines;
}

/// Splits timed captions into overlapping prompt chunks for local GGUF inference.
class TranscriptChunker {
  const TranscriptChunker({
    this.maxCharsPerChunk = 2200,
    this.overlapCues = 3,
  });

  final int maxCharsPerChunk;
  final int overlapCues;

  List<TranscriptChunk> chunk({
    required List<CaptionCue> captions,
    required String fallbackTranscript,
    required Duration videoDuration,
  }) {
    final sourceCues = captions.isNotEmpty
        ? captions
        : _fallbackCues(fallbackTranscript, videoDuration);
    if (sourceCues.isEmpty) {
      return const [];
    }

    final chunks = <TranscriptChunk>[];
    var index = 0;

    while (index < sourceCues.length) {
      final buffer = StringBuffer();
      final chunkStart = sourceCues[index].start;
      var endIndex = index;

      while (endIndex < sourceCues.length) {
        final cue = sourceCues[endIndex];
        final line =
            '[${_sec(cue.start)}-${_sec(cue.end)}] ${cue.text.replaceAll('\n', ' ').trim()}';
        if (buffer.isNotEmpty &&
            buffer.length + line.length + 1 > maxCharsPerChunk) {
          break;
        }
        if (buffer.isNotEmpty) {
          buffer.writeln();
        }
        buffer.write(line);
        endIndex++;
      }

      final chunkEnd = sourceCues[endIndex - 1].end;
      chunks.add(
        TranscriptChunk(
          start: chunkStart,
          end: chunkEnd,
          formattedLines: buffer.toString(),
        ),
      );

      if (endIndex >= sourceCues.length) {
        break;
      }

      final nextIndex = endIndex - overlapCues;
      index = nextIndex > index ? nextIndex : endIndex;
    }

    return chunks;
  }

  List<CaptionCue> _fallbackCues(String transcript, Duration total) {
    final trimmed = transcript.trim();
    if (trimmed.isEmpty || total <= Duration.zero) {
      return const [];
    }
    final sentences = trimmed
        .split(RegExp(r'(?<=[.!?])\s+'))
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (sentences.isEmpty) {
      return const [];
    }

    final stepUs = total.inMicroseconds ~/ sentences.length;
    return [
      for (var i = 0; i < sentences.length; i++)
        CaptionCue(
          start: Duration(microseconds: i * stepUs),
          end: i == sentences.length - 1
              ? total
              : Duration(microseconds: (i + 1) * stepUs),
          text: sentences[i],
        ),
    ];
  }

  String _sec(Duration d) => (d.inMilliseconds / 1000.0).toStringAsFixed(1);
}
