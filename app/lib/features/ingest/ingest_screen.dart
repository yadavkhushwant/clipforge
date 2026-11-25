import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/youtube_source.dart';
import 'ingest_controller.dart';

class IngestScreen extends ConsumerStatefulWidget {
  const IngestScreen({super.key});

  @override
  ConsumerState<IngestScreen> createState() => _IngestScreenState();
}

class _IngestScreenState extends ConsumerState<IngestScreen> {
  final _queryController = TextEditingController();

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ingestControllerProvider);
    final controller = ref.read(ingestControllerProvider.notifier);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Import YouTube Video')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _queryController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: controller.submitQueryOrUrl,
                  decoration: const InputDecoration(
                    labelText: 'YouTube URL or search query',
                    hintText: 'https://youtube.com/watch?v=... or topic',
                    prefixIcon: Icon(Icons.link),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Load or Search',
                onPressed: state.isLoading
                    ? null
                    : () => controller.submitQueryOrUrl(_queryController.text),
                icon: const Icon(Icons.search),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('Creative Commons only'),
                selected: state.creativeCommonsOnly,
                onSelected: controller.toggleCreativeCommons,
              ),
            ],
          ),
          if (state.isLoading) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
          if (state.errorMessage != null) ...[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (state.searchResults.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Search Results', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final video in state.searchResults)
              Card(
                child: ListTile(
                  title: Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${video.channelName} • ${_formatDuration(video.duration)}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => controller.loadVideo(video.videoId),
                ),
              ),
          ],
          if (state.selectedVideo != null) ...[
            const SizedBox(height: 16),
            _SelectedVideoCard(
              video: state.selectedVideo!,
              state: state,
              onSelectTrack: controller.selectCaptionTrack,
              onDownloadOrResume: controller.startOrResumeDownload,
              onPause: controller.pauseDownload,
            ),
          ],
        ],
      ),
    );
  }

  static String _formatDuration(Duration d) {
    final mins = d.inMinutes;
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}

class _SelectedVideoCard extends StatelessWidget {
  const _SelectedVideoCard({
    required this.video,
    required this.state,
    required this.onSelectTrack,
    required this.onDownloadOrResume,
    required this.onPause,
  });

  final SourceVideoMetadata video;
  final IngestState state;
  final ValueChanged<CaptionTrackInfo> onSelectTrack;
  final VoidCallback onDownloadOrResume;
  final VoidCallback onPause;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDownloading = state.downloadStage == DownloadStage.downloading;
    final isPausedOrFailed =
        state.downloadStage == DownloadStage.paused ||
        state.downloadStage == DownloadStage.failed;
    final isComplete = state.downloadStage == DownloadStage.completed;
    final progress = state.progress;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              video.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Credit: ${video.channelName}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(label: Text(_licenseLabel(video.license))),
                if (state.loadedCaptions != null)
                  Chip(
                    label: Text(
                      '${state.loadedCaptions!.cues.length} caption cues',
                    ),
                  ),
              ],
            ),
            if (video.license != VideoLicense.creativeCommons) ...[
              const SizedBox(height: 8),
              Text(
                'Ensure you own or have permission to clip this video. Source credit stays visible in all tiers.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (state.captionTracks.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<CaptionTrackInfo>(
                initialValue: state.selectedTrackInfo,
                decoration: const InputDecoration(labelText: 'Caption track'),
                items: state.captionTracks
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(
                          '${t.languageName}${t.isAutoGenerated ? ' (Auto)' : ''}',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    onSelectTrack(value);
                  }
                },
              ),
            ] else ...[
              const SizedBox(height: 8),
              const Text('No caption track found for this video.'),
            ],
            const SizedBox(height: 16),
            if (progress != null) ...[
              LinearProgressIndicator(value: progress.fraction),
              const SizedBox(height: 6),
              Text(
                _progressLabel(progress),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
            ],
            if (isDownloading)
              OutlinedButton.icon(
                onPressed: onPause,
                icon: const Icon(Icons.pause),
                label: const Text('Pause Download'),
              )
            else if (isComplete)
              Chip(
                avatar: const Icon(Icons.check_circle_outline),
                label: Text('Downloaded: ${state.downloadedFilePath}'),
              )
            else
              FilledButton.icon(
                onPressed: onDownloadOrResume,
                icon: Icon(
                  isPausedOrFailed ? Icons.play_arrow : Icons.download,
                ),
                label: Text(
                  isPausedOrFailed ? 'Resume Download' : 'Download on Device',
                ),
              ),
            if (state.loadedCaptions != null || isComplete) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => context.push('/highlights'),
                icon: const Icon(Icons.auto_awesome_outlined),
                label: const Text('Find Highlights (Mode A)'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _licenseLabel(VideoLicense license) {
    return switch (license) {
      VideoLicense.creativeCommons => 'Creative Commons',
      VideoLicense.standard => 'Standard License',
      VideoLicense.unknown => 'License Unknown',
    };
  }

  static String _progressLabel(DownloadProgress p) {
    final receivedMb = (p.bytesReceived / (1024 * 1024)).toStringAsFixed(1);
    final total = p.totalBytes;
    if (total == null || total <= 0) {
      return '$receivedMb MB downloaded';
    }
    final totalMb = (total / (1024 * 1024)).toStringAsFixed(1);
    final pct = ((p.fraction ?? 0) * 100).round();
    return '$receivedMb / $totalMb MB ($pct%)';
  }
}
