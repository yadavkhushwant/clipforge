import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/app_providers.dart';
import '../../core/widgets/quota_status_badge.dart';
import '../highlights/highlights_controller.dart';
import '../highlights/mode_b/ai_models_card.dart';
import '../highlights/mode_b/slm_providers.dart';
import '../ingest/ingest_controller.dart';
import '../ingest/media_storage_manager.dart';
import '../render/trim_render_controller.dart';
import '../settings/studio_defaults_sheet.dart';
import 'project_reels_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entitlementResult = ref.watch(entitlementProvider).value;
    final projectsAsync = ref.watch(savedProjectsProvider);
    final theme = Theme.of(context);

    final isPro = entitlementResult?.data.tier == 'pro';
    final tierLabel = entitlementResult?.data.tier.toUpperCase() ?? 'FREE';
    final resolutionLabel =
        '${entitlementResult?.data.limits.maxResolution ?? 720}p';
    final projects = projectsAsync.value ?? const <VideoProjectGroup>[];
    final isLoadingProjects =
        projectsAsync.isLoading && !projectsAsync.hasValue;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ClipForge Studio'),
        actions: [
          const QuotaStatusBadge(),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  colors: [
                    theme.colorScheme.primaryContainer.withValues(alpha: 0.72),
                    theme.colorScheme.surfaceContainerHigh,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.25),
                ),
              ),
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Chip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        avatar: const Icon(Icons.workspace_premium, size: 16),
                        label: Text('$tierLabel • $resolutionLabel'),
                      ),
                      const Chip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        avatar: Icon(Icons.phone_android, size: 16),
                        label: Text('On-Device'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Turn any video into vertical reels',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Preview any YouTube link or phone video, choose Quick Scan or AI Deep Scan, and export 9:16 reels with captions and creator credit.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () async {
                          await ref
                              .read(ingestControllerProvider.notifier)
                              .reset();
                          ref
                              .read(highlightsControllerProvider.notifier)
                              .resetForNewVideo();
                          await ref
                              .read(trimRenderControllerProvider.notifier)
                              .reset();
                          if (context.mounted) {
                            context.push('/ingest');
                          }
                        },
                        icon: const Icon(Icons.add_circle_outline),
                        label: const Text('New Project'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => context.push('/paywall'),
                        icon: const Icon(Icons.workspace_premium_outlined),
                        label: Text(isPro ? 'Pro Plan' : 'Upgrade to Pro'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const _ActiveJobsSection(),
            const SizedBox(height: 14),
            const StudioDefaultsSummaryCard(title: 'Reel Settings'),
            const SizedBox(height: 14),
            const AiModelsCard(),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Your Projects',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (isLoadingProjects)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  IconButton(
                    tooltip: 'Refresh Projects',
                    onPressed: () {
                      ref.invalidate(savedReelsProvider);
                      ref.invalidate(savedProjectsProvider);
                    },
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (isLoadingProjects)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                      SizedBox(width: 12),
                      Text('Loading your projects...'),
                    ],
                  ),
                ),
              )
            else if (projects.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.video_collection_outlined,
                        size: 36,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No projects yet',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tap New Project above to import a video and create your first batch of vertical reels.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              for (final project in projects)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      radius: 22,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Icon(
                        Icons.movie_creation_outlined,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    title: Text(
                      project.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Credit: ${project.channelName} • ${project.reels.length} reel${project.reels.length == 1 ? '' : 's'} • ${(project.totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showProjectReelsSheet(context, ref, project),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _ActiveJobsSection extends ConsumerWidget {
  const _ActiveJobsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlights = ref.watch(highlightsControllerProvider);
    final trim = ref.watch(trimRenderControllerProvider);
    final slm = ref.watch(slmModelDownloadControllerProvider);
    final ingest = ref.watch(ingestControllerProvider);
    final theme = Theme.of(context);

    final cards = <Widget>[];
    final videoTitle = ingest.selectedVideo?.title ?? 'Current Video';

    if (highlights.isBatchRendering || highlights.batchSummaryMessage != null) {
      final isDone = !highlights.isBatchRendering;
      cards.add(
        _DashboardJobCard(
          icon: isDone ? Icons.check_circle_outline : Icons.auto_awesome,
          title: isDone
              ? 'Batch Export Finished • $videoTitle'
              : (highlights.batchCurrentClip > 0
                    ? 'Exporting Reel ${highlights.batchCurrentClip}/${highlights.batchTotalClips}'
                    : 'Preparing ${highlights.batchTotalClips}-Reel Export'),
          subtitle:
              highlights.batchSummaryMessage ?? highlights.batchStageLabel,
          progress: isDone ? 1.0 : highlights.batchCurrentProgress,
          isRunning: highlights.isBatchRendering,
          actionLabel: isDone ? 'View' : 'Open',
          onTap: () => context.push('/highlights'),
        ),
      );
    } else if (highlights.isDetecting) {
      cards.add(
        _DashboardJobCard(
          icon: Icons.manage_search,
          title: 'Scanning Clips • $videoTitle',
          subtitle: highlights.scanStageLabel.isNotEmpty
              ? highlights.scanStageLabel
              : 'Analyzing video highlights...',
          progress: highlights.scanProgress,
          isRunning: true,
          actionLabel: 'Open',
          onTap: () => context.push('/highlights'),
        ),
      );
    }

    if (trim.status == TrimRenderStatus.rendering ||
        trim.status == TrimRenderStatus.reservingQuota ||
        trim.status == TrimRenderStatus.completed) {
      final isRunning =
          trim.status == TrimRenderStatus.rendering ||
          trim.status == TrimRenderStatus.reservingQuota;
      cards.add(
        _DashboardJobCard(
          icon: isRunning
              ? Icons.movie_creation_outlined
              : Icons.check_circle_outline,
          title: isRunning
              ? 'Rendering Reel • $videoTitle'
              : 'Reel Ready • $videoTitle',
          subtitle: trim.stageLabel.isNotEmpty
              ? trim.stageLabel
              : 'Ready to preview & save',
          progress: isRunning ? trim.progress : 1.0,
          isRunning: isRunning,
          actionLabel: isRunning ? 'Open' : 'Preview',
          onTap: () => context.push('/trim-render'),
        ),
      );
    }

    if (slm.isDownloading && slm.progress != null) {
      cards.add(
        _DashboardJobCard(
          icon: Icons.memory,
          title: 'Preparing AI Model',
          subtitle: 'Setting up on-device AI detection...',
          progress: slm.progress!.fraction ?? 0.0,
          isRunning: true,
        ),
      );
    }

    if (cards.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Active Jobs',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            cards[i],
          ],
        ],
      ),
    );
  }
}

class _DashboardJobCard extends StatelessWidget {
  const _DashboardJobCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.isRunning,
    this.actionLabel,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final double progress;
  final bool isRunning;
  final String? actionLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clamped = progress.clamp(0.0, 1.0);
    final pct = (clamped * 100).round();

    return Card(
      color: theme.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.primary.withValues(alpha: 0.4),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isRunning)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  else
                    Icon(icon, size: 20, color: theme.colorScheme.secondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '$pct%',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  if (actionLabel != null && onTap != null) ...[
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: onTap,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(actionLabel!),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(minHeight: 7, value: clamped),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
