import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/app_providers.dart';
import '../theme/app_theme.dart';

/// Compact AppBar badge showing today's remaining export quota or a subtle
/// loading indicator while quota/entitlement is resolving.
class QuotaStatusBadge extends ConsumerWidget {
  const QuotaStatusBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quotaAsync = ref.watch(remainingQuotaProvider);
    final entAsync = ref.watch(entitlementProvider);
    final theme = Theme.of(context);

    final quota = quotaAsync.value;
    final ent = entAsync.value?.data;
    final remaining = quota?.remaining ?? ent?.limits.dailyRenderLimit;
    final limit = quota?.dailyLimit ?? ent?.limits.dailyRenderLimit;

    final isLoading =
        (quotaAsync.isLoading || entAsync.isLoading) && remaining == null;

    if (isLoading) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '...',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (remaining == null) {
      return const SizedBox.shrink();
    }

    final isEmpty = remaining <= 0;
    final studio = StudioThemeColors.of(context);
    final accent = isEmpty ? theme.colorScheme.error : studio.success;
    final bgColor = accent.withValues(alpha: 0.14);
    final fgColor = theme.colorScheme.onSurface;
    final label = limit != null ? '$remaining/$limit left' : '$remaining left';

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => GoRouter.maybeOf(context)?.push('/paywall'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bolt, size: 14, color: accent),
              const SizedBox(width: 4),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fgColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
