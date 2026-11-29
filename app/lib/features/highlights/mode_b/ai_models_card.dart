import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/interfaces/youtube_source.dart';
import '../../../core/models/remote_config_dto.dart';
import '../../../core/providers/app_providers.dart';
import 'slm_model_manager.dart';
import 'slm_providers.dart';

/// Card displaying downloadable on-device AI models for AI Deep Scan
/// (`Mode B`), active selection, download/resume progress, and deletion.
class AiModelsCard extends ConsumerWidget {
  const AiModelsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remoteAsync = ref.watch(remoteConfigProvider);
    final remote = remoteAsync.value?.data;
    final models = remote?.availableSlmModels ?? const <SlmModelConfigDto>[];
    final dlState = ref.watch(slmModelDownloadControllerProvider);
    final controller = ref.read(slmModelDownloadControllerProvider.notifier);
    final theme = Theme.of(context);

    final activeId = dlState.activeModelId ?? remote?.slmModel.effectiveId;
    final isLoadingConfig = remoteAsync.isLoading && models.isEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'On-Device AI Models',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (dlState.isLoading || remoteAsync.isLoading)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.primary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Downloaded models run AI Deep Scan directly on your phone.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            if (isLoadingConfig)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                    SizedBox(width: 10),
                    Text('Loading available AI models...'),
                  ],
                ),
              )
            else if (models.isEmpty)
              const Text(
                'Connect to the internet and open Settings -> Refresh Plan to load AI models.',
              )
            else ...[
              if (dlState.errorMessage != null) ...[
                Text(
                  dlState.errorMessage!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                const SizedBox(height: 8),
              ],
              for (var i = 0; i < models.length; i++) ...[
                if (i > 0) const Divider(height: 20),
                _AiModelRow(
                  model: models[i],
                  status: dlState.statusesById[models[i].effectiveId],
                  isCheckingStatus:
                      dlState.isLoading &&
                      dlState.statusesById[models[i].effectiveId] == null,
                  isActive: models[i].effectiveId == activeId,
                  isDownloadingThis:
                      dlState.isDownloading &&
                      dlState.downloadingModelId == models[i].effectiveId,
                  anyDownloading: dlState.isDownloading,
                  progress: dlState.progress,
                  onSelect: () =>
                      controller.selectActiveModel(models[i].effectiveId),
                  onDownloadOrResume: () =>
                      controller.startOrResumeDownload(models[i]),
                  onPause: controller.pauseDownload,
                  onDelete: () => controller.deleteModel(models[i]),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _AiModelRow extends StatelessWidget {
  const _AiModelRow({
    required this.model,
    required this.status,
    required this.isCheckingStatus,
    required this.isActive,
    required this.isDownloadingThis,
    required this.anyDownloading,
    required this.progress,
    required this.onSelect,
    required this.onDownloadOrResume,
    required this.onPause,
    required this.onDelete,
  });

  final SlmModelConfigDto model;
  final SlmModelStatus? status;
  final bool isCheckingStatus;
  final bool isActive;
  final bool isDownloadingThis;
  final bool anyDownloading;
  final DownloadProgress? progress;
  final VoidCallback onSelect;
  final VoidCallback onDownloadOrResume;
  final VoidCallback onPause;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final installState = status?.installState;
    final sizeText = model.sizeBytes > 0
        ? '${(model.sizeBytes / (1024 * 1024)).toStringAsFixed(0)} MB'
        : 'Size unknown';
    final minRamGb = (model.minRamMb / 1024).toStringAsFixed(1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                model.displayName,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (isActive)
              const Chip(
                label: Text('Active'),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        if (model.description.trim().isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            model.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 4),
        Text(
          '$sizeText • Needs $minRamGb GB RAM',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (isCheckingStatus)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'Checking installed model status...',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        else if (status != null)
          Text(
            _statusLabel(status!),
            style: theme.textTheme.bodySmall?.copyWith(
              color: installState == SlmModelInstallState.installed
                  ? theme.colorScheme.primary
                  : null,
            ),
          ),
        if (isDownloadingThis && progress != null) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: progress!.fraction),
          const SizedBox(height: 4),
          Text(_progressText(progress!), style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (isDownloadingThis)
              OutlinedButton.icon(
                onPressed: onPause,
                icon: const Icon(Icons.pause),
                label: const Text('Pause Download'),
              )
            else if (installState == SlmModelInstallState.installed) ...[
              if (!isActive)
                FilledButton.tonalIcon(
                  onPressed: onSelect,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Use Model'),
                ),
              OutlinedButton.icon(
                onPressed: anyDownloading ? null : onDelete,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove'),
              ),
            ] else
              FilledButton.tonalIcon(
                onPressed: (anyDownloading || status?.isRamCompatible == false)
                    ? null
                    : onDownloadOrResume,
                icon: const Icon(Icons.download),
                label: Text(
                  installState == SlmModelInstallState.partiallyDownloaded
                      ? 'Resume Download'
                      : 'Download Model',
                ),
              ),
          ],
        ),
      ],
    );
  }

  static String _progressText(DownloadProgress p) {
    final gotMb = (p.bytesReceived / (1024 * 1024)).toStringAsFixed(1);
    final total = p.totalBytes;
    if (total == null || total <= 0) {
      return '$gotMb MB downloaded';
    }
    final totalMb = (total / (1024 * 1024)).toStringAsFixed(1);
    final frac = p.fraction ?? 0;
    final pct = (frac * 100).round();
    if (frac >= 0.999 && !p.isComplete) {
      return '$gotMb / $totalMb MB (100%) • Verifying file integrity...';
    }
    return '$gotMb / $totalMb MB ($pct%)';
  }

  static String _statusLabel(SlmModelStatus status) {
    final needGb = (status.minRamMb / 1024).toStringAsFixed(1);
    return switch (status.installState) {
      SlmModelInstallState.installed =>
        status.checksumVerified ? 'Downloaded & Verified' : 'Downloaded',
      SlmModelInstallState.partiallyDownloaded => 'Paused download (resumable)',
      SlmModelInstallState.incompatibleDevice =>
        'Requires $needGb GB device memory',
      SlmModelInstallState.notDownloaded => 'Ready to download',
    };
  }
}
