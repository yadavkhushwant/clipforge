import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/logging/app_logger.dart';

/// Builder signature for an abstract video playback surface so platform
/// `video_player` implementations can be swapped or mocked in widget tests.
typedef VideoPreviewWidgetBuilder =
    Widget Function(
      BuildContext context, {
      String? filePath,
      String? networkUrl,
      Duration? trimStart,
      Duration? trimEnd,
      double? targetAspectRatio,
      double maxHeight,
      bool autoPlay,
      ValueChanged<Duration>? onDurationResolved,
    });

/// Default provider building the native `video_player`-backed widget.
final videoPreviewBuilderProvider = Provider<VideoPreviewWidgetBuilder>((ref) {
  return (
    context, {
    filePath,
    networkUrl,
    trimStart,
    trimEnd,
    targetAspectRatio,
    maxHeight = 220,
    autoPlay = false,
    onDurationResolved,
  }) => _NativeClipVideoPlayer(
    filePath: filePath,
    networkUrl: networkUrl,
    trimStart: trimStart,
    trimEnd: trimEnd,
    targetAspectRatio: targetAspectRatio,
    maxHeight: maxHeight,
    autoPlay: autoPlay,
    onDurationResolved: onDurationResolved,
  );
});

/// Convenience widget reading [videoPreviewBuilderProvider].
class ClipVideoPlayer extends ConsumerWidget {
  const ClipVideoPlayer({
    super.key,
    this.filePath,
    this.networkUrl,
    this.trimStart,
    this.trimEnd,
    this.targetAspectRatio,
    this.maxHeight = 220,
    this.autoPlay = false,
    this.onDurationResolved,
  }) : assert(
         filePath != null || networkUrl != null,
         'Either filePath or networkUrl must be provided.',
       );

  final String? filePath;
  final String? networkUrl;
  final Duration? trimStart;
  final Duration? trimEnd;
  final double? targetAspectRatio;
  final double maxHeight;
  final bool autoPlay;
  final ValueChanged<Duration>? onDurationResolved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final builder = ref.watch(videoPreviewBuilderProvider);
    return builder(
      context,
      filePath: filePath,
      networkUrl: networkUrl,
      trimStart: trimStart,
      trimEnd: trimEnd,
      targetAspectRatio: targetAspectRatio,
      maxHeight: maxHeight,
      autoPlay: autoPlay,
      onDurationResolved: onDurationResolved,
    );
  }
}

class _NativeClipVideoPlayer extends StatefulWidget {
  const _NativeClipVideoPlayer({
    this.filePath,
    this.networkUrl,
    this.trimStart,
    this.trimEnd,
    this.targetAspectRatio,
    this.maxHeight = 220,
    this.autoPlay = false,
    this.onDurationResolved,
    this.allowExpand = true,
  });

  final String? filePath;
  final String? networkUrl;
  final Duration? trimStart;
  final Duration? trimEnd;
  final double? targetAspectRatio;
  final double maxHeight;
  final bool autoPlay;
  final ValueChanged<Duration>? onDurationResolved;
  final bool allowExpand;

  @override
  State<_NativeClipVideoPlayer> createState() => _NativeClipVideoPlayerState();
}

class _NativeClipVideoPlayerState extends State<_NativeClipVideoPlayer>
    with WidgetsBindingObserver {
  static const _speeds = <double>[1.0, 1.25, 1.5, 2.0];

  VideoPlayerController? _controller;
  bool _initialized = false;
  String? _error;
  bool _notifiedDuration = false;
  bool _isMuted = false;
  int _speedIndex = 0;

  bool get _isFlutterTest {
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }

  bool _isRouteVisible() {
    if (!mounted) {
      return false;
    }
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final tickerEnabled = TickerMode.of(context);
    return isCurrent && tickerEnabled;
  }

  void _pauseIfPlaying() {
    final controller = _controller;
    if (controller != null && _initialized && controller.value.isPlaying) {
      controller.pause();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isRouteVisible()) {
      _pauseIfPlaying();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _pauseIfPlaying();
    }
  }

  @override
  void didUpdateWidget(covariant _NativeClipVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath ||
        oldWidget.networkUrl != widget.networkUrl) {
      _notifiedDuration = false;
      _disposeController();
      _initController();
      return;
    }

    final controller = _controller;
    if (controller != null &&
        _initialized &&
        widget.trimStart != null &&
        oldWidget.trimStart != widget.trimStart) {
      controller.seekTo(widget.trimStart!);
    }
  }

  Future<void> _initController() async {
    if (_isFlutterTest) {
      return;
    }

    VideoPlayerController? next;
    try {
      if (widget.filePath != null && widget.filePath!.isNotEmpty) {
        final file = File(widget.filePath!);
        if (!file.existsSync()) {
          if (mounted) {
            setState(() => _error = 'Video file not found on device.');
          }
          return;
        }
        next = VideoPlayerController.file(file);
      } else if (widget.networkUrl != null && widget.networkUrl!.isNotEmpty) {
        next = VideoPlayerController.networkUrl(Uri.parse(widget.networkUrl!));
      } else {
        return;
      }

      _controller = next;
      await next.initialize();
      if (!mounted || _controller != next) {
        await next.dispose();
        return;
      }

      next.addListener(_onPlayerTick);
      final dur = next.value.duration;
      if (!_notifiedDuration && dur > Duration.zero) {
        _notifiedDuration = true;
        widget.onDurationResolved?.call(dur);
      }

      await next.setVolume(_isMuted ? 0.0 : 1.0);
      await next.setPlaybackSpeed(_speeds[_speedIndex]);

      if (widget.trimStart != null && widget.trimStart! > Duration.zero) {
        await next.seekTo(widget.trimStart!);
      }
      if (widget.autoPlay &&
          mounted &&
          _controller == next &&
          _isRouteVisible()) {
        await next.play();
      }

      if (mounted) {
        setState(() {
          _initialized = true;
          _error = null;
        });
      }
    } catch (e, st) {
      AppLogger.warn(
        'VideoPlayer',
        'Failed to initialize video preview ($st)',
        e,
      );
      if (mounted) {
        setState(() {
          _initialized = false;
          _error = 'Preview unavailable on this device ($e)';
        });
      }
    }
  }

  void _onPlayerTick() {
    final controller = _controller;
    if (controller == null || !mounted || !_initialized) {
      return;
    }

    final val = controller.value;
    if (val.isPlaying && !_isRouteVisible()) {
      controller.pause();
      return;
    }
    if (val.isPlaying &&
        widget.trimStart != null &&
        widget.trimEnd != null &&
        widget.trimEnd! > widget.trimStart! &&
        val.position >= widget.trimEnd!) {
      controller.seekTo(widget.trimStart!);
    }
    setState(() {});
  }

  ({int startMs, int endMs, bool hasTrim}) _effectiveRangeMs(
    Duration duration,
  ) {
    final totalMs = duration.inMilliseconds;
    final safeMax = totalMs > 0 ? totalMs : 1;
    final tStart = widget.trimStart;
    final tEnd = widget.trimEnd;
    if (tStart != null && tEnd != null && tEnd > tStart) {
      final startMs = tStart.inMilliseconds.clamp(0, safeMax);
      final endMs = tEnd.inMilliseconds.clamp(startMs + 1, safeMax);
      return (startMs: startMs, endMs: endMs, hasTrim: true);
    }
    return (startMs: 0, endMs: safeMax, hasTrim: false);
  }

  void _togglePlayPause() {
    final controller = _controller;
    if (controller == null) return;
    if (controller.value.isPlaying) {
      controller.pause();
    } else {
      if (widget.trimStart != null &&
          widget.trimEnd != null &&
          (controller.value.position < widget.trimStart! ||
              controller.value.position >= widget.trimEnd!)) {
        controller.seekTo(widget.trimStart!);
      }
      controller.play();
    }
    setState(() {});
  }

  void _skipBy(Duration delta) {
    final controller = _controller;
    if (controller == null) return;
    final range = _effectiveRangeMs(controller.value.duration);
    final nextMs = (controller.value.position + delta).inMilliseconds.clamp(
      range.startMs,
      range.endMs,
    );
    controller.seekTo(Duration(milliseconds: nextMs));
  }

  void _toggleMute() {
    final controller = _controller;
    if (controller == null) return;
    _isMuted = !_isMuted;
    controller.setVolume(_isMuted ? 0.0 : 1.0);
    setState(() {});
  }

  void _cycleSpeed() {
    final controller = _controller;
    if (controller == null) return;
    _speedIndex = (_speedIndex + 1) % _speeds.length;
    controller.setPlaybackSpeed(_speeds[_speedIndex]);
    setState(() {});
  }

  Future<void> _openExpandedPlayer() async {
    final controller = _controller;
    if (controller != null && controller.value.isPlaying) {
      await controller.pause();
      if (mounted) setState(() {});
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        backgroundColor: const Color(0xFF111114),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text(
                    'Video Preview',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
              _NativeClipVideoPlayer(
                filePath: widget.filePath,
                networkUrl: widget.networkUrl,
                trimStart: widget.trimStart,
                trimEnd: widget.trimEnd,
                targetAspectRatio: widget.targetAspectRatio,
                maxHeight: 420,
                autoPlay: true,
                allowExpand: false,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _disposeController() {
    final old = _controller;
    _controller = null;
    _initialized = false;
    if (old != null) {
      old.removeListener(_onPlayerTick);
      old.dispose();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_isFlutterTest) {
      return Container(
        height: widget.maxHeight.clamp(120, 200).toDouble(),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(
          'Video preview (${widget.filePath ?? widget.networkUrl})',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      );
    }

    if (_error != null) {
      return Container(
        height: 120,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(_error!, style: theme.textTheme.bodySmall),
      );
    }

    final controller = _controller;
    if (!_initialized || controller == null) {
      return Container(
        height: widget.maxHeight.clamp(140, 220).toDouble(),
        decoration: BoxDecoration(
          color: Colors.black12,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: const CircularProgressIndicator(),
      );
    }

    final rawRatio = controller.value.aspectRatio;
    final ratio =
        widget.targetAspectRatio ??
        (rawRatio > 0 && rawRatio.isFinite ? rawRatio : 16 / 9);
    final range = _effectiveRangeMs(controller.value.duration);
    final posMs = controller.value.position.inMilliseconds.clamp(
      range.startMs,
      range.endMs,
    );
    final relPos = Duration(milliseconds: posMs - range.startMs);
    final relTotal = Duration(milliseconds: range.endMs - range.startMs);
    final speedLabel = '${_speeds[_speedIndex]}x'.replaceAll('.0x', 'x');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            color: Colors.black,
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            child: Center(
              child: AspectRatio(
                aspectRatio: ratio,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    VideoPlayer(controller),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onDoubleTap: () =>
                                _skipBy(const Duration(seconds: -5)),
                            onTap: _togglePlayPause,
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onDoubleTap: () =>
                                _skipBy(const Duration(seconds: 5)),
                            onTap: _togglePlayPause,
                          ),
                        ),
                      ],
                    ),
                    IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: controller.value.isPlaying ? 0.0 : 1.0,
                        duration: const Duration(milliseconds: 180),
                        child: CircleAvatar(
                          radius: 24,
                          backgroundColor: Colors.black54,
                          child: Icon(
                            controller.value.isPlaying
                                ? Icons.pause
                                : Icons.play_arrow,
                            color: Colors.white,
                            size: 30,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                ),
                child: Slider(
                  value: posMs.toDouble(),
                  min: range.startMs.toDouble(),
                  max: range.endMs > range.startMs
                      ? range.endMs.toDouble()
                      : (range.startMs + 1).toDouble(),
                  onChanged: range.endMs > range.startMs
                      ? (v) =>
                            controller.seekTo(Duration(milliseconds: v.round()))
                      : null,
                ),
              ),
            ),
            Text(
              '${_fmt(relPos)} / ${_fmt(relTotal)}',
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Rewind 5s',
                  onPressed: () => _skipBy(const Duration(seconds: -5)),
                  icon: const Icon(Icons.replay_5, size: 20),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: controller.value.isPlaying ? 'Pause' : 'Play',
                  onPressed: _togglePlayPause,
                  icon: Icon(
                    controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
                    size: 22,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Forward 5s',
                  onPressed: () => _skipBy(const Duration(seconds: 5)),
                  icon: const Icon(Icons.forward_5, size: 20),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(36, 30),
                  ),
                  onPressed: _cycleSpeed,
                  child: Text(
                    speedLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: _isMuted ? 'Unmute' : 'Mute',
                  onPressed: _toggleMute,
                  icon: Icon(
                    _isMuted
                        ? Icons.volume_off_outlined
                        : Icons.volume_up_outlined,
                    size: 20,
                  ),
                ),
                if (widget.allowExpand)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Fullscreen',
                    onPressed: _openExpandedPlayer,
                    icon: const Icon(Icons.fullscreen, size: 20),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  static String _fmt(Duration d) {
    final mins = d.inMinutes;
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}
