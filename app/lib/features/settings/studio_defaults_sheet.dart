import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/interfaces/highlight_detector.dart';
import '../../core/interfaces/video_renderer.dart';
import '../../core/models/remote_config_dto.dart';
import '../../core/models/user_preferences.dart';
import '../../core/providers/app_providers.dart';
import '../highlights/mode_b/slm_model_manager.dart';
import '../highlights/mode_b/slm_providers.dart';

CaptionStyle parseCaptionStyle(String raw) {
  return CaptionStyle.values.firstWhere(
    (s) => s.name == raw,
    orElse: () => CaptionStyle.classicBold,
  );
}

HighlightMode parseHighlightMode(String raw) {
  return raw == HighlightMode.slm.name
      ? HighlightMode.slm
      : HighlightMode.algorithmic;
}

String captionStyleLabel(CaptionStyle style) {
  return switch (style) {
    CaptionStyle.classicBold => 'Classic Bold',
    CaptionStyle.boxedPill => 'Boxed Pill',
    CaptionStyle.minimalClean => 'Minimal Clean',
    CaptionStyle.centeredPop => 'Center Pop',
  };
}

/// Compact summary card showing default AI model, clip duration, and caption
/// style with a **Change** button that opens [showStudioDefaultsSheet].
class StudioDefaultsSummaryCard extends ConsumerWidget {
  const StudioDefaultsSummaryCard({
    super.key,
    this.title = 'Reel Generation Settings',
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
    final mode = parseHighlightMode(prefs.defaultHighlightMode);
    final captionStyle = parseCaptionStyle(prefs.defaultCaptionStyle);
    final clipLenText = prefs.defaultClipLengthSeconds != null
        ? '${prefs.defaultClipLengthSeconds}s'
        : 'Auto (20-45s)';
    final theme = Theme.of(context);

    final modelSummary = mode == HighlightMode.slm
        ? 'Mode B • ${activeSlm?.displayName ?? 'Local SLM'}'
        : 'Mode A (Fast Algorithmic)';
    final captionsSummary = prefs.defaultCaptionsEnabled
        ? '${captionStyleLabel(captionStyle)} • On'
        : 'Disabled (Credit only)';

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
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
                      fontWeight: FontWeight.w600,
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
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  avatar: const Icon(Icons.psychology_outlined, size: 16),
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

/// Interactive bottom sheet to edit default SLM model, highlight mode, clip
/// duration, and caption style. Returns `true` if user tapped **Save Defaults**.
Future<bool> showStudioDefaultsSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final prefs =
      ref.read(userPreferencesProvider).value ?? const UserPreferences();
  final remote = ref.read(remoteConfigProvider).value?.data;
  final models = remote?.availableSlmModels ?? const <SlmModelConfigDto>[];
  final statuses = ref.read(slmModelDownloadControllerProvider).statusesById;

  var selectedMode = parseHighlightMode(prefs.defaultHighlightMode);
  var selectedModelId = prefs.selectedSlmModelId.isNotEmpty
      ? prefs.selectedSlmModelId
      : (remote?.slmModel.effectiveId ?? '');
  int? selectedClipLen = prefs.defaultClipLengthSeconds;
  var captionsEnabled = prefs.defaultCaptionsEnabled;
  var captionStyle = parseCaptionStyle(prefs.defaultCaptionStyle);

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
                    'Default Studio Settings',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Highlight Engine', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 6),
                  SegmentedButton<HighlightMode>(
                    segments: const [
                      ButtonSegment(
                        value: HighlightMode.algorithmic,
                        label: Text('Mode A (Fast)'),
                        icon: Icon(Icons.graphic_eq),
                      ),
                      ButtonSegment(
                        value: HighlightMode.slm,
                        label: Text('Mode B (SLM)'),
                        icon: Icon(Icons.memory),
                      ),
                    ],
                    selected: {selectedMode},
                    onSelectionChanged: (sel) =>
                        setSheetState(() => selectedMode = sel.first),
                  ),
                  if (models.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Default SLM Model',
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
                  const SizedBox(height: 12),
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
                    title: const Text('Enable Burned-in Captions'),
                    value: captionsEnabled,
                    onChanged: (v) => setSheetState(() => captionsEnabled = v),
                  ),
                  if (captionsEnabled) ...[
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
          defaultHighlightMode: selectedMode.name,
          defaultClipLengthSeconds: selectedClipLen,
          updateClipLength: true,
          defaultCaptionsEnabled: captionsEnabled,
          defaultCaptionStyle: captionStyle.name,
        );
    return true;
  }
  return false;
}
