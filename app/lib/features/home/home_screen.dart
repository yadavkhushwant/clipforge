import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/app_providers.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entitlementResult = ref.watch(entitlementProvider).value;
    final prefs = ref.watch(userPreferencesProvider).value;
    final theme = Theme.of(context);

    final tierLabel = entitlementResult?.data.tier.toUpperCase() ?? 'FREE';
    final resolutionLabel =
        '${entitlementResult?.data.limits.maxResolution ?? 720}p';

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
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Chip(label: Text('$tierLabel • $resolutionLabel')),
                        const SizedBox(width: 8),
                        if (prefs?.creativeCommonsOnlyDefault == true)
                          const Chip(label: Text('CC Filter On')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Ready to create vertical reels',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'YouTube ingest, Mode A/B highlights, and 9:16 rendering run directly on device with mandatory source credit.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => context.push('/ingest'),
              icon: const Icon(Icons.video_library_outlined),
              label: const Text('Import YouTube Video'),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}
