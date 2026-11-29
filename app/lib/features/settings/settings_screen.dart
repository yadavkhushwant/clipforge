import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/youtube_source.dart';
import '../../core/models/remote_config_dto.dart';
import '../../core/models/user_preferences.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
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

    final prefs = prefsAsync.value ?? const UserPreferences();
    final currentThemeMode = parseThemeMode(prefs.themeMode);
    final entResult = entitlementAsync.value;
    final entitlement = entResult?.data;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              leading: _UserAvatar(
                photoUrl: user?.photoUrl,
                displayName: user?.displayName,
                email: user?.email,
              ),
              title: Text(
                (user?.displayName != null &&
                        user!.displayName!.trim().isNotEmpty)
                    ? user.displayName!
                    : (user?.email ?? 'Signed-in creator'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                (user?.displayName != null &&
                        user!.displayName!.trim().isNotEmpty &&
                        user.email != null)
                    ? user.email!
                    : 'Active Account',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Appearance',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Choose how ClipForge looks across screens.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('System'),
                        icon: Icon(Icons.brightness_auto_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_outlined),
                      ),
                    ],
                    selected: {currentThemeMode},
                    onSelectionChanged: (sel) {
                      ref
                          .read(userPreferencesProvider.notifier)
                          .setThemeMode(sel.first.name);
                    },
                  ),
                ],
              ),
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
                        'Your Plan & Daily Limits',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (entResult != null)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            entResult.fromCache ? 'Saved Plan' : 'Up to date',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (entitlement != null) ...[
                    Text('Plan: ${entitlement.tier.toUpperCase()}'),
                    Text(
                      'Daily batch exports: ${entitlement.limits.dailyRenderLimit}',
                    ),
                    Text(
                      'Video quality: Up to ${entitlement.limits.maxResolution}p',
                    ),
                    Text(
                      'AI Deep Scan: ${entitlement.limits.slmUnlocked ? 'Included' : 'Pro Plan'}',
                    ),
                  ] else if (entitlementAsync.isLoading)
                    const LinearProgressIndicator()
                  else
                    const Text('Sign in online to refresh your plan limits.'),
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
                        label: const Text('Refresh Plan'),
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
            child: ListTile(
              leading: Icon(
                prefs.rightsConfirmed
                    ? Icons.check_circle_outline
                    : Icons.warning_amber_outlined,
                color: prefs.rightsConfirmed
                    ? theme.colorScheme.primary
                    : theme.colorScheme.error,
              ),
              title: const Text('Creator Rights'),
              subtitle: Text(
                prefs.rightsConfirmed ? 'Confirmed' : 'Pending confirmation',
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _AiModelsCard(),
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

class _AiModelsCard extends ConsumerWidget {
  const _AiModelsCard();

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
              'On-Device AI Models',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Downloaded models run AI Deep Scan directly on your phone.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            if (models.isEmpty)
              const Text(
                'Connect to the internet and tap Refresh Plan to load AI models.',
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
        if (status != null)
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

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({this.photoUrl, this.displayName, this.email});

  final String? photoUrl;
  final String? displayName;
  final String? email;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = photoUrl?.trim();
    final seed =
        (displayName?.trim().isNotEmpty == true
                ? displayName!
                : (email?.trim().isNotEmpty == true ? email! : ''))
            .trim();
    final initial = seed.isNotEmpty ? seed[0].toUpperCase() : null;

    Widget fallback = CircleAvatar(
      radius: 24,
      backgroundColor: theme.colorScheme.primaryContainer,
      child: initial != null
          ? Text(
              initial,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            )
          : Icon(
              Icons.person_outline,
              color: theme.colorScheme.onPrimaryContainer,
            ),
    );

    if (url == null || url.isEmpty) {
      return fallback;
    }

    return ClipOval(
      child: SizedBox(
        width: 48,
        height: 48,
        child: Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}
