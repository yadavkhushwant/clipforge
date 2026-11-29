import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/youtube_source.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/quota_status_badge.dart';
import '../../core/widgets/studio_ui.dart';
import '../render/clip_video_player.dart';
import 'caption_parser.dart';
import 'ingest_controller.dart';

class IngestScreen extends ConsumerStatefulWidget {
  const IngestScreen({super.key});

  @override
  ConsumerState<IngestScreen> createState() => _IngestScreenState();
}

class _IngestScreenState extends ConsumerState<IngestScreen>
    with WidgetsBindingObserver {
  final _queryController = TextEditingController();
  String? _clipboardUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _queryController.addListener(_onQueryChanged);
    Future.microtask(_refreshClipboardSuggestion);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _queryController.removeListener(_onQueryChanged);
    _queryController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshClipboardSuggestion();
    }
  }

  void _onQueryChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  static String? _detectVideoLink(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null;
    }
    if (extractYouTubeVideoId(trimmed) != null) {
      return trimmed;
    }
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return trimmed;
    }
    return null;
  }

  Future<void> _refreshClipboardSuggestion() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final candidate = _detectVideoLink(data?.text);
      if (!mounted) {
        return;
      }
      final current = _queryController.text.trim();
      setState(() {
        _clipboardUrl = (candidate != null && candidate != current)
            ? candidate
            : null;
      });
    } catch (_) {
      // Clipboard access can be unavailable on unsupported platforms/tests.
    }
  }

  Future<void> _pasteFromClipboard({bool submit = false}) async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final pasted = data?.text?.trim() ?? '';
      if (!mounted || pasted.isEmpty) {
        return;
      }
      _queryController.text = pasted;
      _queryController.selection = TextSelection.collapsed(
        offset: pasted.length,
      );
      setState(() => _clipboardUrl = null);
      if (submit) {
        await ref
            .read(ingestControllerProvider.notifier)
            .submitQueryOrUrl(pasted);
      }
    } catch (_) {}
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
    final studio = StudioThemeColors.of(context);
    final hasQueryText = _queryController.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Import Video'),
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
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: studio.glassBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      StudioIconBadge(
                        icon: Icons.video_call_rounded,
                        color: studio.brandStart,
                        size: 34,
                        iconSize: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Import from YouTube or Phone',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Paste a video link, search keywords, or choose a local MP4.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _queryController,
                          enabled: youtubeEnabled,
                          textInputAction: TextInputAction.search,
                          onSubmitted: controller.submitQueryOrUrl,
                          decoration: InputDecoration(
                            labelText: youtubeEnabled
                                ? 'YouTube link or search topic'
                                : 'YouTube import is currently unavailable',
                            hintText: 'https://youtube.com/watch?v=...',
                            prefixIcon: Icon(
                              Icons.link_rounded,
                              color: studio.aiStart,
                            ),
                            suffixIcon: hasQueryText
                                ? IconButton(
                                    tooltip: 'Clear',
                                    onPressed: () {
                                      _queryController.clear();
                                      _refreshClipboardSuggestion();
                                    },
                                    icon: const Icon(Icons.close_rounded),
                                  )
                                : IconButton(
                                    tooltip: 'Paste',
                                    onPressed: youtubeEnabled
                                        ? () => _pasteFromClipboard()
                                        : null,
                                    icon: const Icon(
                                      Icons.content_paste_rounded,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      StudioGradientButton(
                        onPressed: (state.isLoading || !youtubeEnabled)
                            ? null
                            : () => controller.submitQueryOrUrl(
                                _queryController.text,
                              ),
                        compact: true,
                        icon: Icons.search,
                        label: 'Find',
                      ),
                    ],
                  ),
                  if (_clipboardUrl != null &&
                      youtubeEnabled &&
                      _clipboardUrl != _queryController.text.trim()) ...[
                    const SizedBox(height: 10),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: state.isLoading
                          ? null
                          : () {
                              final url = _clipboardUrl!;
                              _queryController.text = url;
                              _queryController.selection =
                                  TextSelection.collapsed(offset: url.length);
                              setState(() => _clipboardUrl = null);
                              controller.submitQueryOrUrl(url);
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: studio.aiStart.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: studio.aiStart.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.content_paste_go_rounded,
                              size: 18,
                              color: studio.aiStart,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Copied link detected',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: studio.aiStart,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    _clipboardUrl!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            StudioStatusPill(
                              label: 'Paste & Load',
                              gradient: studio.aiGradient,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  StudioPillButton(
                    onPressed: state.isLoading
                        ? null
                        : () => _openLocalImportDialog(controller),
                    icon: Icons.video_file_outlined,
                    label: 'Pick Video from Phone (.mp4)',
                  ),
                ],
              ),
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
    final isComplete = state.downloadStage == DownloadStage.completed;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isComplete && state.downloadedFilePath != null) ...[
              ClipVideoPlayer(
                filePath: state.downloadedFilePath,
                maxHeight: 190,
              ),
              const SizedBox(height: 12),
            ] else if (state.previewUrl != null) ...[
              ClipVideoPlayer(networkUrl: state.previewUrl, maxHeight: 190),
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
            if (isComplete &&
                state.isCachedDownload &&
                video.channelId != 'local')
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: StudioThemeColors.of(
                    context,
                  ).success.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: StudioThemeColors.of(
                      context,
                    ).success.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  children: [
                    StudioIconBadge(
                      icon: Icons.offline_pin_rounded,
                      color: StudioThemeColors.of(context).success,
                      size: 34,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Saved for Offline • ${_formatMb(state.cachedSizeBytes)}',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Ready on device for instant reel export',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StudioPillButton(
                      onPressed: onRedownload,
                      compact: true,
                      accentColor: StudioThemeColors.of(context).aiStart,
                      icon: Icons.sync_rounded,
                      label: 'Re-sync Source',
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            StudioPillButton(
              onPressed: onImportLocalCaptions,
              accentColor: StudioThemeColors.of(context).aiStart,
              icon: Icons.subtitles_outlined,
              label: state.loadedCaptions == null
                  ? 'Add Subtitles (.srt / .vtt)'
                  : 'Change Subtitles (.srt / .vtt)',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: StudioGradientButton(
                    onPressed: () => context.push('/highlights'),
                    icon: Icons.auto_awesome_outlined,
                    label: 'Find Best Clips',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StudioPillButton(
                    onPressed: () => context.push('/trim-render'),
                    icon: Icons.content_cut,
                    label: 'Open Editor',
                  ),
                ),
              ],
            ),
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
}
