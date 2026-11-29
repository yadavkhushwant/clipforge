import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/pipeline_progress_card.dart';
import '../../core/widgets/studio_ui.dart';
import '../ingest/ingest_controller.dart';
import '../ingest/media_storage_manager.dart';
import '../render/clip_video_player.dart';
import '../render/trim_render_controller.dart';

/// Opens a modal bottom sheet displaying every rendered 9:16 reel grouped under
/// a single imported source video ([VideoProjectGroup]).
Future<void> showProjectReelsSheet(
  BuildContext context,
  WidgetRef ref,
  VideoProjectGroup project,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _ProjectReelsSheetBody(initialProject: project),
  );
}

class _ProjectReelsSheetBody extends ConsumerWidget {
  const _ProjectReelsSheetBody({required this.initialProject});

  final VideoProjectGroup initialProject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final projectsAsync = ref.watch(savedProjectsProvider);
    final projects = projectsAsync.value ?? const <VideoProjectGroup>[];
    final activeProject = projects
        .where((p) => p.videoId == initialProject.videoId)
        .cast<VideoProjectGroup?>()
        .firstWhere((_) => true, orElse: () => null);

    final project = activeProject ?? initialProject;
    final reels =
        activeProject?.reels ??
        (projectsAsync.hasValue
            ? const <SavedReelInfo>[]
            : initialProject.reels);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      builder: (context, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          project.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Credit: ${project.channelName} • ${reels.length} reel${reels.length == 1 ? '' : 's'}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Delete Project',
                    onPressed: () =>
                        _confirmDeleteProject(context, ref, project),
                    icon: Icon(
                      Icons.delete_outline,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 8),
              Expanded(
                child: reels.isEmpty
                    ? Center(
                        child: Text(
                          'No reels left in this project.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollController,
                        itemCount: reels.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final reel = reels[index];
                          final sizeMb = (reel.sizeBytes / (1024 * 1024))
                              .toStringAsFixed(1);
                          return Card(
                            child: ListTile(
                              onTap: () => _openReelPlayer(context, ref, reel),
                              leading: CircleAvatar(
                                backgroundColor:
                                    theme.colorScheme.primaryContainer,
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                              title: Text(
                                'Reel #${index + 1}',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${reel.name} • $sizeMb MB',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Save to Gallery',
                                    onPressed: () =>
                                        _saveReel(context, ref, reel),
                                    icon: const Icon(Icons.save_alt, size: 20),
                                  ),
                                  IconButton(
                                    tooltip: 'Share',
                                    onPressed: () => ref
                                        .read(mediaExporterProvider)
                                        .shareVideo(
                                          reel.path,
                                          text: 'Created with ClipForge AI',
                                        ),
                                    icon: const Icon(
                                      Icons.share_outlined,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _saveReel(
    BuildContext context,
    WidgetRef ref,
    SavedReelInfo reel,
  ) async {
    try {
      await ref.read(mediaExporterProvider).saveToGallery(reel.path);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved to your photo gallery.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save reel: $e')));
      }
    }
  }

  Future<void> _confirmDeleteProject(
    BuildContext context,
    WidgetRef ref,
    VideoProjectGroup project,
  ) async {
    final confirmed = await showDeleteConfirmDialog(
      context,
      title: 'Delete Project?',
      message:
          'This will remove all ${project.reels.length} exported reel(s) for "${project.title}".',
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    final mediaDir = await ref.read(ingestDirectoryResolverProvider)();
    await ref
        .read(mediaStorageManagerProvider)
        .deleteProject(mediaDir: mediaDir, videoId: project.videoId);
    ref.invalidate(savedReelsProvider);
    ref.invalidate(savedProjectsProvider);
    if (context.mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openReelPlayer(
    BuildContext context,
    WidgetRef ref,
    SavedReelInfo reel,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: Text(reel.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: ClipVideoPlayer(
                filePath: reel.path,
                targetAspectRatio: 9 / 16,
                maxHeight: 340,
                autoPlay: true,
              ),
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceEvenly,
          actions: [
            ModalActionIconButton(
              tooltip: 'Save to Gallery',
              icon: Icons.save_alt,
              backgroundColor: theme.colorScheme.secondaryContainer,
              foregroundColor: theme.colorScheme.onSecondaryContainer,
              onPressed: () => _saveReel(context, ref, reel),
            ),
            ModalActionIconButton(
              tooltip: 'Share',
              icon: Icons.share_outlined,
              backgroundColor: theme.colorScheme.primaryContainer,
              foregroundColor: theme.colorScheme.onPrimaryContainer,
              onPressed: () async {
                await ref
                    .read(mediaExporterProvider)
                    .shareVideo(reel.path, text: 'Created with ClipForge AI');
              },
            ),
            ModalActionIconButton(
              tooltip: 'Delete',
              icon: Icons.delete_outline,
              backgroundColor: theme.colorScheme.errorContainer,
              foregroundColor: theme.colorScheme.onErrorContainer,
              onPressed: () async {
                final confirmed = await showDeleteConfirmDialog(
                  dialogContext,
                  title: 'Delete Reel?',
                  message:
                      'Delete "${reel.name}" from ClipForge AI app storage? Any copy saved to your phone gallery will stay there.',
                );
                if (!confirmed) {
                  return;
                }
                await ref
                    .read(mediaStorageManagerProvider)
                    .deleteSavedReel(reel.path);
                ref.invalidate(savedReelsProvider);
                ref.invalidate(savedProjectsProvider);
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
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
        );
      },
    );
  }
}
