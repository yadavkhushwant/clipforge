import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/studio_ui.dart';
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
    final studio = StudioThemeColors.of(context);

    final freeLimits = remoteConfig?.tiers['free'];
    final proLimits = remoteConfig?.tiers['pro'];
    final isPro = entitlement?.tier == 'pro';

    return Scaffold(
      appBar: AppBar(title: const Text('ClipForge AI Pro')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                colors: [
                  studio.brandStart.withValues(alpha: 0.18),
                  theme.colorScheme.surface,
                  studio.aiStart.withValues(alpha: 0.16),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: studio.glassBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    StudioIconBadge(
                      icon: Icons.workspace_premium_rounded,
                      color: isPro ? studio.success : studio.brandStart,
                      size: 38,
                      iconSize: 20,
                    ),
                    const SizedBox(width: 10),
                    StudioStatusPill(
                      label: isPro ? 'PRO ACTIVE' : 'CLIPFORGE AI PRO',
                      gradient: isPro ? null : studio.brandGradient,
                      color: isPro ? studio.success : null,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  isPro
                      ? 'You are on ClipForge AI Pro'
                      : 'Upgrade to ClipForge AI Pro',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Unlock more daily exports, crisp 1080p Full HD rendering, and on-device AI Deep Scan for sharper viral picks.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Free vs Pro',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ComparisonRow(
                    icon: Icons.bolt_rounded,
                    iconColor: studio.brandStart,
                    label: 'Daily renders',
                    freeVal: '${freeLimits?.dailyRenderLimit ?? 3}/day',
                    proVal: '${proLimits?.dailyRenderLimit ?? 50}/day',
                  ),
                  const Divider(height: 22),
                  _ComparisonRow(
                    icon: Icons.hd_outlined,
                    iconColor: studio.aiStart,
                    label: 'Export resolution',
                    freeVal: '${freeLimits?.maxResolution ?? 720}p',
                    proVal: '${proLimits?.maxResolution ?? 1080}p',
                  ),
                  const Divider(height: 22),
                  _ComparisonRow(
                    icon: Icons.auto_awesome_outlined,
                    iconColor: studio.aiStart,
                    label: 'Clip detection',
                    freeVal: 'Quick Scan',
                    proVal: 'Quick + AI Deep Scan',
                  ),
                  const Divider(height: 22),
                  _ComparisonRow(
                    icon: Icons.verified_user_outlined,
                    iconColor: studio.success,
                    label: 'Source channel credit',
                    freeVal: 'Required',
                    proVal: 'Required',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Choose Your Plan',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          if (state.isLoading)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                    SizedBox(width: 12),
                    Text('Loading Pro plans...'),
                  ],
                ),
              ),
            )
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
            for (var i = 0; i < state.packages.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _PlanOptionCard(
                title: state.packages[i].title,
                description: state.packages[i].description,
                priceString: state.packages[i].priceString,
                selected: i == state.selectedPackageIndex,
                onTap: () => controller.selectPackage(i),
              ),
            ],
          if (state.errorMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                state.errorMessage!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          ],
          if (state.statusMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: studio.success.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: studio.success.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: studio.success),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      state.statusMessage!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          StudioGradientButton(
            onPressed:
                state.isProcessing || state.selectedPackage == null || isPro
                ? null
                : controller.purchaseSelected,
            isBusy: state.isProcessing,
            icon: Icons.workspace_premium_rounded,
            label: isPro ? 'Pro Active' : 'Continue with Pro',
          ),
          const SizedBox(height: 10),
          Center(
            child: StudioPillButton(
              onPressed: state.isProcessing
                  ? null
                  : controller.restorePurchases,
              compact: true,
              icon: Icons.restore_rounded,
              label: 'Restore Purchases',
            ),
          ),
        ],
      ),
    );
  }
}

class _ComparisonRow extends StatelessWidget {
  const _ComparisonRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.freeVal,
    required this.proVal,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String freeVal;
  final String proVal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final studio = StudioThemeColors.of(context);

    return Row(
      children: [
        StudioIconBadge(icon: icon, color: iconColor, size: 30, iconSize: 16),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  StudioStatusPill(label: 'Free: $freeVal'),
                  StudioStatusPill(
                    label: 'Pro: $proVal',
                    gradient: studio.brandGradient,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlanOptionCard extends StatelessWidget {
  const _PlanOptionCard({
    required this.title,
    required this.description,
    required this.priceString,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String description;
  final String priceString;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final studio = StudioThemeColors.of(context);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected
              ? studio.brandStart.withValues(alpha: 0.10)
              : theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? studio.brandStart : studio.glassBorder,
            width: selected ? 1.6 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: selected ? studio.brandGradient : null,
                border: selected
                    ? null
                    : Border.all(color: theme.colorScheme.outline, width: 1.5),
              ),
              child: selected
                  ? const Icon(Icons.check, size: 14, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (description.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                gradient: selected ? studio.brandGradient : null,
                color: selected ? null : theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                priceString,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: selected ? Colors.white : theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
