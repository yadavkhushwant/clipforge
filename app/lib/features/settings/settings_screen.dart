import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/youtube_source.dart';
import '../../core/models/remote_config_dto.dart';
import '../../core/providers/app_providers.dart';
import '../highlights/mode_b/slm_model_manager.dart';
import '../highlights/mode_b/slm_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider).value;
    final prefsAsync = ref.watch(userPreferencesProvider);
    final entitlementAsync = ref.watch(entitlementProvider);
    final theme = Theme.of(context);

    final prefs = prefsAsync.value;
    final entResult = entitlementAsync.value;
    final entitlement = entResult?.data;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(user?.email ?? 'Signed-in user'),
              subtitle: Text('User ID: ${user?.id ?? '-'}'),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Plan & Entitlement',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (entResult != null)
                        Chip(
                          label: Text(
                            entResult.fromCache
                                ? (entResult.isStale
                                      ? 'Offline (Expired Cache)'
                                      : 'Offline (Cached)')
                                : 'Synced',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (entitlement != null) ...[
                    Text('Tier: ${entitlement.tier.toUpperCase()}'),
                    Text(
                      'Daily render limit: ${entitlement.limits.dailyRenderLimit}',
                    ),
                    Text(
                      'Max resolution: ${entitlement.limits.maxResolution}p',
                    ),
                    Text(
                      'Local SLM mode: ${entitlement.limits.slmUnlocked ? 'Unlocked' : 'Pro only'}',
                    ),
                  ] else if (entitlementAsync.isLoading)
                    const LinearProgressIndicator()
                  else
                    const Text(
                      'Connect to backend to sync entitlement and limits.',
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          ref.read(entitlementProvider.notifier).refresh();
                          ref.read(remoteConfigProvider.notifier).refresh();
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('Refresh Entitlement & Config'),
                      ),
                      if (entitlement?.tier != 'pro')
                        FilledButton.tonalIcon(
                          onPressed: () => context.push('/paywall'),
                          icon: const Icon(Icons.workspace_premium_outlined),
                          label: const Text('Upgrade to Pro'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  value: prefs?.creativeCommonsOnlyDefault ?? false,
                  onChanged: (value) => ref
                      .read(userPreferencesProvider.notifier)
                      .setCreativeCommonsOnlyDefault(value),
                  title: const Text('Creative Commons filter by default'),
                  subtitle: const Text(
                    'Filter search results to Creative Commons licensed videos.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    prefs?.rightsConfirmed == true
                        ? Icons.check_circle_outline
                        : Icons.warning_amber_outlined,
                  ),
                  title: const Text('Content rights confirmation'),
                  subtitle: Text(
                    prefs?.rightsConfirmed == true
                        ? 'Confirmed'
                        : 'Pending confirmation',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const _SlmModelManagerCard(),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () => ref.read(authRepositoryProvider).signOut(),
            icon: const Icon(Icons.logout),
            label: const Text('Sign Out'),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ],
      ),
    );
  }
}

class _SlmModelManagerCard extends ConsumerWidget {
  const _SlmModelManagerCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(remoteConfigProvider).value?.data;
    final models = remote?.availableSlmModels ?? const <SlmModelConfigDto>[];
    final dlState = ref.watch(slmModelDownloadControllerProvider);
    final controller = ref.read(slmModelDownloadControllerProvider.notifier);
    final theme = Theme.of(context);

    final activeId = dlState.activeModelId ?? remote?.slmModel.effectiveId;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Local SLM Models (GGUF)',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            if (models.isEmpty)
              const Text('Sync remote config to view available GGUF models.')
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
                _SlmModelRow(
                  model: models[i],
                  status: dlState.statusesById[models[i].effectiveId],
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

class _SlmModelRow extends StatelessWidget {
  const _SlmModelRow({
    required this.model,
    required this.status,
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
    final host = Uri.tryParse(model.url)?.host ?? model.url;
    final sizeText = model.sizeBytes > 0
        ? '${(model.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
        : 'Size unknown';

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
          'Source: $host • $sizeText • Min RAM: ${model.minRamMb} MB',
          style: theme.textTheme.bodySmall?.copyWith(
            color: model.url.contains('example.com')
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (status != null)
          Text(
            'Status: ${_statusLabel(status!)}',
            style: theme.textTheme.bodySmall,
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
                label: const Text('Delete'),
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
                      : 'Download GGUF',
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
    final pct = ((p.fraction ?? 0) * 100).round();
    return '$gotMb / $totalMb MB ($pct%)';
  }

  static String _statusLabel(SlmModelStatus status) {
    return switch (status.installState) {
      SlmModelInstallState.installed =>
        status.checksumVerified ? 'Installed & SHA-256 verified' : 'Installed',
      SlmModelInstallState.partiallyDownloaded =>
        'Partially downloaded (resumable)',
      SlmModelInstallState.incompatibleDevice =>
        'Device RAM (${status.deviceRamMb ?? '?'} MB) below ${status.minRamMb} MB',
      SlmModelInstallState.notDownloaded => 'Not downloaded',
    };
  }
}
