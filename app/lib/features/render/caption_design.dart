import 'package:flutter/material.dart';

import '../../core/interfaces/video_renderer.dart';

CaptionStyle parseCaptionStyle(String raw) {
  return CaptionStyle.values.firstWhere(
    (s) => s.name == raw,
    orElse: () => CaptionStyle.classicBold,
  );
}

CaptionColorPreset parseCaptionColor(String raw) {
  return CaptionColorPreset.values.firstWhere(
    (c) => c.name == raw,
    orElse: () => CaptionColorPreset.yellow,
  );
}

CaptionBackgroundPreset parseCaptionBackground(String raw) {
  return CaptionBackgroundPreset.values.firstWhere(
    (b) => b.name == raw,
    orElse: () => CaptionBackgroundPreset.translucent,
  );
}

String captionStyleLabel(CaptionStyle style) {
  return switch (style) {
    CaptionStyle.classicBold => 'Classic Bold',
    CaptionStyle.boxedPill => 'Boxed Pill',
    CaptionStyle.minimalClean => 'Minimal Clean',
    CaptionStyle.centeredPop => 'Center Pop',
  };
}

String captionColorLabel(CaptionColorPreset color) {
  return switch (color) {
    CaptionColorPreset.yellow => 'Gold',
    CaptionColorPreset.white => 'White',
    CaptionColorPreset.cyan => 'Cyan',
    CaptionColorPreset.coral => 'Coral',
    CaptionColorPreset.mint => 'Mint',
  };
}

String captionBackgroundLabel(CaptionBackgroundPreset bg) {
  return switch (bg) {
    CaptionBackgroundPreset.translucent => 'Frosted Dark',
    CaptionBackgroundPreset.solidBlack => 'Solid Dark',
    CaptionBackgroundPreset.violetPill => 'Violet Pill',
    CaptionBackgroundPreset.amberPill => 'Amber Pill',
    CaptionBackgroundPreset.none => 'Outline Only',
  };
}

Color captionTextColor(CaptionColorPreset color) {
  return switch (color) {
    CaptionColorPreset.yellow => const Color(0xFFFFEA00),
    CaptionColorPreset.white => const Color(0xFFFFFFFF),
    CaptionColorPreset.cyan => const Color(0xFF00E5FF),
    CaptionColorPreset.coral => const Color(0xFFFF5C8A),
    CaptionColorPreset.mint => const Color(0xFF4ADE80),
  };
}

Color captionBackgroundColor(CaptionBackgroundPreset bg, CaptionStyle style) {
  return switch (bg) {
    CaptionBackgroundPreset.translucent => Colors.black.withValues(alpha: 0.65),
    CaptionBackgroundPreset.solidBlack => const Color(0xFF0B0B12),
    CaptionBackgroundPreset.violetPill => const Color(0xCC6D388A),
    CaptionBackgroundPreset.amberPill => const Color(0xCCD95C0E),
    CaptionBackgroundPreset.none =>
      style == CaptionStyle.boxedPill
          ? Colors.black.withValues(alpha: 0.72)
          : Colors.transparent,
  };
}

/// Interactive visual preview card displaying how burned-in captions and the
/// non-removable creator credit pill look on a 9:16 vertical reel frame.
class CaptionDesignPreview extends StatelessWidget {
  const CaptionDesignPreview({
    super.key,
    required this.captionsEnabled,
    required this.captionStyle,
    required this.captionColor,
    required this.captionBackground,
    this.sampleText = '',
    this.channelName = '@CreatorChannel',
  });

  final bool captionsEnabled;
  final CaptionStyle captionStyle;
  final CaptionColorPreset captionColor;
  final CaptionBackgroundPreset captionBackground;
  final String sampleText;
  final String channelName;

  @override
  Widget build(BuildContext context) {
    final text = sampleText.trim().isNotEmpty
        ? sampleText.trim()
        : 'Here is the sharpest hook from this clip!';
    final textColor = captionTextColor(captionColor);
    final bgColor = captionBackgroundColor(captionBackground, captionStyle);
    final isCentered =
        captionStyle == CaptionStyle.centeredPop ||
        captionStyle == CaptionStyle.boxedPill;
    final hasBox = bgColor != Colors.transparent;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          colors: [Color(0xFF141418), Color(0xFF09090B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'Caption Preview',
                style: TextStyle(
                  color: Colors.white60,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xCC101018),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(
                  'Credit: $channelName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Center(
            child: captionsEnabled
                ? Container(
                    padding: hasBox
                        ? const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          )
                        : EdgeInsets.zero,
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: isCentered
                          ? TextAlign.center
                          : TextAlign.start,
                      style: TextStyle(
                        color: textColor,
                        fontSize: captionStyle == CaptionStyle.centeredPop
                            ? 16
                            : (captionStyle == CaptionStyle.minimalClean
                                  ? 13
                                  : 14.5),
                        fontWeight: captionStyle == CaptionStyle.minimalClean
                            ? FontWeight.w500
                            : FontWeight.w800,
                        shadows: hasBox
                            ? null
                            : const [
                                Shadow(
                                  color: Colors.black,
                                  blurRadius: 4,
                                  offset: Offset(1, 1),
                                ),
                              ],
                      ),
                    ),
                  )
                : const Text(
                    'Captions hidden (creator credit stays on screen)',
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
