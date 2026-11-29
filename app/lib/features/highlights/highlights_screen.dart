import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/highlight_detector.dart';
import '../../core/interfaces/video_renderer.dart';
import '../../core/interfaces/youtube_source.dart';
import '../../core/models/user_preferences.dart';
import '../../core/providers/app_providers.dart';
import '../../core/widgets/pipeline_progress_card.dart';
import '../../core/widgets/quota_status_badge.dart';
import '../ingest/ingest_controller.dart';
import '../render/clip_video_player.dart';
import '../settings/studio_defaults_sheet.dart';
import 'highlights_controller.dart';

class HighlightsScreen extends ConsumerStatefulWidget {
  const HighlightsScreen({super.key});

  @override
  ConsumerState<HighlightsScreen> createState() => _HighlightsScreenState();
}

class _HighlightsScreenState extends ConsumerState<HighlightsScreen> {
  final _hooksController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final notifier = ref.read(highlightsControllerProvider.notifier);
      await notifier.syncWithStudioDefaults(rerun: false);
      _hooksController.text = ref
          .read(highlightsControllerProvider)
          .customHooksRaw;
      await notifier.syncForCurrentVideo();
    });
  }

  @override
  void dispose() {
    _hooksController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(highlightsControllerProvider);
    final ingest = ref.watch(ingestControllerProvider);
    final prefs =
        ref.watch(userPreferencesProvider).value ?? const UserPreferences();
    final slmUnlocked =
        ref.watch(entitlementProvider).value?.data.limits.slmUnlocked ?? false;
    final controller = ref.read(highlightsControllerProvider.notifier);
    final theme = Theme.of(context);
    final busy = state.isDetecting || state.isBatchRendering;
    final canSwitchToQuickMidAi =
        state.isDetecting &&
        !state.isBatchRendering &&
        state.requestedMode == HighlightMode.slm;

    final modeLabel = state.effectiveMode == HighlightMode.slm
        ? 'AI Deep Scan'
        : 'Quick Scan';

    return Scaffold(
      appBar: AppBar(
        title: Text('Suggested Clips • $modeLabel'),
        actions: [
          const QuotaStatusBadge(),
          IconButton(
            tooltip: 'Re-scan video',
            onPressed: busy ? null : () => controller.detectFromCurrentIngest(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ingest.selectedVideo != null)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Icon(
                      Icons.ondemand_video_outlined,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  title: Text(
                    ingest.selectedVideo!.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    'Credit: ${ingest.selectedVideo!.channelName}',
                  ),
                ),
              ),
            const SizedBox(height: 10),
            StudioDefaultsSummaryCard(
              title: 'Reel Settings',
              enabled: !busy,
              onChanged: () => controller.syncWithStudioDefaults(rerun: true),
            ),
            const SizedBox(height: 12),
            SegmentedButton<HighlightMode>(
              segments: [
                const ButtonSegment<HighlightMode>(
                  value: HighlightMode.algorithmic,
                  label: Text('Quick Scan'),
                  icon: Icon(Icons.bolt),
                ),
                ButtonSegment<HighlightMode>(
                  value: HighlightMode.slm,
                  label: Text(
                    slmUnlocked ? 'AI Deep Scan' : 'AI Deep Scan (Pro)',
                  ),
                  icon: Icon(
                    slmUnlocked ? Icons.auto_awesome : Icons.lock_outline,
                  ),
                ),
              ],
              selected: {state.requestedMode},
              onSelectionChanged: (busy && !canSwitchToQuickMidAi)
                  ? null
                  : (selection) {
                      final next = selection.first;
                      if (canSwitchToQuickMidAi && next == HighlightMode.slm) {
                        return;
                      }
                      controller.setMode(next);
                    },
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Clip Length & Focus Topics',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final option in <({String label, int? sec})>[
                          (label: 'Auto', sec: null),
                          (label: '20s', sec: 20),
                          (label: '30s', sec: 30),
                          (label: '40s', sec: 40),
                          (label: '60s', sec: 60),
                        ])
                          ChoiceChip(
                            label: Text(option.label),
                            selected:
                                state.selectedClipLengthSeconds == option.sec,
                            onSelected: busy
                                ? null
                                : (_) => controller.applyCustomOptions(
                                    customHooksRaw: _hooksController.text,
                                    clipLengthSeconds: option.sec,
                                    updateClipLength: true,
                                  ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _hooksController,
                            enabled: !busy,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (value) => controller
                                .applyCustomOptions(customHooksRaw: value),
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Focus topics or keywords (optional)',
                              hintText:
                                  'e.g. tariff, mistake, behind the scenes',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: busy
                              ? null
                              : () => controller.applyCustomOptions(
                                  customHooksRaw: _hooksController.text,
                                ),
                          child: const Text('Apply'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              await controller.applyCustomOptions(
                                customHooksRaw: _hooksController.text,
                              );
                              if (!ref
                                  .read(highlightsControllerProvider)
                                  .hasScannedCurrentVideo) {
                                await controller.detectFromCurrentIngest();
                              }
                            },
                      icon: const Icon(Icons.auto_awesome),
                      label: Text(
                        state.hasScannedCurrentVideo
                            ? 'Scan Again'
                            : 'Find Best Clips',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (state.fallbackNotice != null) ...[
              const SizedBox(height: 12),
              Card(
                color: theme.colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline),
                      const SizedBox(width: 8),
                      Expanded(child: Text(state.fallbackNotice!)),
                      if (!slmUnlocked)
                        TextButton(
                          onPressed: () => context.push('/paywall'),
                          child: const Text('Upgrade'),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            if (state.isDetecting) ...[
              const SizedBox(height: 14),
              PipelineProgressCard(
                title: state.requestedMode == HighlightMode.slm
                    ? 'AI Deep Scan'
                    : 'Quick Scan',
                steps: state.requestedMode == HighlightMode.slm
                    ? const [
                        'Load on-device AI model',
                        'Analyze transcript segments',
                        'Rank top vertical clips',
                      ]
                    : const [
                        'Prepare transcript & comments',
                        'Score hooks & engagement peaks',
                        'Select top vertical clips',
                      ],
                activeStepIndex: state.scanStepIndex,
                progress: state.scanProgress,
                statusDetail: state.scanStageLabel,
                action: canSwitchToQuickMidAi
                    ? OutlinedButton.icon(
                        onPressed: controller.cancelAiAndRunQuickScan,
                        icon: const Icon(Icons.bolt),
                        label: const Text('Switch to Quick Scan'),
                      )
                    : null,
              ),
            ],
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
                      if (state.batchQuotaExceeded) ...[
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
            if (!state.isDetecting &&
                !state.hasScannedCurrentVideo &&
                state.candidates.isEmpty) ...[
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Icon(
                        Icons.tune_outlined,
                        size: 32,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Select Quick Scan or AI Deep Scan above, then tap Find Best Clips.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if (!state.isDetecting && state.candidates.isEmpty) ...[
              const SizedBox(height: 24),
              const Center(
                child: Text(
                  'No clip suggestions found. Make sure captions or video duration finished loading.',
                ),
              ),
            ],
            if (!state.isDetecting && state.candidates.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Suggested Reels (${state.checkedCount}/${state.candidates.length} selected)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: state.isBatchRendering
                        ? null
                        : controller.toggleAllCandidates,
                    icon: Icon(
                      state.allChecked
                          ? Icons.deselect_outlined
                          : Icons.select_all,
                      size: 18,
                    ),
                    label: Text(state.allChecked ? 'Clear' : 'Select All'),
                  ),
                ],
              ),
            ],
            for (var i = 0; i < state.candidates.length; i++)
              _CandidateCard(
                index: i,
                candidate: state.candidates[i],
                captionSnippet: _snippetForWindow(
                  ingest.loadedCaptions?.cues ?? const [],
                  state.candidates[i].start,
                  state.candidates[i].end,
                ),
                checked: state.isCandidateChecked(i),
                busy: state.isBatchRendering,
                onToggleCheck: () => controller.toggleCandidateChecked(i),
                onPreview: () => _showCandidatePreviewDialog(
                  context: context,
                  index: i,
                  candidate: state.candidates[i],
                  videoPath: ingest.downloadedFilePath,
                  previewUrl: ingest.previewUrl,
                  channelName: ingest.selectedVideo?.channelName ?? '',
                  cues: ingest.loadedCaptions?.cues ?? const [],
                  captionsEnabled: prefs.defaultCaptionsEnabled,
                  captionStyle: parseCaptionStyle(prefs.defaultCaptionStyle),
                  checked: state.isCandidateChecked(i),
                  onToggleCheck: () => controller.toggleCandidateChecked(i),
                  onEditInStudio: () {
                    controller.selectCandidate(i);
                    context.push('/trim-render');
                  },
                ),
                onEditInStudio: () {
                  controller.selectCandidate(i);
                  context.push('/trim-render');
                },
              ),
            if (state.isBatchRendering) ...[
              const SizedBox(height: 16),
              PipelineProgressCard(
                title: state.batchCurrentClip > 0
                    ? 'Exporting Reel ${state.batchCurrentClip} of ${state.batchTotalClips}'
                    : 'Preparing ${state.batchTotalClips}-Reel Export',
                steps: const [
                  'Prepare source video',
                  'Verify export pass & captions',
                  'Render vertical 9:16 reels',
                  'Finalize & save to gallery',
                ],
                activeStepIndex: state.batchStepIndex,
                progress: state.batchCurrentProgress,
                statusDetail: state.batchStageLabel,
                action: OutlinedButton.icon(
                  onPressed: controller.cancelBatchRender,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Cancel Batch'),
                ),
              ),
            ],
            if (state.batchSummaryMessage != null) ...[
              const SizedBox(height: 14),
              Card(
                color: theme.colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            color: theme.colorScheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              state.batchSummaryMessage!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (state.batchExportedPaths.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => _showBatchExportPreviewDialog(
                                context,
                                state.batchExportedPaths,
                              ),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Preview Exported Reels'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                await controller.finishAndClearProject();
                                if (context.mounted) {
                                  context.go('/home');
                                }
                              },
                              icon: const Icon(Icons.video_collection_outlined),
                              label: const Text('View in Projects'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (state.candidates.isNotEmpty && !state.isBatchRendering) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: state.checkedCount > 0 && !state.isDetecting
                    ? controller.generateAndExportSelectedReels
                    : null,
                icon: const Icon(Icons.auto_awesome),
                label: Text(
                  'Generate & Export ${state.checkedCount} Reel${state.checkedCount == 1 ? '' : 's'}',
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '1 batch (up to 5 reels) uses 1 daily export',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _snippetForWindow(
    List<CaptionCue> cues,
    Duration start,
    Duration end,
  ) {
    return cues
        .where((c) => c.end > start && c.start < end)
        .map((c) => c.text.trim())
        .where((t) => t.isNotEmpty)
        .take(3)
        .join(' ');
  }

  Future<void> _showCandidatePreviewDialog({
    required BuildContext context,
    required int index,
    required HighlightCandidate candidate,
    required String? videoPath,
    required String? previewUrl,
    required String channelName,
    required List<CaptionCue> cues,
    required bool captionsEnabled,
    required CaptionStyle captionStyle,
    required bool checked,
    required VoidCallback onToggleCheck,
    required VoidCallback onEditInStudio,
  }) async {
    final snippet = _snippetForWindow(cues, candidate.start, candidate.end);
    final hasPlayable =
        (videoPath != null && videoPath.isNotEmpty) ||
        (previewUrl != null && previewUrl.isNotEmpty);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        var currentChecked = checked;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('Preview Reel #${index + 1}'),
            content: SizedBox(
              width: 360,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasPlayable)
                      ClipVideoPlayer(
                        filePath: (videoPath != null && videoPath.isNotEmpty)
                            ? videoPath
                            : null,
                        networkUrl: (videoPath == null || videoPath.isEmpty)
                            ? previewUrl
                            : null,
                        trimStart: candidate.start,
                        trimEnd: candidate.end,
                        maxHeight: 210,
                        autoPlay: true,
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Loading stream preview for this clip...',
                        ),
                      ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${_CandidateCard._fmt(candidate.start)} → ${_CandidateCard._fmt(candidate.end)} (${candidate.duration.inSeconds}s)',
                          ),
                        ),
                        if (channelName.isNotEmpty)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text('Credit: $channelName'),
                          ),
                      ],
                    ),
                    if (captionsEnabled && snippet.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: captionStyle == CaptionStyle.boxedPill
                              ? Colors.black87
                              : theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          snippet,
                          textAlign: captionStyle == CaptionStyle.centeredPop
                              ? TextAlign.center
                              : TextAlign.start,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: captionStyle == CaptionStyle.boxedPill
                                ? Colors.amberAccent
                                : null,
                            fontWeight:
                                captionStyle == CaptionStyle.minimalClean
                                ? FontWeight.normal
                                : FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actionsAlignment: MainAxisAlignment.spaceEvenly,
            actions: [
              ModalActionIconButton(
                tooltip: currentChecked
                    ? 'Included in Batch'
                    : 'Include in Batch',
                icon: currentChecked
                    ? Icons.playlist_add_check
                    : Icons.playlist_add,
                backgroundColor: currentChecked
                    ? theme.colorScheme.secondaryContainer
                    : theme.colorScheme.surfaceContainerHighest,
                foregroundColor: currentChecked
                    ? theme.colorScheme.onSecondaryContainer
                    : theme.colorScheme.onSurfaceVariant,
                onPressed: () {
                  onToggleCheck();
                  setDialogState(() => currentChecked = !currentChecked);
                },
              ),
              ModalActionIconButton(
                tooltip: 'Studio Edit',
                icon: Icons.tune,
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  onEditInStudio();
                },
              ),
              ModalActionIconButton(
                tooltip: 'Close',
                icon: Icons.close,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                foregroundColor: theme.colorScheme.onSurfaceVariant,
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showBatchExportPreviewDialog(
    BuildContext context,
    List<String> paths,
  ) async {
    var activeIdx = 0;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final theme = Theme.of(context);
          return AlertDialog(
            title: Text('Exported Reel ${activeIdx + 1} of ${paths.length}'),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipVideoPlayer(
                    key: ValueKey(paths[activeIdx]),
                    filePath: paths[activeIdx],
                    targetAspectRatio: 9 / 16,
                    maxHeight: 320,
                    autoPlay: true,
                  ),
                  if (paths.length > 1) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (var i = 0; i < paths.length; i++)
                          ChoiceChip(
                            label: Text('#${i + 1}'),
                            selected: activeIdx == i,
                            onSelected: (_) =>
                                setDialogState(() => activeIdx = i),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            actionsAlignment: MainAxisAlignment.end,
            actions: [
              ModalActionIconButton(
                tooltip: 'Close',
                icon: Icons.close,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                foregroundColor: theme.colorScheme.onSurfaceVariant,
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({
    required this.index,
    required this.candidate,
    required this.captionSnippet,
    required this.checked,
    required this.busy,
    required this.onToggleCheck,
    required this.onPreview,
    required this.onEditInStudio,
  });

  final int index;
  final HighlightCandidate candidate;
  final String captionSnippet;
  final bool checked;
  final bool busy;
  final VoidCallback onToggleCheck;
  final VoidCallback onPreview;
  final VoidCallback onEditInStudio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scorePct = (candidate.score * 100).round().clamp(1, 100);
    final reasons = (candidate.reason ?? '')
        .split(RegExp(r'[;|•]+'))
        .map((r) => r.trim())
        .where((r) => r.isNotEmpty)
        .take(3)
        .toList();

    final borderColor = checked
        ? theme.colorScheme.primary.withValues(alpha: 0.45)
        : theme.colorScheme.outlineVariant;

    return Card(
      margin: const EdgeInsets.only(top: 12),
      elevation: checked ? 2 : 0,
      color: checked
          ? theme.colorScheme.surfaceContainerLow
          : theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  value: checked,
                  onChanged: busy ? null : (_) => onToggleCheck(),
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
                    '#${index + 1}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${_fmt(candidate.start)} → ${_fmt(candidate.end)} • ${candidate.duration.inSeconds}s',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.local_fire_department_outlined,
                        size: 14,
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$scorePct%',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      minHeight: 5,
                      value: candidate.score.clamp(0.05, 1.0),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    candidate.title ?? 'Clip #${index + 1}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (captionSnippet.isNotEmpty &&
                      captionSnippet != (candidate.title ?? '')) ...[
                    const SizedBox(height: 4),
                    Text(
                      '"$captionSnippet"',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                  if (reasons.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final r in reasons)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(r, style: theme.textTheme.labelSmall),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: onPreview,
                        icon: const Icon(Icons.play_circle_outline, size: 18),
                        label: const Text('Preview'),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: busy ? null : onEditInStudio,
                        icon: const Icon(Icons.tune, size: 18),
                        label: const Text('Studio Edit'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
