import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import 'paywall_controller.dart';

class PaywallScreen extends ConsumerWidget {
  const PaywallScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(paywallControllerProvider);
    final controller = ref.read(paywallControllerProvider.notifier);
    final remoteConfig = ref.watch(remoteConfigProvider).value?.data;
    final entitlement = ref.watch(entitlementProvider).value?.data;
    final theme = Theme.of(context);

    final freeLimits = remoteConfig?.tiers['free'];
    final proLimits = remoteConfig?.tiers['pro'];
    final isPro = entitlement?.tier == 'pro';

    return Scaffold(
      appBar: AppBar(title: const Text('ClipForge Pro')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            isPro ? 'You are on ClipForge Pro' : 'Upgrade to ClipForge Pro',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Higher daily export limits, 1080p Full HD exports, and AI Deep Scan for smarter clip picks.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ComparisonRow(
                    label: 'Daily renders',
                    freeVal: '${freeLimits?.dailyRenderLimit ?? 3}/day',
                    proVal: '${proLimits?.dailyRenderLimit ?? 50}/day',
                  ),
                  const Divider(),
                  _ComparisonRow(
                    label: 'Export resolution',
                    freeVal: '${freeLimits?.maxResolution ?? 720}p',
                    proVal: '${proLimits?.maxResolution ?? 1080}p',
                  ),
                  const Divider(),
                  _ComparisonRow(
                    label: 'Clip detection',
                    freeVal: 'Quick Scan',
                    proVal: 'Quick + AI Deep Scan',
                  ),
                  const Divider(),
                  const _ComparisonRow(
                    label: 'Source channel credit',
                    freeVal: 'Required',
                    proVal: 'Required',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (state.isLoading)
            const LinearProgressIndicator()
          else if (state.packages.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No store offerings loaded. Configure RevenueCat product offerings to enable in-app purchase.',
                ),
              ),
            )
          else
            for (var i = 0; i < state.packages.length; i++)
              Card(
                color: i == state.selectedPackageIndex
                    ? theme.colorScheme.primaryContainer
                    : null,
                child: ListTile(
                  onTap: () => controller.selectPackage(i),
                  leading: Icon(
                    i == state.selectedPackageIndex
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(state.packages[i].title),
                  subtitle: Text(state.packages[i].description),
                  trailing: Text(
                    state.packages[i].priceString,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          if (state.errorMessage != null) ...[
            const SizedBox(height: 12),
            Text(
              state.errorMessage!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          if (state.statusMessage != null) ...[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(state.statusMessage!),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed:
                state.isProcessing || state.selectedPackage == null || isPro
                ? null
                : controller.purchaseSelected,
            child: state.isProcessing
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(isPro ? 'Pro Active' : 'Continue with Pro'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: state.isProcessing ? null : controller.restorePurchases,
            child: const Text('Restore Purchases'),
          ),
        ],
      ),
    );
  }
}

class _ComparisonRow extends StatelessWidget {
  const _ComparisonRow({
    required this.label,
    required this.freeVal,
    required this.proVal,
  });

  final String label;
  final String freeVal;
  final String proVal;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(flex: 3, child: Text(label)),
        Expanded(
          flex: 2,
          child: Text('Free: $freeVal', textAlign: TextAlign.center),
        ),
        Expanded(
          flex: 2,
          child: Text(
            'Pro: $proVal',
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
