import '../../core/interfaces/youtube_source.dart';

/// Extracts an 11-character YouTube video ID from a URL or raw ID string.
String? extractYouTubeVideoId(String rawInput) {
  final input = rawInput.trim();
  if (input.isEmpty) {
    return null;
  }

  final directIdPattern = RegExp(r'^[a-zA-Z0-9_-]{11}$');
  if (directIdPattern.hasMatch(input)) {
    return input;
  }

  final uri = Uri.tryParse(input);
  if (uri == null || !uri.hasScheme) {
    return null;
  }

  final host = uri.host.toLowerCase();
  if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
    final seg = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
    return directIdPattern.hasMatch(seg) ? seg : null;
  }

  if (host.contains('youtube.com') || host.contains('youtube-nocookie.com')) {
    final vParam = uri.queryParameters['v'];
    if (vParam != null && directIdPattern.hasMatch(vParam)) {
      return vParam;
    }
    if (uri.pathSegments.length >= 2) {
      final first = uri.pathSegments[0];
      final second = uri.pathSegments[1];
      if ((first == 'shorts' || first == 'embed' || first == 'live') &&
          directIdPattern.hasMatch(second)) {
        return second;
      }
    }
  }

  return null;
}

/// Detects Creative Commons vs Standard license markers from YouTube watch-page HTML.
VideoLicense detectLicenseFromWatchHtml(String? html) {
  if (html == null || html.isEmpty) {
    return VideoLicense.unknown;
  }
  final lower = html.toLowerCase();
  if (lower.contains('creative commons attribution license') ||
      lower.contains('creativecommons.org/licenses/by')) {
    return VideoLicense.creativeCommons;
  }
  if (lower.contains('standard youtube license')) {
    return VideoLicense.standard;
  }
  return VideoLicense.unknown;
}

/// Interpolates word-level timestamps evenly across [start]..[end] when absent.
List<CaptionWord> interpolateWords({
  required String text,
  required Duration start,
  required Duration end,
}) {
  final tokens = text
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (tokens.isEmpty) {
    return const [];
  }

  final totalUs = (end - start).inMicroseconds;
  if (totalUs <= 0) {
    return tokens
        .map((t) => CaptionWord(text: t, start: start, end: end))
        .toList();
  }

  final stepUs = totalUs ~/ tokens.length;
  final words = <CaptionWord>[];
  for (var i = 0; i < tokens.length; i++) {
    final wStart = start + Duration(microseconds: stepUs * i);
    final wEnd = i == tokens.length - 1
        ? end
        : start + Duration(microseconds: stepUs * (i + 1));
    words.add(CaptionWord(text: tokens[i], start: wStart, end: wEnd));
  }
  return words;
}

/// Parses WebVTT or SRT caption text into normalized [CaptionCue] objects.
List<CaptionCue> parseSubtitleText(String raw) {
  final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
  if (normalized.isEmpty) {
    return const [];
  }

  final blocks = normalized.split(RegExp(r'\n\s*\n'));
  final cues = <CaptionCue>[];
  final timeLineRegex = RegExp(
    r'(\d{1,2}:)?\d{2}:\d{2}[.,]\d{3}\s*-->\s*(\d{1,2}:)?\d{2}:\d{2}[.,]\d{3}',
  );

  for (final block in blocks) {
    final lines = block
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty || lines.first.startsWith('WEBVTT')) {
      continue;
    }

    final timingIdx = lines.indexWhere((line) => timeLineRegex.hasMatch(line));
    if (timingIdx == -1 || timingIdx + 1 >= lines.length) {
      continue;
    }

    final match = timeLineRegex.firstMatch(lines[timingIdx]);
    if (match == null) {
      continue;
    }
    final parts = match.group(0)!.split('-->');
    final start = _parseTimestamp(parts[0].trim());
    final end = _parseTimestamp(parts[1].trim());
    if (start == null || end == null || end <= start) {
      continue;
    }

    final text = lines
        .sublist(timingIdx + 1)
        .join(' ')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) {
      continue;
    }

    cues.add(
      CaptionCue(
        start: start,
        end: end,
        text: text,
        words: interpolateWords(text: text, start: start, end: end),
      ),
    );
  }

  return cues;
}

Duration? _parseTimestamp(String raw) {
  final cleaned = raw.replaceAll(',', '.');
  final colonParts = cleaned.split(':');
  if (colonParts.length < 2 || colonParts.length > 3) {
    return null;
  }

  final hours = colonParts.length == 3 ? int.tryParse(colonParts[0]) : 0;
  final minutes = int.tryParse(
    colonParts.length == 3 ? colonParts[1] : colonParts[0],
  );
  final secParts = colonParts.last.split('.');
  final seconds = int.tryParse(secParts[0]);
  final millis = secParts.length > 1
      ? int.tryParse(secParts[1].padRight(3, '0').substring(0, 3))
      : 0;

  if (hours == null || minutes == null || seconds == null || millis == null) {
    return null;
  }

  return Duration(
    hours: hours,
    minutes: minutes,
    seconds: seconds,
    milliseconds: millis,
  );
}
