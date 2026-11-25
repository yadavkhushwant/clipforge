import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/interfaces/highlight_detector.dart';
import '../../core/providers/app_providers.dart';
import '../ingest/ingest_controller.dart';
import 'highlights_controller.dart';

class HighlightsScreen extends ConsumerStatefulWidget {
  const HighlightsScreen({super.key});

  @override
  ConsumerState<HighlightsScreen> createState() => _HighlightsScreenState();
}

class _HighlightsScreenState extends ConsumerState<HighlightsScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref
          .read(highlightsControllerProvider.notifier)
          .detectFromCurrentIngest(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(highlightsControllerProvider);
    final ingest = ref.watch(ingestControllerProvider);
    final slmUnlocked =
        ref.watch(entitlementProvider).value?.data.limits.slmUnlocked ?? false;
    final controller = ref.read(highlightsControllerProvider.notifier);
    final theme = Theme.of(context);

    final modeLabel = state.effectiveMode == HighlightMode.slm
        ? 'Mode B: Local GGUF SLM'
        : 'Mode A: Algorithmic';

    return Scaffold(
      appBar: AppBar(
        title: Text('Highlights ($modeLabel)'),
        actions: [
          IconButton(
            tooltip: 'Re-run detection',
            onPressed: state.isDetecting
                ? null
                : () => controller.detectFromCurrentIngest(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (ingest.selectedVideo != null)
            Card(
              child: ListTile(
                title: Text(
                  ingest.selectedVideo!.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('Credit: ${ingest.selectedVideo!.channelName}'),
              ),
            ),
          const SizedBox(height: 12),
          SegmentedButton<HighlightMode>(
            segments: [
              const ButtonSegment<HighlightMode>(
                value: HighlightMode.algorithmic,
                label: Text('Mode A (Algorithmic)'),
                icon: Icon(Icons.graphic_eq),
              ),
              ButtonSegment<HighlightMode>(
                value: HighlightMode.slm,
                label: Text(slmUnlocked ? 'Mode B (GGUF SLM)' : 'Mode B (Pro)'),
                icon: Icon(
                  slmUnlocked ? Icons.memory : Icons.lock_outline,
                ),
              ),
            ],
            selected: {state.requestedMode},
            onSelectionChanged: state.isDetecting
                ? null
                : (selection) => controller.setMode(selection.first),
          ),
          if (state.fallbackNotice != null) ...[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline),
                    const SizedBox(width: 8),
                    Expanded(child: Text(state.fallbackNotice!)),
                    if (!slmUnlocked)
                      TextButton(
                        onPressed: () => context.push('/paywall'),
                        child: const Text('Upgrade'),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (state.isDetecting) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(
              state.requestedMode == HighlightMode.slm
                  ? 'Running local GGUF model on transcript chunks...'
                  : 'Analyzing captions and energy timeline in isolate...',
            ),
          ],
          if (state.errorMessage != null) ...[
            const SizedBox(height: 12),
            Text(
              state.errorMessage!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          if (!state.isDetecting && state.candidates.isEmpty) ...[
            const SizedBox(height: 24),
            const Center(
              child: Text(
                'No highlight windows found. Ensure captions or video duration are loaded.',
              ),
            ),
          ],
          for (var i = 0; i < state.candidates.length; i++)
            _CandidateCard(
              index: i,
              candidate: state.candidates[i],
              selected: i == state.selectedIndex,
              onTap: () => controller.selectCandidate(i),
            ),
          if (state.selectedCandidate != null) ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => context.push('/trim-render'),
              icon: const Icon(Icons.content_cut),
              label: const Text('Trim & Render Selected Clip'),
            ),
          ],
        ],
      ),
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({
    required this.index,
    required this.candidate,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final HighlightCandidate candidate;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scorePct = (candidate.score * 100).round();

    return Card(
      color: selected ? theme.colorScheme.primaryContainer : null,
      margin: const EdgeInsets.only(top: 12),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(child: Text('#${index + 1}')),
        title: Text(
          candidate.title ?? 'Clip #${index + 1}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${_fmt(candidate.start)} → ${_fmt(candidate.end)} (${candidate.duration.inSeconds}s)\n${candidate.reason ?? ''}',
        ),
        isThreeLine: true,
        trailing: Chip(label: Text('$scorePct%')),
      ),
    );
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
