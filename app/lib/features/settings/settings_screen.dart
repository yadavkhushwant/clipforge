import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/user_preferences.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/studio_ui.dart';
import 'storage_management_sheet.dart';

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
                    'Choose how ClipForge AI looks across screens.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  StudioSegmentedTabs<ThemeMode>(
                    items: const [
                      StudioSegmentItem<ThemeMode>(
                        value: ThemeMode.system,
                        label: 'System',
                        icon: Icons.brightness_auto_outlined,
                      ),
                      StudioSegmentItem<ThemeMode>(
                        value: ThemeMode.light,
                        label: 'Light',
                        icon: Icons.light_mode_outlined,
                      ),
                      StudioSegmentItem<ThemeMode>(
                        value: ThemeMode.dark,
                        label: 'Dark',
                        icon: Icons.dark_mode_outlined,
                        useAiAccent: true,
                      ),
                    ],
                    selected: currentThemeMode,
                    onChanged: (next) {
                      ref
                          .read(userPreferencesProvider.notifier)
                          .setThemeMode(next.name);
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
          const StorageManagementCard(),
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
