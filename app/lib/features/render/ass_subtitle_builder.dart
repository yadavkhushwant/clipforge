import 'dart:math' as math;

import '../../core/interfaces/youtube_source.dart';

/// Generates SubStation Alpha (.ass) scripts with word-level karaoke captions
/// and mandatory, non-removable channel credit overlays.
class AssSubtitleBuilder {
  const AssSubtitleBuilder();

  /// Builds a complete `.ass` document for a clip starting at [clipStart]..[clipEnd].
  String build({
    required Duration clipStart,
    required Duration clipEnd,
    required List<CaptionCue> captions,
    required String channelName,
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
    final captionFontSize = (64 * scale).round();
    final lowerThirdSize = (42 * scale).round();
    final tagFontSize = (32 * scale).round();
    final captionMarginV = (260 * scale).round();
    final lowerThirdMarginV = (110 * scale).round();
    final tagMarginV = (48 * scale).round();
    final sideMargin = (64 * scale).round();

    buffer.writeln('[V4+ Styles]');
    buffer.writeln(
      'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding',
    );
    // PrimaryColour = highlighted gold (&H0000D4FF in BGR), SecondaryColour = white (&H00FFFFFF)
    buffer.writeln(
      'Style: Captions,Arial,$captionFontSize,&H0000D4FF,&H00FFFFFF,&H00121212,&H80000000,-1,0,0,0,100,100,0,0,1,4,2,2,$sideMargin,$sideMargin,$captionMarginV,1',
    );
    buffer.writeln(
      'Style: CreditLowerThird,Arial,$lowerThirdSize,&H00FFFFFF,&H00FFFFFF,&H00000000,&HB0121212,-1,0,0,0,100,100,0,0,3,10,0,1,$sideMargin,$sideMargin,$lowerThirdMarginV,1',
    );
    buffer.writeln(
      'Style: CreditTag,Arial,$tagFontSize,&HCCFFFFFF,&HCCFFFFFF,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,2,1,9,$sideMargin,$sideMargin,$tagMarginV,1',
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

    // 3. Word-highlighted captions shifted relative to [clipStart].
    for (final cue in captions) {
      if (cue.end <= clipStart || cue.start >= clipEnd) {
        continue;
      }

      final relStart = _clampDuration(cue.start - clipStart, Duration.zero, clipDuration);
      final relEnd = _clampDuration(cue.end - clipStart, Duration.zero, clipDuration);
      if (relEnd <= relStart) {
        continue;
      }

      final lineText = _buildKaraokeText(
        cue: cue,
        clipStart: clipStart,
        clipEnd: clipEnd,
        relStart: relStart,
        relEnd: relEnd,
      );
      if (lineText.isEmpty) {
        continue;
      }

      buffer.writeln(
        'Dialogue: 1,${_formatAssTime(relStart)},${_formatAssTime(relEnd)},Captions,,0,0,0,,$lineText',
      );
    }

    return buffer.toString();
  }

  String _buildKaraokeText({
    required CaptionCue cue,
    required Duration clipStart,
    required Duration clipEnd,
    required Duration relStart,
    required Duration relEnd,
  }) {
    if (cue.words.isEmpty) {
      final cleaned = _escapeAssText(cue.text.trim());
      if (cleaned.isEmpty) {
        return '';
      }
      final cs = math.max(1, (relEnd - relStart).inMilliseconds ~/ 10);
      return '{\\kf$cs}$cleaned';
    }

    final parts = <String>[];
    for (final w in cue.words) {
      if (w.end <= clipStart || w.start >= clipEnd) {
        continue;
      }
      final wStart = _clampDuration(w.start - clipStart, relStart, relEnd);
      final wEnd = _clampDuration(w.end - clipStart, wStart, relEnd);
      final wordText = _escapeAssText(w.text.trim());
      if (wordText.isEmpty) {
        continue;
      }
      final cs = math.max(5, (wEnd - wStart).inMilliseconds ~/ 10);
      parts.add('{\\kf$cs}$wordText');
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
