import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/video_renderer.dart';
import '../../core/providers/app_providers.dart';
import '../ingest/ingest_controller.dart';
import '../settings/studio_defaults_sheet.dart';
import 'clip_video_player.dart';
import 'trim_render_controller.dart';

class TrimRenderScreen extends ConsumerWidget {
  const TrimRenderScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(trimRenderControllerProvider);
    final controller = ref.read(trimRenderControllerProvider.notifier);
    final ingest = ref.watch(ingestControllerProvider);
    final targetHeight =
        ref.watch(entitlementProvider).value?.data.limits.maxResolution ?? 720;
    final theme = Theme.of(context);

    final video = ingest.selectedVideo;
    final cues = ingest.loadedCaptions?.cues ?? const [];
    final previewCaptions = cues
        .where((c) => c.end > state.trimStart && c.start < state.trimEnd)
        .map((c) => c.text)
        .take(4)
        .join(' ');

    final maxSec = state.videoDuration.inMilliseconds > 0
        ? state.videoDuration.inMilliseconds / 1000.0
        : 30.0;
    final startSec = (state.trimStart.inMilliseconds / 1000.0).clamp(
      0.0,
      maxSec,
    );
    final endSec = (state.trimEnd.inMilliseconds / 1000.0).clamp(
      startSec,
      maxSec,
    );
    final isBusy =
        state.status == TrimRenderStatus.rendering ||
        state.status == TrimRenderStatus.reservingQuota;
    final isRendering = isBusy;
    final currentLenSec = state.clipDuration.inSeconds;

    return Scaffold(
      appBar: AppBar(title: const Text('Trim & Render Studio')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ingest.downloadedFilePath != null &&
                ingest.downloadedFilePath!.isNotEmpty) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.play_circle_outline,
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Source Trim Preview',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '${currentLenSec}s clip',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipVideoPlayer(
                        filePath: ingest.downloadedFilePath,
                        trimStart: state.trimStart,
                        trimEnd: state.trimEnd,
                        maxHeight: 220,
                        onDurationResolved: controller.updateVideoDuration,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Chip(
                          label: Text('${targetHeight}p • 9:16 Blur Reframe'),
                        ),
                        Chip(
                          avatar: const Icon(Icons.verified_outlined, size: 18),
                          label: Text(
                            'Credit: ${video?.channelName ?? 'Source Channel'} (Locked)',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Manual Trim: ${_fmt(state.trimStart)} → ${_fmt(state.trimEnd)} (${state.clipDuration.inSeconds}s)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    RangeSlider(
                      values: RangeValues(startSec, endSec),
                      min: 0,
                      max: maxSec,
                      onChanged: isRendering
                          ? null
                          : (values) => controller.updateRange(
                              Duration(
                                milliseconds: (values.start * 1000).round(),
                              ),
                              Duration(
                                milliseconds: (values.end * 1000).round(),
                              ),
                            ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: isRendering
                              ? null
                              : () => controller.nudgeStart(
                                  const Duration(milliseconds: -500),
                                ),
                          child: const Text('Start -0.5s'),
                        ),
                        OutlinedButton(
                          onPressed: isRendering
                              ? null
                              : () => controller.nudgeStart(
                                  const Duration(milliseconds: 500),
                                ),
                          child: const Text('Start +0.5s'),
                        ),
                        OutlinedButton(
                          onPressed: isRendering
                              ? null
                              : () => controller.nudgeEnd(
                                  const Duration(milliseconds: -500),
                                ),
                          child: const Text('End -0.5s'),
                        ),
                        OutlinedButton(
                          onPressed: isRendering
                              ? null
                              : () => controller.nudgeEnd(
                                  const Duration(milliseconds: 500),
                                ),
                          child: const Text('End +0.5s'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Quick Length:',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        for (final sec in const [15, 20, 30, 45, 60])
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            label: Text('${sec}s'),
                            selected: currentLenSec == sec,
                            onSelected: isRendering
                                ? null
                                : (_) => controller.setDurationPreset(sec),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            StudioDefaultsSummaryCard(
              title: 'Studio Defaults',
              onChanged: controller.syncStudioDefaults,
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Burned-in Captions',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Channel credit overlay stays enabled in all tiers.',
                      ),
                      value: state.captionsEnabled,
                      onChanged: isRendering
                          ? null
                          : controller.setCaptionsEnabled,
                    ),
                    if (state.captionsEnabled) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final preset
                              in const <({CaptionStyle style, String label})>[
                                (
                                  style: CaptionStyle.classicBold,
                                  label: 'Classic Bold',
                                ),
                                (
                                  style: CaptionStyle.boxedPill,
                                  label: 'Boxed Pill',
                                ),
                                (
                                  style: CaptionStyle.minimalClean,
                                  label: 'Minimal Clean',
                                ),
                                (
                                  style: CaptionStyle.centeredPop,
                                  label: 'Center Pop',
                                ),
                              ])
                            ChoiceChip(
                              label: Text(preset.label),
                              selected: state.captionStyle == preset.style,
                              onSelected: isRendering
                                  ? null
                                  : (_) => controller.setCaptionStyle(
                                      preset.style,
                                    ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: state.captionStyle == CaptionStyle.boxedPill
                              ? Colors.black87
                              : theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          previewCaptions.isNotEmpty
                              ? previewCaptions
                              : 'No captions inside the selected trim range.',
                          textAlign:
                              state.captionStyle == CaptionStyle.centeredPop
                              ? TextAlign.center
                              : TextAlign.start,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: state.captionStyle == CaptionStyle.boxedPill
                                ? Colors.amberAccent
                                : null,
                            fontWeight:
                                state.captionStyle == CaptionStyle.minimalClean
                                ? FontWeight.normal
                                : FontWeight.w700,
                          ),
                        ),
                      ),
                    ] else
                      Text(
                        'Captions disabled for this export (source credit stays burned in).',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (state.errorMessage != null) ...[
              Card(
                color: theme.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                      if (state.quotaExceeded) ...[
                        const SizedBox(height: 8),
                        FilledButton.tonal(
                          onPressed: () => context.push('/paywall'),
                          child: const Text('Upgrade to Pro'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (state.remainingQuota != null) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Renders remaining today: ${state.remainingQuota}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
            if (state.infoMessage != null) ...[
              Card(
                color: theme.colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(state.infoMessage!),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (isRendering) ...[
              LinearProgressIndicator(value: state.progress),
              const SizedBox(height: 8),
              Text('${state.stageLabel} (${(state.progress * 100).round()}%)'),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: controller.cancelRender,
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Cancel Render'),
              ),
            ] else ...[
              FilledButton.icon(
                onPressed: controller.startRender,
                icon: const Icon(Icons.movie_filter_outlined),
                label: Text('Render ${targetHeight}p Reel'),
              ),
            ],
            if (state.status == TrimRenderStatus.completed &&
                state.outputPath != null) ...[
              const SizedBox(height: 16),
              Card(
                color: theme.colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Rendered 9:16 Reel Preview',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Preview the finished reel before saving to gallery or sharing.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ClipVideoPlayer(
                        filePath: state.outputPath,
                        targetAspectRatio: 9 / 16,
                        maxHeight: 340,
                        autoPlay: true,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: controller.saveToGallery,
                      icon: const Icon(Icons.save_alt),
                      label: const Text('Save to Gallery'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: controller.shareOutput,
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    final tenths = ((d.inMilliseconds % 1000) ~/ 100);
    return '$m:$s.$tenths';
  }
}
