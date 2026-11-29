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
///
/// For production chunk sizes (`maxCharsPerChunk >= 200`), consecutive short
/// caption cues are merged into ~8-second blocks with integer second ranges
/// (`[120-128] ...`) so small on-device models spend tokens on words rather than
/// repeated bracketed timestamps.
class TranscriptChunker {
  const TranscriptChunker({this.maxCharsPerChunk = 1000, this.overlapCues = 2});

  final int maxCharsPerChunk;
  final int overlapCues;

  List<TranscriptChunk> chunk({
    required List<CaptionCue> captions,
    required String fallbackTranscript,
    required Duration videoDuration,
  }) {
    final rawCues = captions.isNotEmpty
        ? captions
        : _fallbackCues(fallbackTranscript, videoDuration);
    if (rawCues.isEmpty) {
      return const [];
    }

    final sourceCues = maxCharsPerChunk >= 200
        ? _mergeShortCues(rawCues)
        : rawCues;

    final chunks = <TranscriptChunk>[];
    var index = 0;

    while (index < sourceCues.length) {
      final buffer = StringBuffer();
      final chunkStart = sourceCues[index].start;
      var endIndex = index;

      while (endIndex < sourceCues.length) {
        final cue = sourceCues[endIndex];
        final cleanText = cue.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (cleanText.isEmpty) {
          endIndex++;
          continue;
        }
        final line = maxCharsPerChunk >= 200
            ? '[${cue.start.inSeconds}-${cue.end.inSeconds}] $cleanText'
            : '[${_sec(cue.start)}-${_sec(cue.end)}] $cleanText';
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

      if (endIndex == index) {
        // Single cue exceeds maxCharsPerChunk: emit truncated cue to advance.
        final cue = sourceCues[index];
        final clean = cue.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        final line = '[${cue.start.inSeconds}-${cue.end.inSeconds}] $clean';
        chunks.add(
          TranscriptChunk(
            start: cue.start,
            end: cue.end,
            formattedLines: line.substring(
              0,
              line.length.clamp(0, maxCharsPerChunk),
            ),
          ),
        );
        endIndex++;
      } else {
        final chunkEnd = sourceCues[endIndex - 1].end;
        chunks.add(
          TranscriptChunk(
            start: chunkStart,
            end: chunkEnd,
            formattedLines: buffer.toString(),
          ),
        );
      }

      if (endIndex >= sourceCues.length) {
        break;
      }

      final overlap = maxCharsPerChunk >= 200 ? 1 : overlapCues;
      final nextIndex = endIndex - overlap;
      index = nextIndex > index ? nextIndex : endIndex;
    }

    return chunks;
  }

  /// Combines rapid 1-3s auto-caption cues into ~8-second readable blocks.
  List<CaptionCue> _mergeShortCues(List<CaptionCue> cues) {
    final merged = <CaptionCue>[];
    CaptionCue? current;
    final textBuf = StringBuffer();

    for (final cue in cues) {
      final clean = cue.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isEmpty) {
        continue;
      }
      if (current == null) {
        current = cue;
        textBuf.write(clean);
        continue;
      }
      final combinedSpan = cue.end - current.start;
      final gap = cue.start - current.end;
      if (combinedSpan <= const Duration(seconds: 9) &&
          gap <= const Duration(seconds: 2) &&
          textBuf.length + clean.length + 1 <= 220) {
        textBuf.write(' ');
        textBuf.write(clean);
        current = CaptionCue(
          start: current.start,
          end: cue.end,
          text: textBuf.toString(),
        );
      } else {
        merged.add(
          CaptionCue(
            start: current.start,
            end: current.end,
            text: textBuf.toString(),
          ),
        );
        current = cue;
        textBuf
          ..clear()
          ..write(clean);
      }
    }

    if (current != null && textBuf.isNotEmpty) {
      merged.add(
        CaptionCue(
          start: current.start,
          end: current.end,
          text: textBuf.toString(),
        ),
      );
    }
    return merged;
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
