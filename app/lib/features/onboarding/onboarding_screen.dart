import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  bool _rightsConfirmed = false;
  bool _saving = false;

  Future<void> _onContinue() async {
    if (!_rightsConfirmed || _saving) {
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(userPreferencesProvider.notifier).confirmRights();
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Before You Clip')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  children: [
                    Text(
                      'Creator Rights & Attribution',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const _PolicyCard(
                      icon: Icons.smartphone_outlined,
                      title: '100% On-Device Processing',
                      body:
                          'ClipForge downloads and renders reels directly on your phone. Videos are never uploaded to our backend.',
                    ),
                    const SizedBox(height: 12),
                    const _PolicyCard(
                      icon: Icons.verified_outlined,
                      title: 'Mandatory Channel Credit',
                      body:
                          'Every exported reel includes a visible lower-third and persistent credit to the source channel in all tiers.',
                    ),
                    const SizedBox(height: 12),
                    const _PolicyCard(
                      icon: Icons.copyright_outlined,
                      title: 'Rights & Creative Commons Filter',
                      body:
                          'Only process videos you own, have permission to reuse, or are licensed under Creative Commons.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: _rightsConfirmed,
                onChanged: _saving
                    ? null
                    : (value) =>
                          setState(() => _rightsConfirmed = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'I confirm that I own the rights or have permission/license (such as Creative Commons) for the videos I process.',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _rightsConfirmed && !_saving ? _onContinue : null,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Confirm & Continue'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PolicyCard extends StatelessWidget {
  const _PolicyCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(body, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
