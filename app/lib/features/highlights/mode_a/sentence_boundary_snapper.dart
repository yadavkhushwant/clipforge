import '../../../core/interfaces/youtube_source.dart';

/// Snaps candidate clip bounds to nearby sentence or caption-cue boundaries.
class SentenceBoundarySnapper {
  const SentenceBoundarySnapper();

  static final _terminalPunctuation = RegExp(r'[.!?]["\x27)\]]*$');

  ({Duration start, Duration end}) snap({
    required Duration rawStart,
    required Duration rawEnd,
    required List<CaptionCue> cues,
    required Duration videoDuration,
    required Duration minDuration,
    required Duration maxDuration,
    required Duration snapTolerance,
  }) {
    if (cues.isEmpty) {
      return _clampBounds(
        rawStart,
        rawEnd,
        videoDuration,
        minDuration,
        maxDuration,
      );
    }

    // Candidate starts: cue 0, cues right after sentence-ending punctuation, or any cue start.
    var snappedStart = rawStart;
    var bestStartDist = snapTolerance + const Duration(milliseconds: 1);
    var bestStartIsSentence = false;

    for (var i = 0; i < cues.length; i++) {
      final candidate = cues[i].start;
      final dist = (candidate - rawStart).abs();
      if (dist > snapTolerance) {
        continue;
      }
      final isSentenceStart =
          i == 0 ||
          _endsSentence(cues[i - 1].text) ||
          (cues[i].start - cues[i - 1].end) >=
              const Duration(milliseconds: 700);

      if (isSentenceStart && (!bestStartIsSentence || dist < bestStartDist)) {
        snappedStart = candidate;
        bestStartDist = dist;
        bestStartIsSentence = true;
      } else if (!bestStartIsSentence && dist < bestStartDist) {
        snappedStart = candidate;
        bestStartDist = dist;
      }
    }

    // Candidate ends: cues ending with terminal punctuation (preferred) or any cue end.
    var snappedEnd = rawEnd;
    var bestEndDist = snapTolerance + const Duration(milliseconds: 1);
    var bestEndIsSentence = false;

    for (var i = 0; i < cues.length; i++) {
      final candidate = cues[i].end;
      final span = candidate - snappedStart;
      if (span < minDuration || span > maxDuration) {
        continue;
      }
      final dist = (candidate - rawEnd).abs();
      if (dist > snapTolerance) {
        continue;
      }
      final isSentenceEnd =
          _endsSentence(cues[i].text) ||
          (i + 1 < cues.length &&
              (cues[i + 1].start - cues[i].end) >=
                  const Duration(milliseconds: 700));

      if (isSentenceEnd && (!bestEndIsSentence || dist < bestEndDist)) {
        snappedEnd = candidate;
        bestEndDist = dist;
        bestEndIsSentence = true;
      } else if (!bestEndIsSentence && dist < bestEndDist) {
        snappedEnd = candidate;
        bestEndDist = dist;
      }
    }

    return _clampBounds(
      snappedStart,
      snappedEnd,
      videoDuration,
      minDuration,
      maxDuration,
    );
  }

  bool _endsSentence(String text) => _terminalPunctuation.hasMatch(text.trim());

  ({Duration start, Duration end}) _clampBounds(
    Duration start,
    Duration end,
    Duration videoDuration,
    Duration minDuration,
    Duration maxDuration,
  ) {
    final safeStart = start < Duration.zero
        ? Duration.zero
        : (start > videoDuration ? videoDuration : start);
    var safeEnd = end > videoDuration ? videoDuration : end;

    if (safeEnd - safeStart > maxDuration) {
      safeEnd = safeStart + maxDuration;
      if (safeEnd > videoDuration) {
        safeEnd = videoDuration;
      }
    }
    if (safeEnd - safeStart < minDuration) {
      final neededEnd = safeStart + minDuration;
      if (neededEnd <= videoDuration) {
        safeEnd = neededEnd;
      } else {
        safeEnd = videoDuration;
      }
    }
    return (start: safeStart, end: safeEnd);
  }
}
