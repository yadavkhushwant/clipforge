import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/video_renderer.dart';
import '../../core/providers/app_providers.dart';
import '../../core/widgets/quota_status_badge.dart';
import '../ingest/ingest_controller.dart';
import '../settings/studio_defaults_sheet.dart';
import 'clip_video_player.dart';
import 'trim_render_controller.dart';

enum _EditorTab { trim, captions, presets }

class TrimRenderScreen extends ConsumerStatefulWidget {
  const TrimRenderScreen({super.key});

  @override
  ConsumerState<TrimRenderScreen> createState() => _TrimRenderScreenState();
}

class _TrimRenderScreenState extends ConsumerState<TrimRenderScreen> {
  _EditorTab _activeTab = _EditorTab.trim;
  bool _showRenderedOnStage = true;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trimRenderControllerProvider);
    final controller = ref.read(trimRenderControllerProvider.notifier);
    final ingest = ref.watch(ingestControllerProvider);
    final targetHeight =
        ref.watch(entitlementProvider).value?.data.limits.maxResolution ?? 720;
    final theme = Theme.of(context);

    final video = ingest.selectedVideo;
    final channelName = video?.channelName ?? 'Source Channel';
    final cues = ingest.loadedCaptions?.cues ?? const [];
    final previewCaptions = cues
        .where((c) => c.end > state.trimStart && c.start < state.trimEnd)
        .map((c) => c.text.trim())
        .where((t) => t.isNotEmpty)
        .take(3)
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
    final isRendering =
        state.status == TrimRenderStatus.rendering ||
        state.status == TrimRenderStatus.reservingQuota;
    final hasRenderedOutput =
        state.status == TrimRenderStatus.completed && state.outputPath != null;
    final playingRenderedStage = hasRenderedOutput && _showRenderedOnStage;
    final currentLenSec = state.clipDuration.inSeconds;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reel Studio'),
        actions: [
          const QuotaStatusBadge(),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Chip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                label: Text('${targetHeight}p • 9:16'),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StudioStageViewport(
                    sourceFilePath: ingest.downloadedFilePath,
                    renderedFilePath: state.outputPath,
                    showRendered: playingRenderedStage,
                    hasRenderedOutput: hasRenderedOutput,
                    trimStart: state.trimStart,
                    trimEnd: state.trimEnd,
                    channelName: channelName,
                    captionsEnabled: state.captionsEnabled,
                    captionStyle: state.captionStyle,
                    captionColor: state.captionColor,
                    captionBackground: state.captionBackground,
                    captionPreviewText: previewCaptions,
                    onDurationResolved: controller.updateVideoDuration,
                    onToggleStageMode: hasRenderedOutput
                        ? () => setState(
                            () => _showRenderedOnStage = !_showRenderedOnStage,
                          )
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.view_timeline_outlined,
                                size: 18,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${_fmt(state.trimStart)} → ${_fmt(state.trimEnd)}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${currentLenSec}s clip',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _TimelineTrimBar(
                            totalDuration: Duration(
                              milliseconds: (maxSec * 1000).round(),
                            ),
                            trimStart: Duration(
                              milliseconds: (startSec * 1000).round(),
                            ),
                            trimEnd: Duration(
                              milliseconds: (endSec * 1000).round(),
                            ),
                            enabled: !isRendering,
                            onChanged: controller.updateRange,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Duration:',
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
                                      : (_) =>
                                            controller.setDurationPreset(sec),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<_EditorTab>(
                    segments: const [
                      ButtonSegment<_EditorTab>(
                        value: _EditorTab.trim,
                        icon: Icon(Icons.content_cut, size: 18),
                        label: Text('Trim'),
                      ),
                      ButtonSegment<_EditorTab>(
                        value: _EditorTab.captions,
                        icon: Icon(Icons.subtitles_outlined, size: 18),
                        label: Text('Captions'),
                      ),
                      ButtonSegment<_EditorTab>(
                        value: _EditorTab.presets,
                        icon: Icon(Icons.tune, size: 18),
                        label: Text('Presets'),
                      ),
                    ],
                    selected: {_activeTab},
                    onSelectionChanged: (sel) =>
                        setState(() => _activeTab = sel.first),
                  ),
                  const SizedBox(height: 10),
                  if (_activeTab == _EditorTab.trim)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Fine-Tune Cut Points',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            RangeSlider(
                              values: RangeValues(startSec, endSec),
                              min: 0,
                              max: maxSec,
                              onChanged: isRendering
                                  ? null
                                  : (values) => controller.updateRange(
                                      Duration(
                                        milliseconds: (values.start * 1000)
                                            .round(),
                                      ),
                                      Duration(
                                        milliseconds: (values.end * 1000)
                                            .round(),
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
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(
                                    Icons.verified_outlined,
                                    size: 16,
                                  ),
                                  label: Text('Credit: $channelName (Locked)'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (_activeTab == _EditorTab.captions)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                'On-Screen Captions',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: const Text(
                                'Creator credit remains visible in every plan.',
                              ),
                              value: state.captionsEnabled,
                              onChanged: isRendering
                                  ? null
                                  : controller.setCaptionsEnabled,
                            ),
                            if (state.captionsEnabled) ...[
                              const SizedBox(height: 6),
                              CaptionDesignPreview(
                                captionsEnabled: state.captionsEnabled,
                                captionStyle: state.captionStyle,
                                captionColor: state.captionColor,
                                captionBackground: state.captionBackground,
                                sampleText: previewCaptions,
                                channelName: channelName,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Style Layout',
                                style: theme.textTheme.labelLarge,
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  for (final style in CaptionStyle.values)
                                    ChoiceChip(
                                      label: Text(captionStyleLabel(style)),
                                      selected: state.captionStyle == style,
                                      onSelected: isRendering
                                          ? null
                                          : (_) => controller.setCaptionStyle(
                                              style,
                                            ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Text Color',
                                style: theme.textTheme.labelLarge,
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  for (final color in CaptionColorPreset.values)
                                    ChoiceChip(
                                      avatar: CircleAvatar(
                                        radius: 8,
                                        backgroundColor: captionTextColor(
                                          color,
                                        ),
                                      ),
                                      label: Text(captionColorLabel(color)),
                                      selected: state.captionColor == color,
                                      onSelected: isRendering
                                          ? null
                                          : (_) => controller.setCaptionColor(
                                              color,
                                            ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Background',
                                style: theme.textTheme.labelLarge,
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  for (final bg
                                      in CaptionBackgroundPreset.values)
                                    ChoiceChip(
                                      label: Text(captionBackgroundLabel(bg)),
                                      selected: state.captionBackground == bg,
                                      onSelected: isRendering
                                          ? null
                                          : (_) => controller
                                                .setCaptionBackground(bg),
                                    ),
                                ],
                              ),
                            ] else
                              Text(
                                'Captions are hidden for this export (source credit still stays on screen).',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    )
                  else
                    StudioDefaultsSummaryCard(
                      title: 'Reel Presets',
                      enabled: !isRendering,
                      onChanged: controller.syncStudioDefaults,
                    ),
                  if (state.errorMessage != null) ...[
                    const SizedBox(height: 12),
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
                  ],
                  if (state.infoMessage != null) ...[
                    const SizedBox(height: 12),
                    Card(
                      color: theme.colorScheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(state.infoMessage!),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.remainingQuota != null && !isRendering)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'Daily exports remaining: ${state.remainingQuota}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (isRendering) ...[
                LinearProgressIndicator(value: state.progress),
                const SizedBox(height: 6),
                Text(
                  '${state.stageLabel} (${(state.progress * 100).round()}%)',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: controller.cancelRender,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Cancel Render'),
                ),
              ] else if (hasRenderedOutput) ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: controller.saveToGallery,
                        icon: const Icon(Icons.save_alt),
                        label: const Text('Save to Gallery'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: controller.shareOutput,
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('Share'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: controller.startRender,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text('Render ${targetHeight}p Reel Again'),
                ),
              ] else
                FilledButton.icon(
                  onPressed: controller.startRender,
                  icon: const Icon(Icons.movie_filter_outlined),
                  label: Text('Render ${targetHeight}p Reel'),
                ),
            ],
          ),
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

class _StudioStageViewport extends StatelessWidget {
  const _StudioStageViewport({
    required this.sourceFilePath,
    required this.renderedFilePath,
    required this.showRendered,
    required this.hasRenderedOutput,
    required this.trimStart,
    required this.trimEnd,
    required this.channelName,
    required this.captionsEnabled,
    required this.captionStyle,
    required this.captionColor,
    required this.captionBackground,
    required this.captionPreviewText,
    required this.onDurationResolved,
    this.onToggleStageMode,
  });

  final String? sourceFilePath;
  final String? renderedFilePath;
  final bool showRendered;
  final bool hasRenderedOutput;
  final Duration trimStart;
  final Duration trimEnd;
  final String channelName;
  final bool captionsEnabled;
  final CaptionStyle captionStyle;
  final CaptionColorPreset captionColor;
  final CaptionBackgroundPreset captionBackground;
  final String captionPreviewText;
  final ValueChanged<Duration> onDurationResolved;
  final VoidCallback? onToggleStageMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeFile = showRendered ? renderedFilePath : sourceFilePath;
    final hasFile = activeFile != null && activeFile.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: showRendered
                      ? theme.colorScheme.secondary.withValues(alpha: 0.22)
                      : Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  showRendered
                      ? 'Rendered 9:16 Reel Preview'
                      : '9:16 Studio Stage',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              if (hasRenderedOutput && onToggleStageMode != null)
                TextButton(
                  onPressed: onToggleStageMode,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(showRendered ? 'View Edit' : 'View Final MP4'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 240,
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF14121D),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.45),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasFile)
                        ClipVideoPlayer(
                          key: ValueKey(
                            showRendered
                                ? 'out:$activeFile'
                                : 'src:$activeFile',
                          ),
                          filePath: activeFile,
                          trimStart: showRendered ? null : trimStart,
                          trimEnd: showRendered ? null : trimEnd,
                          targetAspectRatio: 9 / 16,
                          maxHeight: 240,
                          autoPlay: showRendered,
                          onDurationResolved: showRendered
                              ? null
                              : onDurationResolved,
                        )
                      else
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.movie_creation_outlined,
                                size: 32,
                                color: Colors.white.withValues(alpha: 0.65),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '9:16 Stage',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (!showRendered)
                        IgnorePointer(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (captionsEnabled &&
                                      captionPreviewText.isNotEmpty) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: captionBackgroundColor(
                                          captionBackground,
                                          captionStyle,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        captionPreviewText,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: captionTextColor(captionColor),
                                          fontSize: 10,
                                          fontWeight:
                                              captionStyle ==
                                                  CaptionStyle.minimalClean
                                              ? FontWeight.normal
                                              : FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                  ],
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 3,
                                    ),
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
                                        fontSize: 9,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineTrimBar extends StatelessWidget {
  const _TimelineTrimBar({
    required this.totalDuration,
    required this.trimStart,
    required this.trimEnd,
    required this.enabled,
    required this.onChanged,
  });

  final Duration totalDuration;
  final Duration trimStart;
  final Duration trimEnd;
  final bool enabled;
  final void Function(Duration start, Duration end) onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalMs = totalDuration.inMilliseconds <= 0
        ? 30000.0
        : totalDuration.inMilliseconds.toDouble();
    final startFrac = (trimStart.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final endFrac = (trimEnd.inMilliseconds / totalMs).clamp(startFrac, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(80.0, double.infinity);
        const handleWidth = 24.0;
        final trackWidth = (width - handleWidth * 2).clamp(40.0, width);
        final leftPx = startFrac * trackWidth;
        final rightPx = handleWidth + endFrac * trackWidth;
        final selectedWidth = (rightPx - leftPx).clamp(handleWidth * 2, width);

        void dragStart(double dx) {
          if (!enabled) return;
          final deltaMs = ((dx / trackWidth) * totalMs).round();
          final minEndMs = (trimEnd.inMilliseconds - 1000).clamp(
            0,
            totalMs.round(),
          );
          final nextStartMs = (trimStart.inMilliseconds + deltaMs).clamp(
            0,
            minEndMs,
          );
          onChanged(Duration(milliseconds: nextStartMs), trimEnd);
        }

        void dragEnd(double dx) {
          if (!enabled) return;
          final deltaMs = ((dx / trackWidth) * totalMs).round();
          final minAllowedEnd = (trimStart.inMilliseconds + 1000).clamp(
            0,
            totalMs.round(),
          );
          final nextEndMs = (trimEnd.inMilliseconds + deltaMs).clamp(
            minAllowedEnd,
            totalMs.round(),
          );
          onChanged(trimStart, Duration(milliseconds: nextEndMs));
        }

        return SizedBox(
          height: 52,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              // Base tick-marked filmstrip track
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: CustomPaint(
                      painter: _TimelineTrackPainter(
                        trackColor: theme.colorScheme.surfaceContainerHighest,
                        tickColor: theme.colorScheme.onSurfaceVariant
                            .withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                ),
              ),
              // Selected clip window bar
              Positioned(
                left: leftPx,
                width: selectedWidth,
                top: 2,
                bottom: 2,
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: theme.colorScheme.primary,
                      width: 2,
                    ),
                  ),
                ),
              ),
              // Left draggable trim handle
              Positioned(
                left: leftPx,
                top: 2,
                bottom: 2,
                width: handleWidth,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (d) => dragStart(d.delta.dx),
                  child: Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(8),
                      ),
                    ),
                    child: Icon(
                      Icons.chevron_left,
                      size: 16,
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
              // Right draggable trim handle
              Positioned(
                left: (leftPx + selectedWidth - handleWidth).clamp(
                  leftPx + handleWidth,
                  width - handleWidth,
                ),
                top: 2,
                bottom: 2,
                width: handleWidth,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (d) => dragEnd(d.delta.dx),
                  child: Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(8),
                      ),
                    ),
                    child: Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TimelineTrackPainter extends CustomPainter {
  const _TimelineTrackPainter({
    required this.trackColor,
    required this.tickColor,
  });

  final Color trackColor;
  final Color tickColor;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = trackColor;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final tickPaint = Paint()
      ..color = tickColor
      ..strokeWidth = 1.5;

    const count = 24;
    final step = size.width / count;
    for (var i = 1; i < count; i++) {
      final x = step * i;
      final tall = i % 4 == 0;
      final h = tall ? size.height * 0.52 : size.height * 0.28;
      final top = (size.height - h) / 2;
      canvas.drawLine(Offset(x, top), Offset(x, top + h), tickPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineTrackPainter oldDelegate) =>
      oldDelegate.trackColor != trackColor ||
      oldDelegate.tickColor != tickColor;
}
