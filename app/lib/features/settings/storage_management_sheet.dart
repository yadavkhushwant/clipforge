import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/studio_ui.dart';
import '../ingest/ingest_controller.dart';
import '../ingest/media_storage_manager.dart';
import '../render/trim_render_controller.dart';

/// Compact summary card inside Settings showing cached source video and
/// exported reel storage usage with a **Manage Storage** button.
class StorageManagementCard extends ConsumerWidget {
  const StorageManagementCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sourcesAsync = ref.watch(cachedSourcesProvider);
    final reelsAsync = ref.watch(savedReelsProvider);
    final sources = sourcesAsync.value ?? const <CachedSourceInfo>[];
    final reels = reelsAsync.value ?? const <SavedReelInfo>[];
    final isLoading =
        (sourcesAsync.isLoading || reelsAsync.isLoading) &&
        !sourcesAsync.hasValue &&
        !reelsAsync.hasValue;
    final theme = Theme.of(context);

    final sourceBytes = sources.fold<int>(0, (s, item) => s + item.sizeBytes);
    final reelBytes = reels.fold<int>(0, (s, item) => s + item.sizeBytes);
    final totalBytes = sourceBytes + reelBytes;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.storage_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Storage Management',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (isLoading)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Chip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text(formatStorageBytes(totalBytes)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Source cache: ${sources.length} video(s) • ${formatStorageBytes(sourceBytes)}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 2),
            Text(
              'Exported reels: ${reels.length} reel(s) • ${formatStorageBytes(reelBytes)}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: () {
                ref.invalidate(cachedSourcesProvider);
                ref.invalidate(savedReelsProvider);
                ref.invalidate(savedProjectsProvider);
                showStorageManagementSheet(context);
              },
              icon: const Icon(Icons.cleaning_services_outlined),
              label: const Text('Manage Storage'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a modal bottom sheet listing detailed storage breakdowns and delete
/// controls for cached source videos and exported reels.
Future<void> showStorageManagementSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => const _StorageManagementSheetBody(),
  );
}

class _StorageManagementSheetBody extends ConsumerWidget {
  const _StorageManagementSheetBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sourcesAsync = ref.watch(cachedSourcesProvider);
    final reelsAsync = ref.watch(savedReelsProvider);
    final projectsAsync = ref.watch(savedProjectsProvider);
    final theme = Theme.of(context);

    final sources = sourcesAsync.value ?? const <CachedSourceInfo>[];
    final reels = reelsAsync.value ?? const <SavedReelInfo>[];
    final projects = projectsAsync.value ?? const <VideoProjectGroup>[];
    final projectById = {for (final p in projects) p.videoId: p};

    final sourceBytes = sources.fold<int>(0, (s, item) => s + item.sizeBytes);
    final reelBytes = reels.fold<int>(0, (s, item) => s + item.sizeBytes);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Storage Management',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Total used: ${formatStorageBytes(sourceBytes + reelBytes)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh Storage',
                  onPressed: () {
                    ref.invalidate(cachedSourcesProvider);
                    ref.invalidate(savedReelsProvider);
                    ref.invalidate(savedProjectsProvider);
                  },
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionHeader(
              title: 'Cached Source Videos (${sources.length})',
              subtitle: formatStorageBytes(sourceBytes),
              actionLabel: sources.isEmpty ? null : 'Clear Cache',
              onAction: sources.isEmpty
                  ? null
                  : () => _clearAllSources(context, ref),
            ),
            const SizedBox(height: 8),
            if (sources.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('No cached source videos on your phone.'),
                ),
              )
            else
              for (final src in sources)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: src.isPartial
                          ? theme.colorScheme.secondaryContainer
                          : theme.colorScheme.primaryContainer,
                      child: Icon(
                        src.isPartial
                            ? Icons.downloading_outlined
                            : Icons.video_file_outlined,
                      ),
                    ),
                    title: Text(
                      src.title.isNotEmpty
                          ? src.title
                          : 'Source (${src.videoId.isNotEmpty ? src.videoId : src.fileName})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '${src.fileName.isNotEmpty ? src.fileName : src.path} • ${formatStorageBytes(src.sizeBytes)} • ${src.isPartial ? 'Partial' : 'Ready'} • ${_formatTimestamp(src.modifiedAt)}'
                      '${src.channelName.isNotEmpty ? '\nCredit: ${src.channelName}' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete cached video',
                      onPressed: () => _deleteSingleSource(context, ref, src),
                      icon: Icon(
                        Icons.delete_outline,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 18),
            _SectionHeader(
              title: 'Exported Reels (${reels.length})',
              subtitle: formatStorageBytes(reelBytes),
              actionLabel: reels.isEmpty ? null : 'Delete All',
              onAction: reels.isEmpty
                  ? null
                  : () => _deleteAllReels(context, ref),
            ),
            const SizedBox(height: 8),
            if (reels.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('No exported reels saved on your phone yet.'),
                ),
              )
            else
              for (final reel in reels) ...[
                _ReelStorageTile(
                  reel: reel,
                  project:
                      projectById[reel.videoId.isNotEmpty
                          ? reel.videoId
                          : extractVideoIdFromReelName(reel.name)],
                  onDelete: () => _deleteSingleReel(context, ref, reel),
                ),
              ],
          ],
        );
      },
    );
  }

  Future<void> _deleteSingleSource(
    BuildContext context,
    WidgetRef ref,
    CachedSourceInfo src,
  ) async {
    final confirmed = await showDeleteConfirmDialog(
      context,
      title: 'Delete Cached Video?',
      message:
          'Remove "${src.title}" (${formatStorageBytes(src.sizeBytes)}) from device cache?',
    );
    if (!confirmed) {
      return;
    }
    await ref
        .read(mediaStorageManagerProvider)
        .deleteCachedSourceFile(src.path);
    ref
        .read(ingestControllerProvider.notifier)
        .clearCachedDownloadStateIfDeleted(src.path);
    ref.invalidate(cachedSourcesProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Removed cached video (${formatStorageBytes(src.sizeBytes)} freed).',
          ),
        ),
      );
    }
  }

  Future<void> _clearAllSources(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDeleteConfirmDialog(
      context,
      title: 'Clear All Cached Videos?',
      message:
          'Remove every cached source video from ClipForge AI offline storage?',
      confirmLabel: 'Clear All',
    );
    if (!confirmed) {
      return;
    }
    final dir = await ref.read(ingestDirectoryResolverProvider)();
    final count = await ref
        .read(mediaStorageManagerProvider)
        .clearAllCachedSources(mediaDir: dir);
    ref.read(ingestControllerProvider.notifier).clearAllCachedDownloadState();
    ref.invalidate(cachedSourcesProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cleared $count cached source file(s).')),
      );
    }
  }

  Future<void> _deleteSingleReel(
    BuildContext context,
    WidgetRef ref,
    SavedReelInfo reel,
  ) async {
    final confirmed = await showDeleteConfirmDialog(
      context,
      title: 'Delete Reel?',
      message:
          'Delete "${reel.name}" (${formatStorageBytes(reel.sizeBytes)}) from ClipForge AI app storage?',
    );
    if (!confirmed) {
      return;
    }
    await ref.read(mediaStorageManagerProvider).deleteSavedReel(reel.path);
    ref.invalidate(savedReelsProvider);
    ref.invalidate(savedProjectsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Deleted ${reel.name} (${formatStorageBytes(reel.sizeBytes)} freed).',
          ),
        ),
      );
    }
  }

  Future<void> _deleteAllReels(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDeleteConfirmDialog(
      context,
      title: 'Delete All Exported Reels?',
      message:
          'This removes every rendered reel from ClipForge AI app storage. Any reels you already saved to your phone gallery will stay there.',
      confirmLabel: 'Delete All',
    );
    if (!confirmed) {
      return;
    }
    final dir = await ref.read(ingestDirectoryResolverProvider)();
    final count = await ref
        .read(mediaStorageManagerProvider)
        .deleteAllSavedReels(mediaDir: dir);
    ref.invalidate(savedReelsProvider);
    ref.invalidate(savedProjectsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted $count exported reel(s).')),
      );
    }
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton.icon(
            onPressed: onAction,
            icon: Icon(
              Icons.delete_sweep_outlined,
              size: 18,
              color: theme.colorScheme.error,
            ),
            label: Text(
              actionLabel!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}

class _ReelStorageTile extends StatelessWidget {
  const _ReelStorageTile({
    required this.reel,
    required this.project,
    required this.onDelete,
  });

  final SavedReelInfo reel;
  final VideoProjectGroup? project;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = (project?.title.isNotEmpty == true)
        ? project!.title
        : reel.name;
    final credit = (project?.channelName.isNotEmpty == true)
        ? 'Credit: ${project!.channelName} • '
        : '';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.secondaryContainer,
          child: Icon(
            Icons.movie_outlined,
            color: theme.colorScheme.onSecondaryContainer,
          ),
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          '${reel.name}\n$credit${formatStorageBytes(reel.sizeBytes)} • ${_formatTimestamp(reel.modifiedAt)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton(
          tooltip: 'Delete reel',
          onPressed: onDelete,
          icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
        ),
      ),
    );
  }
}

String formatStorageBytes(int bytes) {
  if (bytes <= 0) {
    return '0 MB';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _formatTimestamp(DateTime dt) {
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}
