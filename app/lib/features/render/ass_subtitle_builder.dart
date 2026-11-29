import 'dart:math' as math;

import '../../core/interfaces/video_renderer.dart';
import '../../core/interfaces/youtube_source.dart';

class _AssSegment {
  const _AssSegment({
    required this.start,
    required this.end,
    required this.words,
  });

  final Duration start;
  final Duration end;
  final List<_AssWord> words;
}

class _AssWord {
  const _AssWord({required this.text, required this.start, required this.end});

  final String text;
  final Duration start;
  final Duration end;
}

/// Generates SubStation Alpha (.ass) scripts with de-overlapped captions,
/// selectable visual presets, and mandatory non-removable channel credit overlays.
class AssSubtitleBuilder {
  const AssSubtitleBuilder();

  /// Builds a complete `.ass` document for a clip starting at [clipStart]..[clipEnd].
  String build({
    required Duration clipStart,
    required Duration clipEnd,
    required List<CaptionCue> captions,
    required String channelName,
    bool captionsEnabled = true,
    CaptionStyle captionStyle = CaptionStyle.classicBold,
    CaptionColorPreset captionColor = CaptionColorPreset.yellow,
    CaptionBackgroundPreset captionBackground =
        CaptionBackgroundPreset.translucent,
    int playResX = 1080,
    int playResY = 1920,
  }) {
    final trimmedChannel = channelName.trim();
    if (trimmedChannel.isEmpty) {
      throw ArgumentError.value(
        channelName,
        'channelName',
        'Source channel credit is mandatory and cannot be empty.',
      );
    }

    final clipDuration = clipEnd - clipStart;
    if (clipDuration <= Duration.zero) {
      throw ArgumentError('clipEnd must be greater than clipStart.');
    }

    final buffer = StringBuffer();
    buffer.writeln('[Script Info]');
    buffer.writeln('ScriptType: v4.00+');
    buffer.writeln('PlayResX: $playResX');
    buffer.writeln('PlayResY: $playResY');
    buffer.writeln('WrapStyle: 2');
    buffer.writeln('ScaledBorderAndShadow: yes');
    buffer.writeln();

    final scale = playResY / 1920.0;
    final lowerThirdSize = (38 * scale).round();
    final tagFontSize = (28 * scale).round();
    final lowerThirdMarginV = (96 * scale).round();
    final tagMarginV = (44 * scale).round();
    final sideMargin = (64 * scale).round();

    buffer.writeln('[V4+ Styles]');
    buffer.writeln(
      'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding',
    );
    buffer.writeln(
      _buildCaptionsStyleLine(
        captionStyle,
        captionColor,
        captionBackground,
        scale,
        sideMargin,
      ),
    );
    // Frosted dark strip callout in opening seconds (non-removable creator attribution).
    buffer.writeln(
      'Style: CreditLowerThird,Arial,$lowerThirdSize,&H10FFFFFF,&H10FFFFFF,&H9C141222,&H9C141222,-1,0,0,0,100,100,0.4,0,3,10,0,1,$sideMargin,$sideMargin,$lowerThirdMarginV,1',
    );
    // Sleek dark frosted pill badge pinned top-right clear of bottom captions.
    buffer.writeln(
      'Style: CreditTag,Arial,$tagFontSize,&H14FFFFFF,&H14FFFFFF,&HA8101018,&HA8101018,-1,0,0,0,100,100,0.3,0,3,10,0,9,$sideMargin,$sideMargin,$tagMarginV,1',
    );
    buffer.writeln();

    buffer.writeln('[Events]');
    buffer.writeln(
      'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text',
    );

    // 1. Mandatory persistent channel credit tag across full clip duration.
    final fullEnd = _formatAssTime(clipDuration);
    final safeChannel = _escapeAssText(trimmedChannel);
    buffer.writeln(
      'Dialogue: 2,0:00:00.00,$fullEnd,CreditTag,,0,0,0,,Credit: $safeChannel',
    );

    // 2. Mandatory lower-third channel credit callout during opening seconds.
    final lowerThirdDur = clipDuration < const Duration(seconds: 4)
        ? clipDuration
        : const Duration(seconds: 4);
    final lowerEnd = _formatAssTime(lowerThirdDur);
    buffer.writeln(
      'Dialogue: 2,0:00:00.00,$lowerEnd,CreditLowerThird,,0,0,0,,{\\fad(250,350)}Source: $safeChannel',
    );

    if (captionsEnabled) {
      final segments = _normalizeNonOverlappingSegments(
        captions: captions,
        clipStart: clipStart,
        clipEnd: clipEnd,
        clipDuration: clipDuration,
      );
      final useKaraoke = captionStyle != CaptionStyle.minimalClean;

      for (final seg in segments) {
        final lineText = _renderSegmentText(seg, useKaraoke: useKaraoke);
        if (lineText.isEmpty) {
          continue;
        }
        buffer.writeln(
          'Dialogue: 1,${_formatAssTime(seg.start)},${_formatAssTime(seg.end)},Captions,,0,0,0,,$lineText',
        );
      }
    }

    return buffer.toString();
  }

  String _buildCaptionsStyleLine(
    CaptionStyle style,
    CaptionColorPreset color,
    CaptionBackgroundPreset background,
    double scale,
    int sideMargin,
  ) {
    final primary = switch (color) {
      CaptionColorPreset.yellow => '&H0000EAFF',
      CaptionColorPreset.white => '&H00FFFFFF',
      CaptionColorPreset.cyan => '&H00FFE500',
      CaptionColorPreset.coral => '&H008A5CFF',
      CaptionColorPreset.mint => '&H0080DE4A',
    };
    final secondary = color == CaptionColorPreset.white
        ? '&H00D8D8E4'
        : '&H00FFFFFF';

    final useBox =
        style == CaptionStyle.boxedPill ||
        background != CaptionBackgroundPreset.none;
    final boxColor = switch (background) {
      CaptionBackgroundPreset.translucent => '&H78101018',
      CaptionBackgroundPreset.solidBlack => '&H080A0A10',
      CaptionBackgroundPreset.violetPill => '&H388A386D',
      CaptionBackgroundPreset.amberPill => '&H380E5CD9',
      CaptionBackgroundPreset.none =>
        style == CaptionStyle.boxedPill ? '&H90101018' : '&H00000000',
    };

    final borderStyle = useBox ? 3 : 1;
    final outlineColor = useBox ? boxColor : '&H00121218';

    switch (style) {
      case CaptionStyle.classicBold:
        final fs = (58 * scale).round();
        final mv = (300 * scale).round();
        final outline = useBox ? 12 : 4;
        return 'Style: Captions,Arial,$fs,$primary,$secondary,$outlineColor,$boxColor,-1,0,0,0,100,100,0,0,$borderStyle,$outline,${useBox ? 0 : 2},2,$sideMargin,$sideMargin,$mv,1';
      case CaptionStyle.boxedPill:
        final fs = (54 * scale).round();
        final mv = (300 * scale).round();
        return 'Style: Captions,Arial,$fs,$primary,$secondary,$boxColor,$boxColor,-1,0,0,0,100,100,0,0,3,14,0,2,$sideMargin,$sideMargin,$mv,1';
      case CaptionStyle.minimalClean:
        final fs = (48 * scale).round();
        final mv = (280 * scale).round();
        final outline = useBox ? 10 : 2;
        return 'Style: Captions,Arial,$fs,$primary,$secondary,$outlineColor,$boxColor,0,0,0,0,100,100,0,0,$borderStyle,$outline,${useBox ? 0 : 1},2,$sideMargin,$sideMargin,$mv,1';
      case CaptionStyle.centeredPop:
        final fs = (66 * scale).round();
        final mv = (520 * scale).round();
        final outline = useBox ? 14 : 6;
        return 'Style: Captions,Arial,$fs,$primary,$secondary,$outlineColor,$boxColor,-1,0,0,0,100,100,0,0,$borderStyle,$outline,${useBox ? 0 : 2},2,$sideMargin,$sideMargin,$mv,1';
    }
  }

  /// Deduplicates rolling YouTube auto-captions, splits long cues into crisp
  /// <=6-word lines, and enforces strictly non-overlapping timestamps so two
  /// subtitle blocks never mix on screen simultaneously.
  List<_AssSegment> _normalizeNonOverlappingSegments({
    required List<CaptionCue> captions,
    required Duration clipStart,
    required Duration clipEnd,
    required Duration clipDuration,
  }) {
    final sorted =
        captions.where((c) => c.end > clipStart && c.start < clipEnd).toList()
          ..sort((a, b) => a.start.compareTo(b.start));

    final rawSegments = <_AssSegment>[];
    final previousTailWords = <String>[];

    for (final cue in sorted) {
      final relStart = _clampDuration(
        cue.start - clipStart,
        Duration.zero,
        clipDuration,
      );
      final relEnd = _clampDuration(
        cue.end - clipStart,
        Duration.zero,
        clipDuration,
      );
      if (relEnd <= relStart) {
        continue;
      }

      var words = _extractWords(
        cue: cue,
        clipStart: clipStart,
        clipEnd: clipEnd,
        relStart: relStart,
        relEnd: relEnd,
      );
      if (words.isEmpty) {
        continue;
      }

      // Strip rolling-caption prefix duplication (when YouTube repeats the end
      // of the previous caption at the start of the next cue).
      words = _stripOverlappingPrefix(words, previousTailWords);
      if (words.isEmpty) {
        continue;
      }

      previousTailWords
        ..clear()
        ..addAll(words.map((w) => w.text.toLowerCase()));

      // Break long cues into bite-sized chunks (max 6 words per screen).
      const maxWordsPerLine = 6;
      for (var i = 0; i < words.length; i += maxWordsPerLine) {
        final slice = words.sublist(
          i,
          math.min(words.length, i + maxWordsPerLine),
        );
        final segStart = _clampDuration(slice.first.start, relStart, relEnd);
        final segEnd = _clampDuration(slice.last.end, segStart, relEnd);
        if (segEnd > segStart) {
          rawSegments.add(
            _AssSegment(start: segStart, end: segEnd, words: slice),
          );
        }
      }
    }

    if (rawSegments.isEmpty) {
      return const [];
    }

    rawSegments.sort((a, b) => a.start.compareTo(b.start));
    const minGap = Duration(milliseconds: 20);
    const minVisible = Duration(milliseconds: 120);
    final clean = <_AssSegment>[];

    for (var i = 0; i < rawSegments.length; i++) {
      final cur = rawSegments[i];
      var end = cur.end;
      if (i + 1 < rawSegments.length) {
        final nextStart = rawSegments[i + 1].start;
        final capEnd = nextStart > minGap ? nextStart - minGap : nextStart;
        if (end > capEnd) {
          end = capEnd;
        }
      }
      if (end - cur.start >= minVisible) {
        clean.add(_AssSegment(start: cur.start, end: end, words: cur.words));
      }
    }
    return clean;
  }

  List<_AssWord> _extractWords({
    required CaptionCue cue,
    required Duration clipStart,
    required Duration clipEnd,
    required Duration relStart,
    required Duration relEnd,
  }) {
    if (cue.words.isNotEmpty) {
      final result = <_AssWord>[];
      for (final w in cue.words) {
        if (w.end <= clipStart || w.start >= clipEnd) {
          continue;
        }
        final text = _escapeAssText(w.text);
        if (text.isEmpty) {
          continue;
        }
        final wStart = _clampDuration(w.start - clipStart, relStart, relEnd);
        final wEnd = _clampDuration(w.end - clipStart, wStart, relEnd);
        result.add(_AssWord(text: text, start: wStart, end: wEnd));
      }
      if (result.isNotEmpty) {
        return result;
      }
    }

    final tokens = _escapeAssText(
      cue.text,
    ).split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) {
      return const [];
    }
    final spanUs = (relEnd - relStart).inMicroseconds;
    final stepUs = math.max(1, spanUs ~/ tokens.length);
    return [
      for (var i = 0; i < tokens.length; i++)
        _AssWord(
          text: tokens[i],
          start: relStart + Duration(microseconds: stepUs * i),
          end: i == tokens.length - 1
              ? relEnd
              : relStart + Duration(microseconds: stepUs * (i + 1)),
        ),
    ];
  }

  List<_AssWord> _stripOverlappingPrefix(
    List<_AssWord> current,
    List<String> prevWordsLower,
  ) {
    if (prevWordsLower.isEmpty || current.length < 2) {
      return current;
    }
    final maxOverlap = math.min(prevWordsLower.length, current.length - 1);
    for (var overlap = maxOverlap; overlap >= 2; overlap--) {
      var matched = true;
      for (var j = 0; j < overlap; j++) {
        final prevW = prevWordsLower[prevWordsLower.length - overlap + j];
        final curW = current[j].text.toLowerCase();
        if (prevW != curW) {
          matched = false;
          break;
        }
      }
      if (matched) {
        return current.sublist(overlap);
      }
    }
    return current;
  }

  String _renderSegmentText(_AssSegment seg, {required bool useKaraoke}) {
    if (!useKaraoke) {
      return seg.words.map((w) => w.text).join(' ');
    }
    final segMs = math.max(10, (seg.end - seg.start).inMilliseconds);
    final wordCount = seg.words.length;
    final parts = <String>[];
    for (final w in seg.words) {
      final rawMs = (w.end - w.start).inMilliseconds;
      final wordMs = rawMs > 0 ? rawMs : (segMs ~/ wordCount);
      final cs = math.max(5, wordMs ~/ 10);
      parts.add('{\\kf$cs}${w.text}');
    }
    return parts.join(' ');
  }

  Duration _clampDuration(Duration val, Duration min, Duration max) {
    if (val < min) return min;
    if (val > max) return max;
    return val;
  }

  String _escapeAssText(String raw) {
    return raw
        .replaceAll('\\', r'\\')
        .replaceAll('{', r'\{')
        .replaceAll('}', r'\}')
        .replaceAll('\r\n', ' ')
        .replaceAll('\n', ' ')
        .trim();
  }

  String _formatAssTime(Duration d) {
    final totalCs = (d.inMilliseconds / 10).round();
    final cs = (totalCs % 100).toString().padLeft(2, '0');
    final totalSec = totalCs ~/ 100;
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    final mins = ((totalSec ~/ 60) % 60).toString().padLeft(2, '0');
    final hours = (totalSec ~/ 3600).toString();
    return '$hours:$mins:$secs.$cs';
  }
}
