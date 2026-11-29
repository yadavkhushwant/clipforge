import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/app_providers.dart';
import '../ingest/ingest_controller.dart';
import '../ingest/media_storage_manager.dart';
import '../render/clip_video_player.dart';
import '../render/trim_render_controller.dart';
import '../settings/studio_defaults_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entitlementResult = ref.watch(entitlementProvider).value;
    final prefs = ref.watch(userPreferencesProvider).value;
    final reelsAsync = ref.watch(savedReelsProvider);
    final theme = Theme.of(context);

    final tierLabel = entitlementResult?.data.tier.toUpperCase() ?? 'FREE';
    final resolutionLabel =
        '${entitlementResult?.data.limits.maxResolution ?? 720}p';
    final reels = reelsAsync.value ?? const <SavedReelInfo>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('ClipForge'),
        actions: [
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
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          label: Text('$tierLabel • $resolutionLabel'),
                        ),
                        const SizedBox(width: 8),
                        if (prefs?.creativeCommonsOnlyDefault == true)
                          const Chip(
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            label: Text('CC Filter On'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Ready to create vertical reels',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'YouTube ingest, local video import, Mode A/B highlights, and 9:16 rendering run on device with mandatory source credit.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const StudioDefaultsSummaryCard(title: 'Default Studio Settings'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.push('/ingest'),
              icon: const Icon(Icons.video_library_outlined),
              label: const Text('Import YouTube Video'),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Trimmed Reels',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh Reels',
                  onPressed: () => ref.invalidate(savedReelsProvider),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (reels.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'No trimmed reels yet. Import a video and render a 9:16 clip to watch it here.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              for (final reel in reels)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.play_circle_outline, size: 32),
                    title: Text(
                      reel.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${(reel.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openReelPreviewDialog(context, ref, reel),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _openReelPreviewDialog(
    BuildContext context,
    WidgetRef ref,
    SavedReelInfo reel,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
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
        actions: [
          TextButton(
            onPressed: () async {
              await ref
                  .read(mediaStorageManagerProvider)
                  .deleteSavedReel(reel.path);
              ref.invalidate(savedReelsProvider);
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
              }
            },
            child: const Text('Delete'),
          ),
          TextButton(
            onPressed: () async {
              try {
                await ref.read(mediaExporterProvider).saveToGallery(reel.path);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Saved to gallery (ClipForge album).'),
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
                }
              }
            },
            child: const Text('Save to Gallery'),
          ),
          FilledButton.tonal(
            onPressed: () async {
              await ref
                  .read(mediaExporterProvider)
                  .shareVideo(reel.path, text: 'Created with ClipForge');
            },
            child: const Text('Share'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
