import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/app_providers.dart';

/// Compact AppBar badge showing today's remaining export quota.
class QuotaStatusBadge extends ConsumerWidget {
  const QuotaStatusBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quota = ref.watch(remainingQuotaProvider).value;
    final ent = ref.watch(entitlementProvider).value?.data;
    final theme = Theme.of(context);

    final remaining = quota?.remaining ?? ent?.limits.dailyRenderLimit;
    final limit = quota?.dailyLimit ?? ent?.limits.dailyRenderLimit;
    if (remaining == null) {
      return const SizedBox.shrink();
    }

    final isEmpty = remaining <= 0;
    final bgColor = isEmpty
        ? theme.colorScheme.errorContainer
        : theme.colorScheme.primaryContainer.withValues(alpha: 0.72);
    final fgColor = isEmpty
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onPrimaryContainer;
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
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bolt, size: 14, color: fgColor),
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
