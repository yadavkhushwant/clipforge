import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/youtube_source.dart';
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
    final config = ref.watch(remoteConfigProvider).value?.data.slmModel;
    final dlState = ref.watch(slmModelDownloadControllerProvider);
    final controller = ref.read(slmModelDownloadControllerProvider.notifier);
    final theme = Theme.of(context);

    final status = dlState.status;
    final installState = status?.installState;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Local SLM Model (GGUF)',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            if (config == null)
              const Text('Sync remote config to view available GGUF model.')
            else ...[
              Text(
                'Version: ${config.version} • Min RAM: ${config.minRamMb} MB',
              ),
              Text(
                'Source: ${Uri.tryParse(config.url)?.host ?? config.url}'
                '${config.sizeBytes > 0 ? ' • ${(config.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: config.url.contains('example.com')
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (status != null) Text('Status: ${_statusLabel(status)}'),
              if (dlState.progress != null && dlState.isDownloading) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(value: dlState.progress!.fraction),
                const SizedBox(height: 4),
                Text(
                  _progressText(dlState.progress!),
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (dlState.errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  dlState.errorMessage!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (dlState.isDownloading)
                    OutlinedButton.icon(
                      onPressed: controller.pauseDownload,
                      icon: const Icon(Icons.pause),
                      label: const Text('Pause Model Download'),
                    )
                  else if (installState == SlmModelInstallState.installed)
                    OutlinedButton.icon(
                      onPressed: controller.deleteModel,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete GGUF Model'),
                    )
                  else
                    FilledButton.tonalIcon(
                      onPressed: status?.isRamCompatible == false
                          ? null
                          : controller.startOrResumeDownload,
                      icon: const Icon(Icons.download),
                      label: Text(
                        installState == SlmModelInstallState.partiallyDownloaded
                            ? 'Resume GGUF Download'
                            : 'Download GGUF Model',
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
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
