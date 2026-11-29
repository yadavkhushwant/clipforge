import 'package:flutter/material.dart';

/// Spacious multi-step progress card used for clip scanning, reel rendering,
/// and batch export pipelines.
class PipelineProgressCard extends StatelessWidget {
  const PipelineProgressCard({
    super.key,
    required this.title,
    required this.steps,
    required this.activeStepIndex,
    required this.progress,
    this.statusDetail,
    this.action,
  });

  final String title;
  final List<String> steps;
  final int activeStepIndex;
  final double progress;
  final String? statusDetail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clamped = progress.clamp(0.0, 1.0);
    final pct = (clamped * 100).round();

    return Card(
      elevation: 2,
      color: theme.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: theme.colorScheme.primary.withValues(alpha: 0.45),
          width: 1.4,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$pct%',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 10,
                value: clamped,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
            if (statusDetail != null && statusDetail!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                statusDetail!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 14),
            for (var i = 0; i < steps.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _StepRow(
                label: steps[i],
                stepNumber: i + 1,
                isDone: i < activeStepIndex,
                isActive: i == activeStepIndex,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.label,
    required this.stepNumber,
    required this.isDone,
    required this.isActive,
  });

  final String label;
  final int stepNumber;
  final bool isDone;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget leading;
    final Color textColor;

    if (isDone) {
      leading = Icon(
        Icons.check_circle,
        size: 18,
        color: theme.colorScheme.secondary,
      );
      textColor = theme.colorScheme.onSurfaceVariant;
    } else if (isActive) {
      leading = SizedBox(
        width: 18,
        height: 18,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: theme.colorScheme.primary,
          ),
        ),
      );
      textColor = theme.colorScheme.onSurface;
    } else {
      leading = Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: theme.colorScheme.outlineVariant,
            width: 1.5,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          '$stepNumber',
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 10,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
      textColor = theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75);
    }

    return Row(
      children: [
        leading,
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: textColor,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              decoration: isDone ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact color-coded modal dialog icon button with explicit tooltip.
class ModalActionIconButton extends StatelessWidget {
  const ModalActionIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButton.filledTonal(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor:
            backgroundColor ?? theme.colorScheme.surfaceContainerHighest,
        foregroundColor: foregroundColor ?? theme.colorScheme.onSurface,
      ),
      icon: Icon(icon, size: 20),
    );
  }
}
