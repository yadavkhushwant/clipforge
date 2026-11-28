import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/youtube_source.dart';
import '../../core/providers/app_providers.dart';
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

  Future<void> _openLocalImportDialog(IngestController controller) async {
    final credit = await showDialog<String>(
      context: context,
      builder: (_) => const _LocalCreditDialog(),
    );
    if (credit != null && credit.isNotEmpty) {
      await controller.importLocalVideo(sourceCredit: credit);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ingestControllerProvider);
    final controller = ref.read(ingestControllerProvider.notifier);
    final ingestConfig = ref.watch(remoteConfigProvider).value?.data.ingest;
    final youtubeEnabled = ingestConfig?.youtubeEnabled ?? true;
    final remoteNotice = ingestConfig?.remoteNotice;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Import Video')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (remoteNotice != null && remoteNotice.trim().isNotEmpty) ...[
              Card(
                color: theme.colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.campaign_outlined,
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          remoteNotice,
                          style: TextStyle(
                            color: theme.colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _queryController,
                    enabled: youtubeEnabled,
                    textInputAction: TextInputAction.search,
                    onSubmitted: controller.submitQueryOrUrl,
                    decoration: InputDecoration(
                      labelText: youtubeEnabled
                          ? 'YouTube URL or search query'
                          : 'YouTube import disabled remotely',
                      hintText: 'https://youtube.com/watch?v=... or topic',
                      prefixIcon: const Icon(Icons.link),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Load or Search',
                  onPressed: (state.isLoading || !youtubeEnabled)
                      ? null
                      : () =>
                            controller.submitQueryOrUrl(_queryController.text),
                  icon: const Icon(Icons.search),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('Creative Commons only'),
                  selected: state.creativeCommonsOnly,
                  onSelected: controller.toggleCreativeCommons,
                ),
                ActionChip(
                  avatar: const Icon(Icons.video_file_outlined, size: 18),
                  label: const Text('Pick Local Video (.mp4)'),
                  onPressed: state.isLoading
                      ? null
                      : () => _openLocalImportDialog(controller),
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
                onImportLocalCaptions: controller.importLocalCaptions,
                onDownloadOrResume: controller.startOrResumeDownload,
                onPause: controller.pauseDownload,
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatDuration(Duration d) {
    final mins = d.inMinutes;
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}

class _LocalCreditDialog extends StatefulWidget {
  const _LocalCreditDialog();

  @override
  State<_LocalCreditDialog> createState() => _LocalCreditDialogState();
}

class _LocalCreditDialogState extends State<_LocalCreditDialog> {
  final _creditController = TextEditingController();
  String? _validationError;

  @override
  void dispose() {
    _creditController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import Local Video (.mp4)'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Enter the creator or source name to display as the mandatory on-screen credit.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _creditController,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Source / Creator Credit (required)',
                hintText: '@channel_name or creator name',
                errorText: _validationError,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final entered = _creditController.text.trim();
            if (entered.isEmpty) {
              setState(() {
                _validationError =
                    'Enter a source / channel credit before importing a local video.';
              });
              return;
            }
            Navigator.of(context).pop(entered);
          },
          child: const Text('Choose Video (.mp4)'),
        ),
      ],
    );
  }
}

class _SelectedVideoCard extends StatelessWidget {
  const _SelectedVideoCard({
    required this.video,
    required this.state,
    required this.onSelectTrack,
    required this.onImportLocalCaptions,
    required this.onDownloadOrResume,
    required this.onPause,
  });

  final SourceVideoMetadata video;
  final IngestState state;
  final ValueChanged<CaptionTrackInfo> onSelectTrack;
  final VoidCallback onImportLocalCaptions;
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
              Text(
                video.channelId == 'local'
                    ? 'No local captions attached yet (optional .srt / .vtt).'
                    : 'No caption track found for this video.',
              ),
            ],
            const SizedBox(height: 16),
            if (progress != null) ...[
              LinearProgressIndicator(value: progress.fraction),
              const SizedBox(height: 6),
              Text(_progressLabel(progress), style: theme.textTheme.bodySmall),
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
                label: Text(
                  video.channelId == 'local'
                      ? 'Local video ready: ${state.downloadedFilePath}'
                      : 'Downloaded: ${state.downloadedFilePath}',
                ),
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
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onImportLocalCaptions,
              icon: const Icon(Icons.subtitles_outlined),
              label: Text(
                state.loadedCaptions == null
                    ? 'Attach Local Captions (.srt / .vtt)'
                    : 'Replace Captions (.srt / .vtt)',
              ),
            ),
            if (state.loadedCaptions != null || isComplete) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => context.push('/highlights'),
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: const Text('Find Highlights (Mode A)'),
                  ),
                  if (isComplete)
                    FilledButton.icon(
                      onPressed: () => context.push('/trim'),
                      icon: const Icon(Icons.content_cut),
                      label: const Text('Manual Trim & Render'),
                    ),
                ],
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
