import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Tactile full-pill gradient CTA button replacing boxy Material FilledButtons.
class StudioGradientButton extends StatelessWidget {
  const StudioGradientButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.useAiGradient = false,
    this.isBusy = false,
    this.compact = false,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool useAiGradient;
  final bool isBusy;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final studio = StudioThemeColors.of(context);
    final theme = Theme.of(context);
    final enabled = onPressed != null && !isBusy;
    final gradient = useAiGradient ? studio.aiGradient : studio.brandGradient;
    final glowColor = useAiGradient ? studio.aiStart : studio.brandStart;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: enabled ? 1.0 : 0.45,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: enabled ? gradient : null,
          color: enabled ? null : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: glowColor.withValues(alpha: 0.28),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 16 : 20,
                vertical: compact ? 10 : 13,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (isBusy) ...[
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ] else if (icon != null) ...[
                    Icon(
                      icon,
                      size: compact ? 16 : 18,
                      color: enabled
                          ? Colors.white
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: enabled
                            ? Colors.white
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sleek frosted glass pill button for secondary actions.
class StudioPillButton extends StatelessWidget {
  const StudioPillButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.accentColor,
    this.compact = false,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final Color? accentColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final studio = StudioThemeColors.of(context);
    final theme = Theme.of(context);
    final enabled = onPressed != null;
    final fg = accentColor ?? theme.colorScheme.onSurface;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: enabled ? 1.0 : 0.45,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: accentColor != null
              ? accentColor!.withValues(alpha: 0.12)
              : studio.glassFill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: accentColor != null
                ? accentColor!.withValues(alpha: 0.32)
                : studio.glassBorder,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 13 : 17,
                vertical: compact ? 8 : 11,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: compact ? 16 : 18, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Item descriptor for [StudioSegmentedTabs].
class StudioSegmentItem<T> {
  const StudioSegmentItem({
    required this.value,
    required this.label,
    required this.icon,
    this.useAiAccent = false,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool useAiAccent;
  final bool enabled;
}

/// Floating pill track switcher replacing boxy Material SegmentedButton.
class StudioSegmentedTabs<T> extends StatelessWidget {
  const StudioSegmentedTabs({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<StudioSegmentItem<T>> items;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final studio = StudioThemeColors.of(context);
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: studio.glassBorder),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: _SegmentPill<T>(
                item: item,
                isSelected: item.value == selected,
                onTap: (onChanged == null || !item.enabled)
                    ? null
                    : () => onChanged!(item.value),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentPill<T> extends StatelessWidget {
  const _SegmentPill({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  final StudioSegmentItem<T> item;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final studio = StudioThemeColors.of(context);
    final theme = Theme.of(context);
    final gradient = item.useAiAccent
        ? studio.aiGradient
        : studio.brandGradient;
    final effectiveEnabled = item.enabled && onTap != null;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: item.enabled ? 1.0 : 0.42,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            gradient: isSelected ? gradient : null,
            borderRadius: BorderRadius.circular(999),
            boxShadow: (isSelected && effectiveEnabled)
                ? [
                    BoxShadow(
                      color:
                          (item.useAiAccent
                                  ? studio.aiStart
                                  : studio.brandStart)
                              .withValues(alpha: 0.24),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                item.icon,
                size: 16,
                color: isSelected
                    ? Colors.white
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: isSelected
                        ? Colors.white
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Soft rounded-square tinted icon badge for section & card headers.
class StudioIconBadge extends StatelessWidget {
  const StudioIconBadge({
    super.key,
    required this.icon,
    this.color,
    this.size = 34,
    this.iconSize = 18,
  });

  final IconData icon;
  final Color? color;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final studio = StudioThemeColors.of(context);
    final effectiveColor = color ?? studio.brandStart;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: effectiveColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: effectiveColor.withValues(alpha: 0.25)),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: effectiveColor),
    );
  }
}

/// Compact colored status pill badge.
class StudioStatusPill extends StatelessWidget {
  const StudioStatusPill({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.gradient,
  });

  final String label;
  final IconData? icon;
  final Color? color;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final studio = StudioThemeColors.of(context);
    final theme = Theme.of(context);
    final effective = color ?? theme.colorScheme.onSurfaceVariant;
    final hasGradient = gradient != null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        gradient: gradient,
        color: hasGradient
            ? null
            : (color != null
                  ? effective.withValues(alpha: 0.14)
                  : studio.glassFill),
        borderRadius: BorderRadius.circular(999),
        border: hasGradient
            ? null
            : Border.all(
                color: color != null
                    ? effective.withValues(alpha: 0.28)
                    : studio.glassBorder,
              ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: hasGradient ? Colors.white : effective),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: hasGradient ? Colors.white : effective,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Smooth gradient linear progress track replacing flat Material LinearProgressIndicator.
class StudioGradientProgressBar extends StatelessWidget {
  const StudioGradientProgressBar({
    super.key,
    required this.value,
    this.height = 6,
    this.useAiGradient = false,
  });

  final double value;
  final double height;
  final bool useAiGradient;

  @override
  Widget build(BuildContext context) {
    final studio = StudioThemeColors.of(context);
    final theme = Theme.of(context);
    final clamped = value.clamp(0.0, 1.0);
    final gradient = useAiGradient ? studio.aiGradient : studio.brandGradient;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 200.0;
        return ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Container(
            height: height,
            color: theme.colorScheme.surfaceContainerHighest,
            alignment: Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: width * clamped,
              height: height,
              decoration: BoxDecoration(
                gradient: gradient,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Shows a consistent confirmation [AlertDialog] before destructive deletes.
Future<bool> showDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      return AlertDialog(
        title: Row(
          children: [
            StudioIconBadge(
              icon: Icons.delete_outline_rounded,
              color: theme.colorScheme.error,
              size: 32,
              iconSize: 18,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title)),
          ],
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
