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
  });

  final String? filePath;
  final String? networkUrl;
  final Duration? trimStart;
  final Duration? trimEnd;
  final double? targetAspectRatio;
  final double maxHeight;
  final bool autoPlay;
  final ValueChanged<Duration>? onDurationResolved;

  @override
  State<_NativeClipVideoPlayer> createState() => _NativeClipVideoPlayerState();
}

class _NativeClipVideoPlayerState extends State<_NativeClipVideoPlayer> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  String? _error;
  bool _notifiedDuration = false;

  bool get _isFlutterTest {
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _initController();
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

      if (widget.trimStart != null && widget.trimStart! > Duration.zero) {
        await next.seekTo(widget.trimStart!);
      }
      if (widget.autoPlay) {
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
    if (val.isPlaying &&
        widget.trimStart != null &&
        widget.trimEnd != null &&
        widget.trimEnd! > widget.trimStart! &&
        val.position >= widget.trimEnd!) {
      controller.seekTo(widget.trimStart!);
    }
    setState(() {});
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
    final totalMs = controller.value.duration.inMilliseconds;
    final posMs = controller.value.position.inMilliseconds.clamp(
      0,
      totalMs > 0 ? totalMs : 1,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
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
                    Positioned.fill(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () {
                            if (controller.value.isPlaying) {
                              controller.pause();
                            } else {
                              if (widget.trimStart != null &&
                                  widget.trimEnd != null &&
                                  (controller.value.position <
                                          widget.trimStart! ||
                                      controller.value.position >=
                                          widget.trimEnd!)) {
                                controller.seekTo(widget.trimStart!);
                              }
                              controller.play();
                            }
                            setState(() {});
                          },
                          child: AnimatedOpacity(
                            opacity: controller.value.isPlaying ? 0.0 : 1.0,
                            duration: const Duration(milliseconds: 180),
                            child: Center(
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
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: controller.value.isPlaying ? 'Pause' : 'Play',
              onPressed: () {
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
              },
              icon: Icon(
                controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
              ),
            ),
            Expanded(
              child: Slider(
                value: posMs.toDouble(),
                min: 0,
                max: (totalMs > 0 ? totalMs : 1).toDouble(),
                onChanged: totalMs > 0
                    ? (v) =>
                          controller.seekTo(Duration(milliseconds: v.round()))
                    : null,
              ),
            ),
            Text(
              '${_fmt(controller.value.position)} / ${_fmt(controller.value.duration)}',
              style: theme.textTheme.labelSmall,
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
