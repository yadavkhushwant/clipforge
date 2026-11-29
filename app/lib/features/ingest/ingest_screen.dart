import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/youtube_source.dart';
import '../../core/providers/app_providers.dart';
import '../../core/widgets/quota_status_badge.dart';
import '../render/clip_video_player.dart';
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
      appBar: AppBar(
        title: const Text('New Project'),
        actions: const [QuotaStatusBadge()],
      ),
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
            Text(
              'Import from YouTube or Phone',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Paste a video link, search a topic, or pick an MP4 saved on your phone.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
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
                          ? 'Paste YouTube link or search'
                          : 'YouTube import is currently unavailable',
                      hintText: 'https://youtube.com/watch?v=... or topic',
                      prefixIcon: const Icon(Icons.link),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Search',
                  onPressed: (state.isLoading || !youtubeEnabled)
                      ? null
                      : () =>
                            controller.submitQueryOrUrl(_queryController.text),
                  icon: const Icon(Icons.search),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: state.isLoading
                  ? null
                  : () => _openLocalImportDialog(controller),
              icon: const Icon(Icons.video_file_outlined, size: 18),
              label: const Text('Pick Video from Phone (.mp4)'),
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
              const SizedBox(height: 18),
              Text(
                'Search Results',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              for (final video in state.searchResults)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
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
                ),
            ],
            if (state.selectedVideo != null) ...[
              const SizedBox(height: 16),
              _SelectedVideoCard(
                video: state.selectedVideo!,
                state: state,
                onSelectTrack: controller.selectCaptionTrack,
                onImportLocalCaptions: controller.importLocalCaptions,
                onPreviewVideo: controller.loadPreviewStream,
                onDownloadOrResume: controller.startOrResumeDownload,
                onRedownload: () =>
                    controller.startOrResumeDownload(forceRedownload: true),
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
      title: const Text('Import Video from Phone'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Enter the creator or channel name to show as the on-screen credit on your reels.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _creditController,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Creator Credit (required)',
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
                    'Enter a creator name before importing a video.';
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
    required this.onPreviewVideo,
    required this.onDownloadOrResume,
    required this.onRedownload,
    required this.onPause,
  });

  final SourceVideoMetadata video;
  final IngestState state;
  final ValueChanged<CaptionTrackInfo> onSelectTrack;
  final VoidCallback onImportLocalCaptions;
  final VoidCallback onPreviewVideo;
  final VoidCallback onDownloadOrResume;
  final VoidCallback onRedownload;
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
            if (isComplete && state.downloadedFilePath != null) ...[
              ClipVideoPlayer(
                filePath: state.downloadedFilePath,
                maxHeight: 175,
              ),
              const SizedBox(height: 12),
            ] else if (state.previewUrl != null) ...[
              ClipVideoPlayer(
                networkUrl: state.previewUrl,
                maxHeight: 175,
                autoPlay: true,
              ),
              const SizedBox(height: 12),
            ] else if (video.thumbnailUrl != null &&
                video.thumbnailUrl!.isNotEmpty) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 150,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        video.thumbnailUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          color: theme.colorScheme.surfaceContainerHighest,
                          alignment: Alignment.center,
                          child: const Icon(Icons.movie_outlined, size: 40),
                        ),
                      ),
                      Container(color: Colors.black38),
                      Center(
                        child: state.isLoadingPreview
                            ? const CircularProgressIndicator()
                            : FilledButton.icon(
                                onPressed: onPreviewVideo,
                                icon: const Icon(Icons.play_arrow),
                                label: const Text('Preview Video'),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              video.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Credit: ${video.channelName}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (!isComplete &&
                state.previewUrl == null &&
                (video.thumbnailUrl == null ||
                    video.thumbnailUrl!.isEmpty)) ...[
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: state.isLoadingPreview ? null : onPreviewVideo,
                icon: state.isLoadingPreview
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_circle_outline, size: 18),
                label: Text(
                  state.isLoadingPreview
                      ? 'Loading preview...'
                      : 'Preview YouTube Video',
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (video.duration > Duration.zero)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(_formatDuration(video.duration)),
                  ),
                if (state.loadedCaptions != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.subtitles_outlined, size: 16),
                    label: Text(
                      '${state.loadedCaptions!.cues.length} caption lines ready',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Make sure you own or have permission to clip this video. Creator credit stays visible on every reel.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (state.captionTracks.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<CaptionTrackInfo>(
                initialValue: state.selectedTrackInfo,
                decoration: const InputDecoration(
                  labelText: 'Captions language',
                ),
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
                    ? 'Optional: attach a subtitles file (.srt or .vtt).'
                    : 'No spoken captions found for this video yet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 14),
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
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    avatar: const Icon(Icons.check_circle_outline, size: 16),
                    label: Text(
                      video.channelId == 'local'
                          ? 'Video ready on phone'
                          : state.isCachedDownload
                          ? 'Ready on phone (${_formatMb(state.cachedSizeBytes)})'
                          : 'Saved on phone (${_formatMb(state.cachedSizeBytes)})',
                    ),
                  ),
                  if (state.isCachedDownload && video.channelId != 'local')
                    TextButton.icon(
                      onPressed: onRedownload,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Re-download'),
                    ),
                ],
              )
            else
              FilledButton.icon(
                onPressed: onDownloadOrResume,
                icon: Icon(
                  isPausedOrFailed ? Icons.play_arrow : Icons.download,
                ),
                label: Text(
                  isPausedOrFailed ? 'Resume Download' : 'Download Video',
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onImportLocalCaptions,
              icon: const Icon(Icons.subtitles_outlined),
              label: Text(
                state.loadedCaptions == null
                    ? 'Add Subtitles (.srt / .vtt)'
                    : 'Change Subtitles (.srt / .vtt)',
              ),
            ),
            if (state.loadedCaptions != null || isComplete) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => context.push('/highlights'),
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('Find Best Clips'),
                    ),
                  ),
                  if (isComplete) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => context.push('/trim-render'),
                        icon: const Icon(Icons.content_cut),
                        label: const Text('Open Editor'),
                      ),
                    ),
                  ],
                ],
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

  static String _formatMb(int? bytes) {
    if (bytes == null || bytes <= 0) {
      return 'cached';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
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
