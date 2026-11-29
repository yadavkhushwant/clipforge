import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/quota_status_badge.dart';
import '../../core/widgets/studio_ui.dart';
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
    final studio = StudioThemeColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                gradient: studio.brandGradient,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.movie_filter_rounded,
                size: 16,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 10),
            const Text('ClipForge AI'),
          ],
        ),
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
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  colors: [
                    studio.brandStart.withValues(alpha: 0.16),
                    theme.colorScheme.surface,
                    studio.aiStart.withValues(alpha: 0.14),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: studio.glassBorder),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      StudioStatusPill(
                        label: '$tierLabel • $resolutionLabel',
                        icon: Icons.workspace_premium,
                        gradient: isPro ? studio.brandGradient : null,
                        color: isPro ? null : studio.brandStart,
                      ),
                      StudioStatusPill(
                        label: 'On-Device',
                        icon: Icons.phone_android,
                        color: studio.aiStart,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Turn any video into vertical reels',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Preview any YouTube link or phone video, choose Quick Scan or AI Deep Scan, and export 9:16 reels with captions and creator credit.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      StudioGradientButton(
                        onPressed: () => _onCreateReelsPressed(context, ref),
                        icon: Icons.auto_awesome_rounded,
                        label: 'Create Reels',
                      ),
                      StudioPillButton(
                        onPressed: () => context.push('/paywall'),
                        icon: Icons.workspace_premium_outlined,
                        accentColor: isPro ? studio.success : studio.aiStart,
                        label: isPro ? 'Pro Plan' : 'Upgrade to Pro',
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
                        'Tap Create Reels above to import a YouTube link or phone video and generate your first batch of vertical reels.',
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
                    leading: StudioIconBadge(
                      icon: Icons.movie_creation_outlined,
                      color: studio.brandStart,
                      size: 42,
                      iconSize: 20,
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

enum _CreateReelsAction { cancel, openActive, startNew }

Future<void> _onCreateReelsPressed(BuildContext context, WidgetRef ref) async {
  final highlights = ref.read(highlightsControllerProvider);
  final trim = ref.read(trimRenderControllerProvider);
  final ingest = ref.read(ingestControllerProvider);

  final isTrimRunning =
      trim.status == TrimRenderStatus.rendering ||
      trim.status == TrimRenderStatus.reservingQuota;
  final hasUnexportedClips =
      !highlights.isBatchRendering &&
      highlights.batchSummaryMessage == null &&
      highlights.hasScannedCurrentVideo &&
      highlights.candidates.isNotEmpty &&
      ingest.selectedVideo != null;

  final hasGuardState =
      highlights.isBatchRendering ||
      highlights.isDetecting ||
      isTrimRunning ||
      hasUnexportedClips;

  if (hasGuardState) {
    final String title;
    final String message;
    final String resumeLabel;
    final String discardLabel;
    final String targetRoute;

    if (highlights.isBatchRendering) {
      title = 'Batch Export in Progress';
      message =
          'Reels are currently exporting in the background. Starting a new project will stop the active export.';
      resumeLabel = 'Open Active Job';
      discardLabel = 'Stop & Start New';
      targetRoute = '/highlights';
    } else if (highlights.isDetecting) {
      title = 'Clip Scan in Progress';
      message =
          'Clip detection is currently running in the background. Starting a new project will cancel the scan.';
      resumeLabel = 'Open Active Job';
      discardLabel = 'Stop & Start New';
      targetRoute = '/highlights';
    } else if (isTrimRunning) {
      title = 'Reel Render in Progress';
      message =
          'A reel is currently rendering in the background. Starting a new project will cancel this render.';
      resumeLabel = 'Open Active Job';
      discardLabel = 'Stop & Start New';
      targetRoute = '/trim-render';
    } else {
      title = 'Scanned Clips Ready';
      message =
          'You have ${highlights.candidates.length} suggested clip(s) ready to export. Starting a new project will discard them.';
      resumeLabel = 'View Ready Clips';
      discardLabel = 'Discard & Start New';
      targetRoute = '/highlights';
    }

    final action = await showDialog<_CreateReelsAction>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_CreateReelsAction.cancel),
              child: const Text('Cancel'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_CreateReelsAction.startNew),
              child: Text(discardLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(_CreateReelsAction.openActive),
              child: Text(resumeLabel),
            ),
          ],
        );
      },
    );

    if (action == null || action == _CreateReelsAction.cancel) {
      return;
    }
    if (action == _CreateReelsAction.openActive) {
      if (context.mounted) {
        context.push(targetRoute);
      }
      return;
    }

    if (highlights.isBatchRendering) {
      await ref.read(highlightsControllerProvider.notifier).cancelBatchRender();
    }
    if (highlights.isDetecting) {
      await ref.read(slmDetectorProvider).cancelActiveDetection();
    }
    if (isTrimRunning) {
      await ref.read(trimRenderControllerProvider.notifier).cancelRender();
    }
  }

  await ref.read(ingestControllerProvider.notifier).reset();
  ref.read(highlightsControllerProvider.notifier).resetForNewVideo();
  await ref.read(trimRenderControllerProvider.notifier).reset();
  if (context.mounted) {
    context.push('/ingest');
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
    } else if (highlights.hasScannedCurrentVideo &&
        highlights.candidates.isNotEmpty &&
        ingest.selectedVideo != null) {
      cards.add(
        _DashboardJobCard(
          icon: Icons.check_circle_outline,
          title: '${highlights.candidates.length} Clips Ready • $videoTitle',
          subtitle: 'Scan complete. Tap to review clips & export reels.',
          progress: 1.0,
          isRunning: false,
          actionLabel: 'Export Reels',
          onTap: () => context.push('/highlights'),
        ),
      );
    } else if (highlights.errorMessage != null &&
        ingest.selectedVideo != null) {
      cards.add(
        _DashboardJobCard(
          icon: Icons.error_outline,
          title: 'Scan Paused • $videoTitle',
          subtitle: highlights.errorMessage!,
          progress: 0.0,
          isRunning: false,
          actionLabel: 'Retry',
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
    final studio = StudioThemeColors.of(context);
    final clamped = progress.clamp(0.0, 1.0);
    final pct = (clamped * 100).round();
    final accent = isRunning ? studio.aiStart : studio.success;

    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: accent.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isRunning)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: accent,
                      ),
                    )
                  else
                    Icon(icon, size: 20, color: accent),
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
                  StudioStatusPill(label: '$pct%', color: accent),
                  if (actionLabel != null && onTap != null) ...[
                    const SizedBox(width: 8),
                    StudioPillButton(
                      onPressed: onTap,
                      compact: true,
                      accentColor: accent,
                      label: actionLabel!,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              StudioGradientProgressBar(
                value: clamped,
                height: 7,
                useAiGradient: isRunning,
              ),
              const SizedBox(height: 8),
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
