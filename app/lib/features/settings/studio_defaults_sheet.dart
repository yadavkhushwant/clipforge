import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/interfaces/highlight_detector.dart';
import '../../core/interfaces/video_renderer.dart';
import '../../core/models/remote_config_dto.dart';
import '../../core/models/user_preferences.dart';
import '../../core/providers/app_providers.dart';
import '../highlights/mode_b/slm_model_manager.dart';
import '../highlights/mode_b/slm_providers.dart';
import '../render/caption_design.dart';

export '../render/caption_design.dart';

HighlightMode parseHighlightMode(String raw) {
  return raw == HighlightMode.slm.name
      ? HighlightMode.slm
      : HighlightMode.algorithmic;
}

/// Compact summary card showing active clip finder, AI model, clip length,
/// and caption style with a **Change** button that opens [showStudioDefaultsSheet].
class StudioDefaultsSummaryCard extends ConsumerWidget {
  const StudioDefaultsSummaryCard({
    super.key,
    this.title = 'Reel Presets',
    this.enabled = true,
    this.onChanged,
  });

  final String title;
  final bool enabled;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs =
        ref.watch(userPreferencesProvider).value ?? const UserPreferences();
    final remote = ref.watch(remoteConfigProvider).value?.data;
    final activeSlm = remote?.resolveSlmModel(prefs.selectedSlmModelId);
    final slmUnlocked =
        ref.watch(entitlementProvider).value?.data.limits.slmUnlocked ?? false;
    final slmStatuses = ref
        .watch(slmModelDownloadControllerProvider)
        .statusesById;
    final slmInstalled =
        activeSlm != null &&
        slmStatuses[activeSlm.effectiveId]?.installState ==
            SlmModelInstallState.installed;
    final captionStyle = parseCaptionStyle(prefs.defaultCaptionStyle);
    final clipLenText = prefs.defaultClipLengthSeconds != null
        ? '${prefs.defaultClipLengthSeconds}s'
        : 'Auto (20-45s)';
    final theme = Theme.of(context);

    final modelSummary = (slmUnlocked && slmInstalled)
        ? 'AI Ready • ${activeSlm.displayName}'
        : 'Quick Scan';
    final captionsSummary = prefs.defaultCaptionsEnabled
        ? '${captionStyleLabel(captionStyle)} • On'
        : 'Off (Credit only)';

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tune, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: !enabled
                      ? null
                      : () async {
                          final saved = await showStudioDefaultsSheet(
                            context,
                            ref,
                          );
                          if (saved) {
                            onChanged?.call();
                          }
                        },
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Change'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  avatar: const Icon(Icons.auto_awesome_outlined, size: 16),
                  label: Text(modelSummary),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  avatar: const Icon(Icons.timer_outlined, size: 16),
                  label: Text('Length: $clipLenText'),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  avatar: const Icon(Icons.subtitles_outlined, size: 16),
                  label: Text('Captions: $captionsSummary'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive bottom sheet to edit AI model choice, default clip length,
/// and caption style. Returns `true` if user tapped **Save Presets**.
Future<bool> showStudioDefaultsSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final prefs =
      ref.read(userPreferencesProvider).value ?? const UserPreferences();
  final remote = ref.read(remoteConfigProvider).value?.data;
  final models = remote?.availableSlmModels ?? const <SlmModelConfigDto>[];
  final statuses = ref.read(slmModelDownloadControllerProvider).statusesById;

  var selectedModelId = prefs.selectedSlmModelId.isNotEmpty
      ? prefs.selectedSlmModelId
      : (remote?.slmModel.effectiveId ?? '');
  int? selectedClipLen = prefs.defaultClipLengthSeconds;
  var captionsEnabled = prefs.defaultCaptionsEnabled;
  var captionStyle = parseCaptionStyle(prefs.defaultCaptionStyle);
  var captionColor = parseCaptionColor(prefs.defaultCaptionColor);
  var captionBg = parseCaptionBackground(prefs.defaultCaptionBg);

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheetState) {
        final theme = Theme.of(context);
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              16 + MediaQuery.of(context).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Reel Presets',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Choose your default clip length, caption look, and on-device AI model.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (models.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Preferred AI Model (for Deep Scan)',
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final m in models)
                          ChoiceChip(
                            label: Text(
                              '${m.displayName}'
                              '${statuses[m.effectiveId]?.installState == SlmModelInstallState.installed ? ' ✓' : ''}',
                            ),
                            selected: m.effectiveId == selectedModelId,
                            onSelected: (_) => setSheetState(
                              () => selectedModelId = m.effectiveId,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    'Default Clip Length',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final opt in <({String label, int? sec})>[
                        (label: 'Auto', sec: null),
                        (label: '20s', sec: 20),
                        (label: '30s', sec: 30),
                        (label: '40s', sec: 40),
                        (label: '60s', sec: 60),
                      ])
                        ChoiceChip(
                          label: Text(opt.label),
                          selected: selectedClipLen == opt.sec,
                          onSelected: (_) =>
                              setSheetState(() => selectedClipLen = opt.sec),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show On-Screen Captions'),
                    value: captionsEnabled,
                    onChanged: (v) => setSheetState(() => captionsEnabled = v),
                  ),
                  if (captionsEnabled) ...[
                    const SizedBox(height: 8),
                    CaptionDesignPreview(
                      captionsEnabled: captionsEnabled,
                      captionStyle: captionStyle,
                      captionColor: captionColor,
                      captionBackground: captionBg,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Default Caption Style',
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final style in CaptionStyle.values)
                          ChoiceChip(
                            label: Text(captionStyleLabel(style)),
                            selected: captionStyle == style,
                            onSelected: (_) =>
                                setSheetState(() => captionStyle = style),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text('Text Color', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final c in CaptionColorPreset.values)
                          ChoiceChip(
                            avatar: CircleAvatar(
                              radius: 8,
                              backgroundColor: captionTextColor(c),
                            ),
                            label: Text(captionColorLabel(c)),
                            selected: captionColor == c,
                            onSelected: (_) =>
                                setSheetState(() => captionColor = c),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Caption Background',
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final bg in CaptionBackgroundPreset.values)
                          ChoiceChip(
                            label: Text(captionBackgroundLabel(bg)),
                            selected: captionBg == bg,
                            onSelected: (_) =>
                                setSheetState(() => captionBg = bg),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                    icon: const Icon(Icons.check),
                    label: const Text('Save Defaults'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  if (saved == true) {
    await ref
        .read(userPreferencesProvider.notifier)
        .updateStudioDefaults(
          selectedSlmModelId: selectedModelId,
          defaultClipLengthSeconds: selectedClipLen,
          updateClipLength: true,
          defaultCaptionsEnabled: captionsEnabled,
          defaultCaptionStyle: captionStyle.name,
          defaultCaptionColor: captionColor.name,
          defaultCaptionBg: captionBg.name,
        );
    return true;
  }
  return false;
}
