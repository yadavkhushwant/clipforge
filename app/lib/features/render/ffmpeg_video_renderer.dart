import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_video/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_video/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_video/return_code.dart';

import '../../core/interfaces/video_renderer.dart';
import 'ass_subtitle_builder.dart';
import 'ffmpeg_command_builder.dart';

/// [VideoRenderer] backed by LGPL-3.0 `ffmpeg_kit_flutter_new_video`.
class FfmpegVideoRenderer implements VideoRenderer {
  FfmpegVideoRenderer({
    AssSubtitleBuilder? assBuilder,
    FfmpegCommandBuilder? commandBuilder,
  }) : _assBuilder = assBuilder ?? const AssSubtitleBuilder(),
       _commandBuilder = commandBuilder ?? const FfmpegCommandBuilder();

  final AssSubtitleBuilder _assBuilder;
  final FfmpegCommandBuilder _commandBuilder;

  int? _activeSessionId;
  bool _cancelRequested = false;

  @override
  Stream<RenderProgress> renderClip(RenderClipRequest request) async* {
    if (request.channelName.trim().isEmpty) {
      throw const RenderFailure(
        userMessage: 'Source channel credit is mandatory before rendering.',
      );
    }
    if (request.clipDuration <= Duration.zero) {
      throw const RenderFailure(
        userMessage: 'Trim end time must be after start time.',
      );
    }

    _cancelRequested = false;
    _activeSessionId = null;

    final outFile = File(request.outputPath);
    await outFile.parent.create(recursive: true);
    final partOutputPath = '${request.outputPath}.part.mp4';
    final dims = _commandBuilder.resolveDimensions(request.targetHeight);

    yield RenderProgress(
      fraction: 0.02,
      stage: RenderStage.preparing,
      outputPath: request.outputPath,
    );

    final assPath =
        request.assSubtitlePath ?? '${request.outputPath}.captions.ass';
    final assScript = _assBuilder.build(
      clipStart: request.start,
      clipEnd: request.end,
      captions: request.captions,
      channelName: request.channelName,
      playResX: dims.width,
      playResY: dims.height,
    );
    await File(assPath).writeAsString(assScript);

    final primaryCodec = _commandBuilder.selectHardwareEncoder(
      isIos: Platform.isIOS || Platform.isMacOS,
      isAndroid: Platform.isAndroid,
    );

    final codecsToTry = <String>[
      primaryCodec,
      if (primaryCodec != 'mpeg4') 'mpeg4',
    ];

    Object? lastFailure;
    for (var i = 0; i < codecsToTry.length; i++) {
      if (_cancelRequested) {
        throw const RenderFailure(
          userMessage: 'Render cancelled.',
          isCancelled: true,
        );
      }

      final codec = codecsToTry[i];
      final args = _commandBuilder.buildArguments(
        sourceVideoPath: request.sourceVideoPath,
        outputPath: partOutputPath,
        assSubtitlePath: assPath,
        start: request.start,
        duration: request.clipDuration,
        targetHeight: request.targetHeight,
        videoCodec: codec,
      );

      final progressController = StreamController<RenderProgress>();
      final completer = Completer<FFmpegSession>();

      final session = await FFmpegKit.executeWithArgumentsAsync(
        args,
        (completedSession) {
          if (!completer.isCompleted) {
            completer.complete(completedSession);
          }
          if (!progressController.isClosed) {
            progressController.close();
          }
        },
        null,
        (stats) {
          final totalMs = request.clipDuration.inMilliseconds;
          final currentMs = stats.getTime();
          if (totalMs > 0 && !progressController.isClosed) {
            final frac = (currentMs / totalMs).clamp(0.05, 0.95);
            progressController.add(
              RenderProgress(
                fraction: frac,
                stage: RenderStage.rendering,
                outputPath: request.outputPath,
                elapsed: Duration(milliseconds: currentMs),
              ),
            );
          }
        },
      );

      _activeSessionId = session.getSessionId();
      await for (final event in progressController.stream) {
        yield event;
      }

      final finished = await completer.future;
      final rc = await finished.getReturnCode();

      if (_cancelRequested || ReturnCode.isCancel(rc)) {
        _activeSessionId = null;
        throw const RenderFailure(
          userMessage: 'Render cancelled.',
          isCancelled: true,
        );
      }

      if (ReturnCode.isSuccess(rc)) {
        _activeSessionId = null;
        yield RenderProgress(
          fraction: 0.98,
          stage: RenderStage.finalizing,
          outputPath: request.outputPath,
          elapsed: request.clipDuration,
        );

        if (await outFile.exists()) {
          await outFile.delete();
        }
        await File(partOutputPath).rename(request.outputPath);

        yield RenderProgress(
          fraction: 1.0,
          stage: RenderStage.completed,
          outputPath: request.outputPath,
          elapsed: request.clipDuration,
          isComplete: true,
        );
        return;
      }

      final logs = await finished.getAllLogsAsString();
      lastFailure = logs ?? 'FFmpeg exited with code ${rc?.getValue()}';
    }

    _activeSessionId = null;
    throw RenderFailure(
      userMessage: 'On-device rendering failed. Please try a different trim range.',
      technicalDetail: lastFailure?.toString(),
    );
  }

  @override
  Future<void> cancelActiveRender() async {
    _cancelRequested = true;
    final id = _activeSessionId;
    if (id != null) {
      await FFmpegKit.cancel(id);
    }
  }
}
